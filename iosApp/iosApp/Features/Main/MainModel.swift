import Foundation
import Observation
import Supabase

/// 메인 캘린더 상태 · 로직. Kotlin `MainViewModel.kt` 이식.
///
/// 메인 셸 (`MainShellView`) 이 소유하고 environment 로 내려준다 — 캘린더 · 드로워 · 날짜 상세 시트 · 일정 편집이
/// 같은 인스턴스를 본다. 검색 · 편집 화면을 왕복해도 월 캐시가 살아 있어 chip 이 깜빡이지 않는다.
///
/// - 프로필 · 소유자 색은 ``refreshProfile()`` 로 최초 · 편집 후 다시 읽는다. 색이 바뀌면 캐시된 달을 다시 받아 새 색으로 칠한다.
/// - 월별 chip 캐시 (``entriesByMonth``) 는 보이는 달이 바뀔 때 lazy 로 채운다. 캐시를 미리 비우지 않고 도착한 달만
///   교체해 chip 이 사라졌다 다시 뜨는 깜빡임을 막는다 (#141).
/// - 조회 실패 (#422): 세션을 먼저 확보하고 backoff 로 재시도, 끝내 실패하면 **캐시를 건드리지 않는다**.
/// - 실시간: 커플 채널 변경 시 이미 받은 달 · 기념일 · 프로필을 다시 받는다. 포그라운드 복귀 때 놓친 변경을 메운다.
@MainActor
@Observable
final class MainModel {

    // MARK: 상태

    /// 내 프로필. 로드 전이면 nil.
    private(set) var myProfile: UserProfile?
    /// 연결된 파트너 프로필. 미연결이면 nil.
    private(set) var partnerProfile: UserProfile?
    /// 소유자별 chip · pill 색.
    private(set) var ownerColors = OwnerColors.default
    /// 파트너 연결 여부 — 드로워 상대방 · 공동 토글 노출.
    private(set) var hasPartner = false
    /// 달 → 일정 chip 캐시.
    private(set) var entriesByMonth: [YearMonth: CalendarEntries] = [:]
    /// 연도 → 공휴일 · 절기 chip.
    private(set) var specialDaysByYear: [Int: CalendarEntries] = [:]
    /// 커플 기념일 rows.
    private(set) var anniversaries: [Anniversary] = []
    /// 드로워 표시 옵션 (기기 저장).
    private(set) var drawerDisplay = DrawerDisplayLocal.load()
    /// 지금 보이는 달.
    private(set) var visibleMonth = YearMonth(.today)
    /// 일정이 바뀐 횟수 (CRUD · 실시간). 열린 날짜 상세가 이 값으로 다시 로드한다.
    private(set) var scheduleRevision = 0

    /// 화면에 그릴 날짜 → 셀 정보. 특일 (토글 필터) → 기념일 → 일정 (소유자 토글 필터) 순으로 얹는다.
    var entries: CalendarEntries {
        let years = [visibleMonth.year - 1, visibleMonth.year, visibleMonth.year + 1]
        let special = years.compactMap { specialDaysByYear[$0] }.reduce(into: CalendarEntries()) { $0 = CalendarEntriesMerge.merge($0, $1) }
        let anniv = years.map { SpecialDayEntries.anniversaries(anniversaries, year: $0) }
            .reduce(into: CalendarEntries()) { $0 = CalendarEntriesMerge.merge($0, $1) }
        let schedules = entriesByMonth.values.reduce(into: CalendarEntries()) { $0 = CalendarEntriesMerge.merge($0, $1) }
        let withAnniv = CalendarEntriesMerge.merge(CalendarEntriesMerge.filterSpecialDays(special, display: drawerDisplay), anniv)
        return CalendarEntriesMerge.merge(withAnniv, CalendarEntriesMerge.filterOwners(schedules, display: drawerDisplay))
    }

    /// 일정 · 할 일 화면에 다녀오는 동안 날짜 상세 시트의 모습을 맡아 둔다 (#563).
    @ObservationIgnored let dayDetailSnapshots = DayDetailSnapshotStore()

    // MARK: 의존성 · 내부 상태

    @ObservationIgnored private let client: SupabaseClient
    @ObservationIgnored private let schedules: SchedulesRepository
    @ObservationIgnored private let users: UsersRepository
    @ObservationIgnored private let couples: CouplesRepository
    @ObservationIgnored private let anniversariesRepository: AnniversariesRepository
    @ObservationIgnored private let specialDays: SpecialDayRepository
    @ObservationIgnored private let monthFetchRetryDelays: [Duration]
    @ObservationIgnored private weak var session: SessionManager?

    /// 화면에 한 번이라도 요청된 달. 조회가 실패해 캐시에 없는 달도 재진입 때 다시 받기 위해 기억한다 (#422).
    @ObservationIgnored private var requestedMonths: Set<YearMonth> = []
    /// 조회 중인 달 → (토큰, Task). 중복 요청을 거르고, force 재조회 때 stale 조회를 cancel 한다.
    @ObservationIgnored private var inFlightMonths: [YearMonth: (token: UUID, task: Task<Void, Never>)] = [:]
    /// 진행 중인 당겨서 새로고침. 겹쳐 당기면 같은 작업을 기다린다.
    @ObservationIgnored private var manualRefresh: Task<Void, Never>?
    /// 마지막 재진입 갱신 시각.
    @ObservationIgnored private var lastResumeRefresh: ContinuousClock.Instant?
    @ObservationIgnored private var realtime: (token: UUID, task: Task<Void, Never>)?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var resumedOnce = false

    /// - Parameters:
    ///   - client: Supabase 클라이언트 (세션 유무 확인).
    ///   - schedules: 일정 Repository.
    ///   - users: 프로필 Repository.
    ///   - couples: 커플 Repository.
    ///   - anniversaries: 기념일 Repository.
    ///   - specialDays: 특일 저장소.
    ///   - monthFetchRetryDelays: 월 일정 조회 재시도 사이 대기.
    init(
        client: SupabaseClient = SupabaseProvider.client,
        schedules: SchedulesRepository = SchedulesRepository(),
        users: UsersRepository = UsersRepository(),
        couples: CouplesRepository = CouplesRepository(),
        anniversaries: AnniversariesRepository = AnniversariesRepository(),
        specialDays: SpecialDayRepository = .shared,
        monthFetchRetryDelays: [Duration] = MainRefreshPolicy.monthFetchRetryDelays
    ) {
        self.client = client
        self.schedules = schedules
        self.users = users
        self.couples = couples
        self.anniversariesRepository = anniversaries
        self.specialDays = specialDays
        self.monthFetchRetryDelays = monthFetchRetryDelays
    }

    // MARK: - 진입 · 재진입

    /// 메인 진입 시 1회. 프로필 · 기념일 · 실시간 구독 · 이번 달 조회를 시작한다. 두 번째 호출부터는 no-op.
    ///
    /// - Parameter session: 조회 전 세션 확인에 쓸 세션 관리자.
    func start(session: SessionManager?) {
        self.session = session
        guard !started else { return }
        started = true
        lastResumeRefresh = .now
        Task { await refreshProfile() }
        loadAnniversaries()
        startRealtime()
        monthBecameVisible(visibleMonth)
    }

    /// 메인 셸이 사라질 때 (로그아웃 등). 실시간 구독 · 진행 중 조회를 멈춘다.
    func stop() {
        stopRealtime()
        manualRefresh?.cancel()
        manualRefresh = nil
        inFlightMonths.values.forEach { $0.task.cancel() }
        inFlightMonths.removeAll()
        started = false
    }

    /// 앱이 다시 앞으로 올 때 (#422). 백그라운드 동안 끊긴 소켓 때문에 놓친 변경을 따라잡는다.
    ///
    /// - 캐시에 없는 달은 **항상** 다시 받는다 (끊긴 연결에 매달린 이전 조회는 cancel).
    /// - 캐시된 달 재조회 · 프로필 갱신은 30초 throttle.
    /// - 프로필이 비어 있으면 (초기 조회 실패) throttle 과 무관하게 다시 받는다.
    func onResume() {
        guard started else { return }
        // 첫 resume 은 진입 초기 로드와 겹치므로 조회 중인 달을 끊지 않는다 (force=false).
        let isFirstResume = !resumedOnce
        resumedOnce = true
        let throttlePassed = lastResumeRefresh.map { ContinuousClock.now - $0 >= MainRefreshPolicy.resumeRefreshInterval } ?? true
        if throttlePassed { lastResumeRefresh = .now }
        if throttlePassed || (!isFirstResume && myProfile == nil) {
            Task { await refreshProfile() }
        }
        if throttlePassed { loadAnniversaries() }
        MainRefreshPolicy.monthsToRefetch(requested: requestedMonths, cached: Set(entriesByMonth.keys), includeCached: throttlePassed)
            .forEach { fetchAndReplaceMonth($0, force: !isFirstResume) }
        startRealtime()
    }

    /// 세션이 (다시) 로그인 상태로 확정됐을 때. 비어 있는 달을 채운다 — Kotlin `observeSessionRecovery` 대응.
    func onSessionAuthenticated() {
        guard started else { return }
        if myProfile == nil { Task { await refreshProfile() } }
        MainRefreshPolicy.monthsToRefetch(requested: requestedMonths, cached: Set(entriesByMonth.keys), includeCached: false)
            .forEach { fetchAndReplaceMonth($0) }
    }

    // MARK: - 당겨서 새로고침

    /// 당겨서 새로고침 (#616). 요청된 달 · 이미 받은 달의 일정과 프로필 · 기념일 · 특일을 throttle 없이 다시 받고,
    /// **모두 끝난 뒤** 돌아온다. 실패한 항목은 보던 값을 유지한다.
    ///
    /// 조회는 별도 Task 에서 돌린다 — 받는 도중 화면이 다시 그려져 `.refreshable` 의 task 가 취소돼도 끊기지 않는다.
    func refreshAll() async {
        if let manualRefresh { return await manualRefresh.value }
        let task = Task { await performRefreshAll() }
        manualRefresh = task
        await task.value
        if manualRefresh == task { manualRefresh = nil }
    }

    private func performRefreshAll() async {
        let startedAt = ContinuousClock.now
        lastResumeRefresh = .now
        let months = MainRefreshPolicy.monthsToRefetch(
            requested: requestedMonths.union([visibleMonth]), cached: Set(entriesByMonth.keys), includeCached: true
        )
        // 끊긴 연결에 매달린 조회를 기다리지 않도록 새로 시작한다.
        months.forEach { fetchAndReplaceMonth($0, force: true) }
        async let profile: Void = refreshProfile()
        async let anniversaries: Void = reloadAnniversaries()
        async let special: Void = reloadSpecialDays()
        _ = await (profile, anniversaries, special)
        // 프로필 색이 바뀌면 달 조회가 새로 시작되므로 프로필 뒤에 기다린다.
        for month in months { await waitForMonth(month) }
        print("[Main] 당겨서 새로고침 끝 — 달 \(months.count)개, \(ContinuousClock.now - startedAt)")
    }

    /// 그 달 조회가 끝날 때까지 기다린다. 도중에 새 조회로 교체되면 새 조회까지 기다린다.
    private func waitForMonth(_ month: YearMonth) async {
        while !Task.isCancelled, let running = inFlightMonths[month] { await running.task.value }
    }

    /// 보이는 달 주변에 그려지는 해의 특일을 다시 받는다. 실패한 종류는 저장소가 이전 값을 유지한다.
    private func reloadSpecialDays() async {
        for year in specialDaysByYear.keys where abs(year - visibleMonth.year) <= 1 {
            specialDaysByYear[year] = await SpecialDayEntries.load(year: year, repository: specialDays, refresh: true)
        }
    }

    // MARK: - 달 · 특일

    /// 보이는 달이 바뀌었다. 그 달 일정이 캐시에 없으면 받고, 그 해 (1월 · 12월이면 이웃 해도) 특일을 받는다.
    ///
    /// - Parameter month: 보이는 달.
    func monthBecameVisible(_ month: YearMonth) {
        visibleMonth = month
        loadMonthIfNeeded(month)
        loadSpecialDays(year: month.year)
        if month.month == 1 { loadSpecialDays(year: month.year - 1) }
        if month.month == 12 { loadSpecialDays(year: month.year + 1) }
    }

    /// 달 chip 이 캐시에 없으면 받는다.
    ///
    /// - Parameter month: 대상 달.
    func loadMonthIfNeeded(_ month: YearMonth) {
        requestedMonths.insert(month)
        guard entriesByMonth[month] == nil else { return }
        fetchAndReplaceMonth(month)
    }

    /// 일정 CRUD 직후 · 실시간 이벤트 시. 이미 받은 달 · 요청된 달을 백그라운드에서 다시 받아 도착한 순서대로 교체한다.
    func refreshSchedules() {
        scheduleRevision += 1
        Set(entriesByMonth.keys).union(requestedMonths).forEach { fetchAndReplaceMonth($0) }
    }

    /// 커플 소속이 바뀌었을 때 (연결 · 해제). 프로필 · 색 · 일정 · 기념일을 다시 받고 실시간 채널을 새 couple_id 로 다시 연다.
    func coupleDidChange() {
        Task { await refreshProfile() }
        loadAnniversaries()
        refreshSchedules()
        restartRealtime()
    }

    /// 한 달을 다시 받아 도착하면 그 달 캐시를 교체한다. 실패하면 캐시를 그대로 둔다.
    ///
    /// - Parameters:
    ///   - month: 대상 달.
    ///   - force: true 면 조회 중인 같은 달 요청을 cancel 하고 새로 시작 (재진입 — 끊긴 연결에 매달린 요청 대체).
    private func fetchAndReplaceMonth(_ month: YearMonth, force: Bool = false) {
        if let running = inFlightMonths[month] {
            guard force else { return }
            running.task.cancel()
        }
        let token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            defer { if self.inFlightMonths[month]?.token == token { self.inFlightMonths[month] = nil } }
            let range = MainRefreshPolicy.fetchRange(for: month)
            guard let rows = await self.fetchRangeWithRetry(from: range.from, to: range.to, month: month),
                  !Task.isCancelled else { return }
            self.entriesByMonth[month] = ScheduleMapping.calendarEntries(
                rows, ownerColors: self.ownerColors, viewerID: self.myProfile?.id
            )
        }
        inFlightMonths[month] = (token, task)
    }

    /// 범위 조회를 backoff 로 재시도한다 (최대 5회). 모두 실패하면 nil — 캐시 유지.
    /// 시도마다 쓸 수 있는 세션을 먼저 확보한다. 세션 없이 조회하면 couple_id 가 nil 이라 빈 목록이 "성공" 으로 오기 때문 (#422).
    private func fetchRangeWithRetry(from: CalendarDate, to: CalendarDate, month: YearMonth) async -> [Schedule]? {
        let delays = monthFetchRetryDelays
        for attempt in 0...delays.count {
            switch await readiness(logTag: "Schedule") {
            case .ready:
                do {
                    let rows = try await schedules.list(from: from, to: to)
                    if Task.isCancelled { return nil }
                    if !rows.isEmpty || client.auth.currentUser != nil { return rows }
                    print("[Schedule] list(\(month)) 세션 없이 빈 결과 — 실패 처리 (\(attempt + 1)/\(delays.count + 1))")
                } catch {
                    if Task.isCancelled { return nil }
                    print("[Schedule] list(\(month)) 실패 (\(attempt + 1)/\(delays.count + 1)): \(error)")
                }
            case .loggedOut:
                return nil
            case .unavailable:
                print("[Schedule] list(\(month)) 세션 미준비 (\(attempt + 1)/\(delays.count + 1))")
            }
            guard attempt < delays.count else { break }
            do { try await Task.sleep(for: delays[attempt]) } catch { return nil }
        }
        return nil
    }

    /// 특일이 아직 없으면 받는다 (저장소가 프로세스 동안 캐시).
    private func loadSpecialDays(year: Int) {
        guard specialDaysByYear[year] == nil else { return }
        specialDaysByYear[year] = [:]  // 중복 요청 방지
        Task { [weak self, specialDays] in
            let entries = await SpecialDayEntries.load(year: year, repository: specialDays)
            self?.specialDaysByYear[year] = entries
        }
    }

    // MARK: - 프로필 · 기념일

    /// 내 · 파트너 프로필과 커플 공동 색을 다시 읽는다. 색 · 보는 사람이 바뀌면 캐시된 달을 다시 받아 새 색으로 칠한다.
    /// 세션이 준비되지 않으면 아무것도 바꾸지 않는다 (#422) — 세션 복구 · 재진입 때 다시 불린다.
    func refreshProfile() async {
        guard await readiness(logTag: "Main") == .ready else {
            print("[Main] 세션 미준비 — 프로필 갱신 건너뜀")
            return
        }
        let mine: UserProfile?
        do {
            mine = try await users.myProfile()
        } catch {
            print("[Main] myProfile 실패: \(error)")
            mine = myProfile
        }
        // 조회 실패는 "파트너 없음 · 색 없음" 이 아니다 — 보던 값을 유지한다.
        let partner: UserProfile?
        do { partner = try await users.partnerProfile() } catch {
            print("[Main] partnerProfile 실패: \(error)")
            partner = partnerProfile
        }
        let couple: Couple?
        var keepsUsColor = false
        do { couple = try await couples.myCouple() } catch {
            print("[Main] myCouple 실패: \(error)")
            couple = nil
            keepsUsColor = myProfile != nil
        }
        guard client.auth.currentUser != nil else {
            print("[Main] 조회 중 세션 유실 — 프로필 갱신 결과 버림")
            return
        }
        let usColorID = CouplesRepository.resolveUsCalendarColorID(coupleColor: couple?.usCalendarColor, myColor: mine?.usCalendarColor)
        let nextColors = OwnerColors(
            me: LinkerColor.calendarColor(for: mine?.calendarColor),
            partner: LinkerColor.calendarColor(for: partner?.calendarColor ?? "pink"),
            us: keepsUsColor ? ownerColors.us : usColorID.map { LinkerColor.calendarColor(for: $0) } ?? LinkerColor.calendarPurple
        )
        let needsReload = ownerColors != nextColors || (myProfile?.id == nil && mine?.id != nil)
        myProfile = mine
        partnerProfile = partner
        hasPartner = partner != nil
        ownerColors = nextColors
        if needsReload {
            Set(entriesByMonth.keys).forEach { fetchAndReplaceMonth($0, force: true) }
        }
    }

    /// 기념일을 다시 받는다. 실패하면 이전 목록 유지.
    func loadAnniversaries() {
        Task { [weak self] in await self?.reloadAnniversaries() }
    }

    /// 기념일 조회가 끝날 때까지 기다리는 ``loadAnniversaries()``.
    private func reloadAnniversaries() async {
        do {
            anniversaries = try await anniversariesRepository.list()
        } catch {
            print("[Anniv/Chip] list 실패: \(error)")
        }
    }

    // MARK: - 날짜 상세 · 할 일

    /// 날짜 상세를 읽는다.
    ///
    /// - Parameter date: 상세 날짜.
    /// - Returns: 상세. 조회 실패면 nil.
    func loadDayDetail(_ date: CalendarDate) async -> DayDetail? {
        do {
            let rows = try await schedules.list(from: date, to: date)
            return ScheduleMapping.dayDetail(rows, date: date, viewerID: myProfile?.id ?? client.auth.currentUser?.id)
        } catch {
            print("[Schedule] loadDayDetail(\(date)) 실패: \(error)")
            return nil
        }
    }

    /// 할 일 완료 토글. 실패는 로그만 (화면이 옵티미스틱으로 먼저 바꾼다).
    ///
    /// - Parameters:
    ///   - id: 할 일 id.
    ///   - done: 새 완료 여부.
    /// - Returns: 서버 반영 성공 여부.
    @discardableResult
    func toggleTaskDone(id: UUID, done: Bool) async -> Bool {
        do {
            try await schedules.setTaskDone(id: id, done: done)
            WidgetSync.requestRefresh()
            refreshSchedules()
            return true
        } catch {
            print("[Schedule] setTaskDone 실패: \(error)")
            return false
        }
    }

    // MARK: - 드로워

    /// 드로워 표시 옵션 반영 · 저장.
    ///
    /// - Parameter next: 새 옵션.
    func updateDrawerDisplay(_ next: DrawerDisplayState) {
        drawerDisplay = next
        DrawerDisplayLocal.save(next)
    }

    // MARK: - 실시간

    /// 커플 채널 구독 시작. 이미 구독 중이면 no-op. 구독이 실패해 끝났으면 다시 연다.
    func startRealtime() {
        guard realtime == nil else { return }
        let token = UUID()
        let handlers = CoupleRealtimeHandlers(
            onSchedulesChanged: { [weak self] in
                self?.refreshSchedules()
                WidgetSync.requestRefresh()  // 파트너 변경도 오늘 위젯에 반영
            },
            onAnniversariesChanged: { [weak self] in self?.loadAnniversaries() },
            onCoupleChanged: { [weak self] in Task { await self?.refreshProfile() } },
            onPartnerProfileChanged: { [weak self] in Task { await self?.refreshProfile() } }
        )
        let client = self.client
        let task = Task { [weak self] in
            await CoupleRealtime.listen(client: client, handlers: handlers)
            // 실패 · 종료로 끝났으면 다음 재진입 때 다시 열 수 있게 비운다 (교체된 구독은 건드리지 않음).
            if self?.realtime?.token == token { self?.realtime = nil }
        }
        realtime = (token, task)
    }

    /// 채널을 닫고 다시 연다 (couple_id 변경).
    func restartRealtime() {
        stopRealtime()
        startRealtime()
    }

    private func stopRealtime() {
        realtime?.task.cancel()
        realtime = nil
    }

    // MARK: - 내부

    /// 조회 전 세션 확인. 세션 관리자가 없으면 (프리뷰) 바로 조회한다.
    private func readiness(logTag: String) async -> SessionReadiness {
        guard let session else { return .ready }
        return await session.awaitUsableSession(expiryMargin: MainRefreshPolicy.sessionExpiryMargin, logTag: logTag)
    }
}

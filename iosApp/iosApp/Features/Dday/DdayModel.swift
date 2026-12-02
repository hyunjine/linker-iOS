import Foundation
import Observation

/// 디데이 화면 상태 (Kotlin `DdayViewModel`, #329).
///
/// 로드: 내 커플 → anchor, 내 · 파트너 프로필 (병렬) → anchor 가 있으면 ``State/filled(_:)``, 없으면 ``State/empty``.
/// 커플 조회가 실패하면 anchor 유무를 알 수 없으니 ``State/failed`` (첫 조회) 로 두거나 직전 상태를 유지한다 (#469).
/// "빈 상태 → 디데이 설정하기" 로 실제 시작일을 덮어쓰지 않게 하려는 것. 프로필 조회 실패는 이름 · 사진 없음으로 접는다.
///
/// anchor 저장 (``saveAnchor(_:)``) 은 optimistic — 화면은 즉시 새 anchor 로 바뀌고, 서버 저장이 실패하면 이전 상태로 되돌린다.
@MainActor
@Observable
final class DdayModel {

    /// 화면 상태.
    enum State: Equatable {
        /// 첫 조회 중 — Filled 형태 스켈레톤 (#398).
        case loading
        /// anchor 미설정 (커플 조회 성공 + 시작일 없음일 때만).
        case empty
        /// 첫 조회 실패 — 오류 안내 + "다시 시도" (#469).
        case failed
        /// anchor 설정됨.
        case filled(Filled)
    }

    /// 설정된 디데이 화면 데이터.
    struct Filled: Equatable {
        /// 디데이 시작 날짜.
        var anchor: CalendarDate
        /// 오늘.
        var today: CalendarDate
        /// 내 프로필 사진 URL.
        var myImageURL: String?
        /// 내 닉네임 (사진 없을 때 이니셜).
        var myName: String
        /// 파트너 프로필 사진 URL.
        var partnerImageURL: String?
        /// 파트너 닉네임.
        var partnerName: String
    }

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    @ObservationIgnored private let couples: CouplesRepository
    @ObservationIgnored private let users: UsersRepository
    @ObservationIgnored private let schedules: SchedulesRepository
    @ObservationIgnored private let today: @Sendable () -> CalendarDate

    /// - Parameters:
    ///   - couples: anchor 조회 · 저장.
    ///   - users: 내 · 파트너 프로필 조회.
    ///   - schedules: milestone 캘린더 반영.
    ///   - today: 오늘 날짜 공급자 (테스트 · 미리보기에서 교체).
    init(
        couples: CouplesRepository = CouplesRepository(),
        users: UsersRepository = UsersRepository(),
        schedules: SchedulesRepository = SchedulesRepository(),
        today: @escaping @Sendable () -> CalendarDate = { CalendarDate.today }
    ) {
        self.couples = couples
        self.users = users
        self.schedules = schedules
        self.today = today
    }

    #if DEBUG
    /// 미리보기 · 디버그 진입용으로 상태를 바로 넣는다.
    ///
    /// - Parameter state: 고정할 상태.
    init(previewState state: State) {
        self.couples = CouplesRepository()
        self.users = UsersRepository()
        self.schedules = SchedulesRepository()
        self.today = { CalendarDate.today }
        self.state = state
        self.isPreview = true
    }

    @ObservationIgnored private var isPreview = false
    #endif

    /// 진입 · 포그라운드 복귀 시 다시 조회한다. 스켈레톤을 띄운 첫 조회만 최소 노출 시간 (0.8초) 을 보장한다 (#406).
    /// 취소되면 상태를 바꾸지 않는다.
    func refresh() async {
        #if DEBUG
        if isPreview { return }
        #endif
        let next: State?
        if state == .loading {
            next = await withSkeletonMinDuration { await load() }
        } else {
            next = await load()
        }
        guard !Task.isCancelled else { return }
        if let next {
            state = next
        } else {
            // 커플 조회 실패: 이미 보여준 데이터 (filled · empty) 는 유지하고, 보여줄 게 없을 때만 실패 화면.
            switch state {
            case .loading, .failed: state = .failed
            case .empty, .filled: break
            }
        }
    }

    /// "다시 시도" — 스켈레톤부터 다시 조회한다.
    func retry() async {
        state = .loading
        await refresh()
    }

    /// anchor 저장 (신규 · 편집 공통). 화면은 즉시 Filled 로 바뀐다.
    ///
    /// 성공하면 milestone 을 공동 캘린더에 반영하고 (실패는 로그만) 서버값으로 다시 조회한다.
    /// 실패하면 이전 상태로 되돌린다.
    ///
    /// - Parameter newAnchor: 새 시작 날짜.
    func saveAnchor(_ newAnchor: CalendarDate) async {
        let previous = state
        let now = today()
        switch previous {
        case .filled(var filled):
            filled.anchor = newAnchor
            filled.today = now
            state = .filled(filled)
        case .loading, .empty, .failed:
            state = .filled(Filled(anchor: newAnchor, today: now, myImageURL: nil, myName: "", partnerImageURL: nil, partnerName: ""))
        }
        #if DEBUG
        if isPreview { return }
        #endif

        do {
            try await couples.updateDdayAnchor(newAnchor.iso)
        } catch {
            print("[Dday] anchor 저장 실패, 이전 상태로 revert: \(error)")
            state = previous
            return
        }
        let milestones = DdayMilestones.build(anchor: newAnchor).map { (label: $0.label, date: $0.date) }
        do {
            try await schedules.replaceDdayMilestones(milestones)
        } catch {
            print("[Dday] milestone 캘린더 반영 실패: \(error)")
        }
        await refresh()
    }

    /// anchor · 프로필을 조회해 다음 상태를 만든다. 프로필 실패는 nil 로 접는다.
    ///
    /// - Returns: 다음 상태. 커플 조회가 실패하면 nil (anchor 유무를 모름).
    private func load() async -> State? {
        let now = today()
        let couples = couples
        async let couple: Result<Couple?, any Error> = {
            do { return .success(try await couples.myCouple()) } catch { return .failure(error) }
        }()
        async let mine = try? users.myProfile()
        async let partner = try? users.partnerProfile()
        let (coupleResult, m, p) = await (couple, mine, partner)

        let c: Couple?
        switch coupleResult {
        case let .success(value):
            c = value
        case let .failure(error):
            print("[Dday] 커플 조회 실패: \(error)")
            return nil
        }
        guard let anchor = c?.ddayAnchorDate.flatMap(CalendarDate.init(iso:)) else { return .empty }
        return .filled(Filled(
            anchor: anchor,
            today: now,
            myImageURL: m?.profileImageUrl,
            myName: m?.nickname ?? "",
            partnerImageURL: p?.profileImageUrl,
            partnerName: p?.nickname ?? ""
        ))
    }
}

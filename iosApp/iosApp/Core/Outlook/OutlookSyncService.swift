import Foundation
import Supabase

/// Outlook → Supabase `schedules` 미러 동기화 (#242). Kotlin `OutlookSyncService.kt` 이식.
///
/// 파트너에게 보여야 해서 mirror 방식이다. 기간 단위 sync 흐름:
///  1. Graph `calendarView` 로 기간 안 이벤트 fetch (반복 시리즈는 발생별로 확장돼 온다)
///  2. `schedules` 에 upsert (`source = 'outlook'`, `external_id` = Graph event id)
///  3. 기간 안에서 서버엔 있는데 방금 fetch 목록엔 없는 미러는 Outlook 에서 지워진 것 → 삭제
///
/// 대상: 공유받은 팀 캘린더 ``teamCalendarName`` 의 `재택(이름) HH:MM-HH:MM` 제목 (``RemoteWorkSubject``) 중
/// 괄호 안 이름이 ``OutlookLocal/teamName`` 인 것만. 팀원 재택 · 사무실 · 출장 · 휴가 등은 파트너에게 보이지 않는다.
/// 이름이 미설정이면 동기화하지 않는다. 미러는 제목 `재택`, 시각은 제목 안의 시각, 날짜는 시작일 하루.
/// 앱에서 미러를 고치면 ``pushEdit(externalId:previousDate:newDate:startTime:endTime:)`` · ``pushDelete(externalId:)``
/// 로 원본에도 반영한다 (양방향).
@MainActor
final class OutlookSyncService {

    /// 재택 일정이 올라오는 공유 팀 캘린더 이름.
    nonisolated static let teamCalendarName = "TeamAIVN"

    /// 앱 공유 인스턴스 (팀 캘린더 id 캐시를 공유).
    static let shared = OutlookSyncService()

    /// 모든 sync 가 공유하는 직렬화 락 (#420). 포그라운드 sync 와 silent push 백그라운드 sync 가 겹치지 않게.
    private static let syncLock = AsyncMutex()

    /// sync 가 진행 중인지. 백그라운드 sync 가 진행 중인 sync 를 기다리지 않고 건너뛸 때 쓴다.
    static var isSyncing: Bool { syncLock.isLocked }

    private let auth: OutlookAuthClient
    private let graph: OutlookGraphClient
    private let schedules: SchedulesRepository

    /// 팀 캘린더 id 캐시 — 이름으로 매번 찾지 않도록.
    private var cachedTeamCalendarId: String?

    /// - Parameters:
    ///   - auth: MSAL 클라이언트 (연동 여부 · 해제). nil 이면 ``OutlookAuthClient/shared``.
    ///   - graph: Graph 클라이언트.
    ///   - schedules: 미러를 쓰는 Schedules Repository.
    init(
        auth: OutlookAuthClient? = nil,
        graph: OutlookGraphClient = OutlookGraphClient(),
        schedules: SchedulesRepository = SchedulesRepository()
    ) {
        self.auth = auth ?? .shared
        self.graph = graph
        self.schedules = schedules
    }

    /// sync 성공 결과.
    struct SyncResult: Sendable {
        /// 연동 계정.
        let account: OutlookAccount
        /// upsert 한 미러 수.
        let upserted: Int
        /// 지운 stale 미러 수.
        let deleted: Int
    }

    // MARK: - 동기화

    /// [from] ~ [to] 를 팀 캘린더와 sync. 미로그인 · 커플 없음 · 미연동 · 이름 미설정이면 no-op (nil).
    /// Graph · DB 오류는 던진다 (호출자가 안내 문구를 정한다). 진행 중인 sync 가 있으면 끝날 때까지 기다린다.
    ///
    /// - Parameters:
    ///   - from: 시작일 `yyyy-MM-dd` (포함).
    ///   - to: 종료일 `yyyy-MM-dd` (포함).
    /// - Returns: 성공 시 카운트, no-op 이면 nil.
    func syncRange(from: String, to: String) async throws -> SyncResult? {
        try await Self.syncLock.withLock { try await syncRangeLocked(from: from, to: to) }
    }

    private func syncRangeLocked(from: String, to: String) async throws -> SyncResult? {
        guard let uid = schedules.client.auth.currentUser?.id,
              let coupleId = try await schedules.myCoupleID(),
              let account = await auth.currentAccount(),  // 연동 안 됨
              let myName = OutlookLocal.teamName           // 이름 미설정
        else { return nil }

        let events = try await graph.calendarView(
            calendarId: try await teamCalendarId(),
            startISO: "\(from)T00:00:00",
            endISO: "\(to)T23:59:59"
        )
        let payloads = events.compactMap { Self.mirrorPayload(for: $0, coupleId: coupleId, uid: uid, myName: myName) }
        let fetchedIds = Set(payloads.map(\.externalId))

        try await schedules.upsertOutlookMirrors(payloads)

        let staleIds = try await schedules.outlookMirrorRefs(createdBy: uid, from: from, to: to)
            .filter { ref in ref.externalId.map { !fetchedIds.contains($0) } ?? true }
            .map(\.id)
        try await schedules.deleteSchedules(ids: staleIds)

        return SyncResult(account: account, upserted: payloads.count, deleted: staleIds.count)
    }

    /// 연동 해제. MSAL 로컬 계정 · refresh_token 을 지운 뒤 내 Outlook 미러도 모두 지운다 (파트너 화면에서도 사라짐).
    func disconnect() async throws {
        let uid = schedules.client.auth.currentUser?.id
        await auth.signOut()
        cachedTeamCalendarId = nil
        if let uid { try await schedules.deleteAllOutlookMirrors(createdBy: uid) }
    }

    // MARK: - 원본 반영 (양방향)

    /// 앱에서 고친 재택 미러를 원본 Outlook 일정에 반영. 제목은 원본 형식 그대로 시각만 바꾸고
    /// (``RemoteWorkSubject/withTimes(_:startTime:endTime:)``), 날짜가 바뀌었으면 원본 시작 · 종료를 같은 일수만큼
    /// 옮긴다 (종일 · 시각 등 원본 형태 유지). 본문 · 장소 · 참석자는 건드리지 않는다.
    ///
    /// - Parameters:
    ///   - externalId: 미러의 external_id (Graph event id).
    ///   - previousDate: 수정 전 미러 날짜 `yyyy-MM-dd`.
    ///   - newDate: 수정 후 미러 날짜 `yyyy-MM-dd`.
    ///   - startTime: 수정 후 시작 `HH:mm`. nil 이면 원본 제목의 시각 유지.
    ///   - endTime: 수정 후 종료 `HH:mm`. nil 이면 원본 제목의 시각 유지.
    func pushEdit(externalId: String, previousDate: String, newDate: String, startTime: String?, endTime: String?) async throws {
        let calendarId = try await teamCalendarId()
        let original = try await graph.getEvent(calendarId: calendarId, id: externalId)
        guard let patch = Self.editPatch(
            original: original,
            previousDate: previousDate,
            newDate: newDate,
            startTime: startTime,
            endTime: endTime
        ) else { return }
        try await graph.patchEvent(calendarId: calendarId, id: externalId, patch: patch)
    }

    /// 앱에서 지운 재택 미러의 원본 Outlook 일정을 삭제.
    ///
    /// - Parameter externalId: 미러의 external_id (Graph event id).
    func pushDelete(externalId: String) async throws {
        try await graph.deleteEvent(calendarId: try await teamCalendarId(), id: externalId)
    }

    /// 일정 편집 화면 (#450) 이 저장 직후 부르는 fire-and-forget 원본 반영. 화면이 바로 닫혀도 끝까지 실행되도록
    /// 화면 수명과 분리된 Task 에서 돈다. 실패는 로그만 (다음 sync 때 미러가 원본으로 다시 덮어써질 수 있음).
    /// `source == "outlook"` 이고 `external_id` 가 있는 일정일 때만 부른다.
    ///
    /// - Parameters:
    ///   - externalId: 미러의 external_id.
    ///   - previousDate: 수정 전 날짜 `yyyy-MM-dd`.
    ///   - newDate: 수정 후 날짜 `yyyy-MM-dd`.
    ///   - startTime: 수정 후 시작 `HH:mm`. 종일이면 nil.
    ///   - endTime: 수정 후 종료 `HH:mm`. 종일이면 nil.
    static func writeBackEdit(externalId: String, previousDate: String, newDate: String, startTime: String?, endTime: String?) {
        Task { @MainActor in
            do {
                try await shared.pushEdit(
                    externalId: externalId,
                    previousDate: previousDate,
                    newDate: newDate,
                    startTime: startTime,
                    endTime: endTime
                )
            } catch {
                print("[Outlook] pushEdit 실패: \(error)")
            }
        }
    }

    /// 일정 편집 화면 (#450) 이 삭제 직후 부르는 fire-and-forget 원본 삭제. ``writeBackEdit(externalId:previousDate:newDate:startTime:endTime:)`` 과 같은 규칙.
    ///
    /// - Parameter externalId: 미러의 external_id.
    static func writeBackDelete(externalId: String) {
        Task { @MainActor in
            do {
                try await shared.pushDelete(externalId: externalId)
            } catch {
                print("[Outlook] pushDelete 실패: \(error)")
            }
        }
    }

    // MARK: - 내부

    /// 팀 캘린더 id. 내 캘린더 목록에 없으면 (공유가 안 됐거나 이름이 바뀜) 오류.
    private func teamCalendarId() async throws -> String {
        if let cachedTeamCalendarId { return cachedTeamCalendarId }
        guard let id = try await graph.findCalendarId(name: Self.teamCalendarName) else {
            throw OutlookSyncError.teamCalendarNotFound
        }
        cachedTeamCalendarId = id
        return id
    }
}

/// sync 오류.
enum OutlookSyncError: Error, CustomStringConvertible {
    /// 내 캘린더 목록에 ``OutlookSyncService/teamCalendarName`` 이 없음.
    case teamCalendarNotFound

    var description: String { "\(OutlookSyncService.teamCalendarName) 캘린더를 찾지 못함" }
}

// MARK: - 순수 규칙 (단위 테스트 대상)

extension OutlookSyncService {

    /// 기본 동기화 범위 — 오늘 기준 61일 전 ~ 93일 뒤 (약 2달 전 ~ 3달 뒤). 포그라운드 · 백그라운드 sync 공용 (#420).
    ///
    /// - Parameter today: 기준일 `yyyy-MM-dd`.
    /// - Returns: (from, to) — 둘 다 포함, `yyyy-MM-dd`.
    nonisolated static func defaultRange(today: String) -> (from: String, to: String) {
        (OutlookDay.adding(-61, to: today) ?? today, OutlookDay.adding(93, to: today) ?? today)
    }

    /// 기기 시간대 오늘 기준 ``defaultRange(today:)``.
    ///
    /// - Parameters:
    ///   - now: 현재 시각.
    ///   - timeZone: 오늘을 정할 시간대. 기본 기기 시간대.
    /// - Returns: (from, to).
    nonisolated static func defaultRange(now: Date = .now, timeZone: TimeZone = .current) -> (from: String, to: String) {
        defaultRange(today: OutlookDay.string(from: now, timeZone: timeZone))
    }

    /// 내 이름의 재택 제목만 미러 payload 로 바꾼다. 그 외 일정은 nil (미러링 안 함).
    ///
    /// - Parameters:
    ///   - event: Graph 이벤트.
    ///   - coupleId: 내 커플 id.
    ///   - uid: 내 유저 id.
    ///   - myName: 설정한 팀 캘린더 이름.
    /// - Returns: upsert payload. 대상이 아니면 nil.
    nonisolated static func mirrorPayload(for event: OutlookEventDTO, coupleId: UUID, uid: UUID, myName: String) -> OutlookMirrorSchedule? {
        guard let work = RemoteWorkSubject.parse(event.subject),
              RemoteWorkSubject.sameName(work.name, myName),
              let startDate = parseGraphDateTime(event.start.dateTime)?.date
        else { return nil }
        return OutlookMirrorSchedule(
            coupleId: coupleId,
            createdBy: uid,
            type: "schedule",
            ownerKind: "me",
            title: RemoteWorkSubject.mirrorTitle,
            startDate: startDate,
            endDate: startDate,
            allDay: false,
            startTime: "\(work.startTime):00",
            endTime: "\(work.endTime):00",
            isPrivate: false,
            source: "outlook",
            externalId: event.id
        )
    }

    /// 원본 반영 PATCH body. 바꿀 게 없으면 nil (요청 생략).
    ///
    /// - Parameters:
    ///   - original: 원본 Graph 이벤트.
    ///   - previousDate: 수정 전 미러 날짜 `yyyy-MM-dd`.
    ///   - newDate: 수정 후 미러 날짜 `yyyy-MM-dd`.
    ///   - startTime: 수정 후 시작 `HH:mm`. nil 이면 원본 제목 시각 유지.
    ///   - endTime: 수정 후 종료 `HH:mm`. nil 이면 원본 제목 시각 유지.
    /// - Returns: PATCH body.
    nonisolated static func editPatch(
        original: OutlookEventDTO,
        previousDate: String,
        newDate: String,
        startTime: String?,
        endTime: String?
    ) -> OutlookEventPatch? {
        let subject = original.subject.flatMap { orig in
            RemoteWorkSubject.parse(orig).map { work in
                RemoteWorkSubject.withTimes(orig, startTime: startTime ?? work.startTime, endTime: endTime ?? work.endTime)
            }
        }
        let shift = OutlookDay.days(from: previousDate, to: newDate) ?? 0
        let patch = OutlookEventPatch(
            subject: subject == original.subject ? nil : subject,
            start: shift != 0 ? shiftDays(original.start, by: shift) : nil,
            end: shift != 0 ? shiftDays(original.end, by: shift) : nil
        )
        return patch.subject == nil && patch.start == nil ? nil : patch
    }

    /// `2026-09-10T09:00:00.0000000` 의 날짜만 [days] 일 옮긴다. 시각 · 시간대는 그대로.
    ///
    /// - Parameters:
    ///   - value: 원본 시각.
    ///   - days: 옮길 일수 (음수 가능).
    /// - Returns: 옮긴 시각. 날짜를 못 읽으면 원본.
    nonisolated static func shiftDays(_ value: OutlookDateTime, by days: Int) -> OutlookDateTime {
        let parts = value.dateTime.split(separator: "T", maxSplits: 1)
        guard let datePart = parts.first, let shifted = OutlookDay.adding(days, to: String(datePart)) else { return value }
        var copy = value
        copy.dateTime = shifted + "T" + (parts.count > 1 ? String(parts[1]) : "")
        return copy
    }

    /// Graph 의 `2026-09-10T09:00:00.0000000` 를 (`yyyy-MM-dd`, `HH:mm:ss`) 로 나눈다.
    /// `Prefer: outlook.timezone` 으로 이미 원하는 시간대 로컬 문자열이라 자르기만 한다.
    ///
    /// - Parameter raw: Graph dateTime.
    /// - Returns: (날짜, 시각). 형식이 다르면 nil.
    nonisolated static func parseGraphDateTime(_ raw: String) -> (date: String, time: String)? {
        let trimmed = raw.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? raw
        let parts = trimmed.split(separator: "T", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let time = parts[1].count == 5 ? "\(parts[1]):00" : String(parts[1])
        return (String(parts[0]), time)
    }
}

/// `yyyy-MM-dd` 날짜 문자열 계산 (시간대 없는 달력 날짜). Kotlin `kotlinx.datetime.LocalDate` 대응.
enum OutlookDay {

    /// 날짜 계산용 그레고리력 (UTC 고정 — 서머타임 영향 없음).
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// [date] 의 [timeZone] 기준 달력 날짜.
    ///
    /// - Parameters:
    ///   - date: 시각.
    ///   - timeZone: 기준 시간대.
    /// - Returns: `yyyy-MM-dd`.
    static func string(from date: Date, timeZone: TimeZone) -> String {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let c = local.dateComponents([.year, .month, .day], from: date)
        return format(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// [ymd] 에 [days] 일을 더한 날짜.
    ///
    /// - Parameters:
    ///   - days: 더할 일수 (음수 가능).
    ///   - ymd: `yyyy-MM-dd`.
    /// - Returns: `yyyy-MM-dd`. 형식이 다르면 nil.
    static func adding(_ days: Int, to ymd: String) -> String? {
        guard let date = parse(ymd), let shifted = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
        let c = calendar.dateComponents([.year, .month, .day], from: shifted)
        return format(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// [from] 에서 [to] 까지 일수 (to 가 뒤면 양수).
    ///
    /// - Parameters:
    ///   - from: `yyyy-MM-dd`.
    ///   - to: `yyyy-MM-dd`.
    /// - Returns: 일수. 형식이 다르면 nil.
    static func days(from: String, to: String) -> Int? {
        guard let a = parse(from), let b = parse(to) else { return nil }
        return calendar.dateComponents([.day], from: a, to: b).day
    }

    private static func parse(_ ymd: String) -> Date? {
        let parts = ymd.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    private static func format(year: Int, month: Int, day: Int) -> String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}

/// MainActor 위에서 쓰는 비동기 상호 배제 (Kotlin `Mutex`). 대기 순서대로 깨운다.
@MainActor
final class AsyncMutex {

    /// 누가 잡고 있는지.
    private(set) var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// 락을 잡고 [body] 를 실행한 뒤 푼다.
    ///
    /// - Parameter body: 실행할 작업.
    /// - Returns: 작업 결과.
    func withLock<T>(_ body: () async throws -> T) async rethrows -> T {
        await lock()
        defer { unlock() }
        return try await body()
    }

    private func lock() async {
        guard isLocked else {
            isLocked = true
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    private func unlock() {
        if waiters.isEmpty {
            isLocked = false
        } else {
            waiters.removeFirst().resume()  // 락을 그대로 넘긴다
        }
    }
}

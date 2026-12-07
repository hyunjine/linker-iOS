import Foundation
import SwiftUI
import Supabase

/// 오늘 일정 · 할 일 · 달력 · 디데이를 위젯 payload 로 만든다. Kotlin `TodayWidgetPayloadBuilder` 이식 (#456).
///
/// - 세션이 준비되지 않았거나 일정 조회가 실패하면 **payload 를 만들지 않는다** (nil, #367) — 호출부는 기존 위젯 파일을 그대로 둔다.
/// - 로그아웃이면 빈 payload — 이전 계정 데이터가 위젯에 남지 않게 비운다.
/// - 색 · 공휴일 · 디데이 조회 실패는 기본값으로 대신한다 (위젯 렌더는 계속돼야 한다).
struct WidgetPayloadBuilder: Sendable {

    /// 세션 복원 · 갱신을 기다리는 최대 시간. silent push 실행 한도 (~30초) 안에 끝나도록.
    static let sessionWaitTimeout: Duration = .seconds(15)

    /// 이 시간 (초) 안에 만료될 토큰은 미리 갱신하고 조회한다.
    static let tokenExpiryMargin: TimeInterval = 60

    private let client: SupabaseClient
    private let schedules: SchedulesRepository
    private let users: UsersRepository
    private let couples: CouplesRepository
    private let specialDays: SpecialDayRepository

    /// - Parameters:
    ///   - client: 뷰어 id 를 읽을 Supabase 클라이언트.
    ///   - specialDays: 공휴일 캐시.
    init(client: SupabaseClient = SupabaseProvider.client, specialDays: SpecialDayRepository = .shared) {
        self.client = client
        self.schedules = SchedulesRepository(client: client)
        self.users = UsersRepository(client: client)
        self.couples = CouplesRepository(client: client)
        self.specialDays = specialDays
    }

    /// 세션을 확인하고 payload 를 만든다.
    ///
    /// - Parameters:
    ///   - session: 세션 관리자. 조회 전에 `awaitUsableSession` 으로 세션을 확정한다.
    ///   - now: 기준 시각 (오늘 판정).
    /// - Returns: payload. nil 이면 기존 위젯 파일을 유지해야 한다.
    @MainActor
    func build(session: SessionManager, now: Date = Date()) async -> WidgetPayload? {
        let today = WidgetDate.string(from: now, calendar: .current)
        switch await session.awaitUsableSession(
            timeout: Self.sessionWaitTimeout,
            expiryMargin: Self.tokenExpiryMargin,
            logTag: "Widget"
        ) {
        case .ready:
            return await buildPayload(today: today)
        case .loggedOut:
            return Self.loggedOutPayload(today: today)
        case .unavailable:
            print("[Widget] 세션 미준비 — 기존 위젯 유지")
            return nil
        }
    }

    /// 로그아웃 상태의 빈 payload. 색은 로그인 상태의 기본 fallback 과 같다.
    ///
    /// - Parameter today: 오늘 `yyyy-MM-dd`.
    /// - Returns: 빈 payload.
    static func loggedOutPayload(today: String) -> WidgetPayload {
        WidgetPayload(
            date: today,
            items: [],
            meColorHex: hex(LinkerColor.calendarColor(for: nil)),
            partnerColorHex: hex(LinkerColor.calendarColor(for: "pink")),
            usColorHex: hex(LinkerColor.calendarPurple)
        )
    }

    /// 로그인 상태 payload. 일정 조회가 하나라도 실패하면 nil.
    ///
    /// - Parameter today: 오늘 `yyyy-MM-dd`.
    /// - Returns: payload.
    private func buildPayload(today: String) async -> WidgetPayload? {
        guard let todayDate = WidgetDate.parse(today), let todayDay = CalendarDate(iso: today) else { return nil }
        let viewerID = client.auth.currentUser?.id
        let (year, month) = WidgetDate.yearMonth(of: todayDate)

        let todayRows: [Schedule], openRows: [Schedule], monthRows: [Schedule]
        do {
            async let t = schedules.list(from: todayDay, to: todayDay)
            async let o = schedules.listOpenTasks(upTo: today)
            async let m = schedules.list(
                from: CalendarDate(year: year, month: month, day: 1),
                to: CalendarDate(year: year, month: month, day: CalendarDate.daysInMonth(year: year, month: month))
            )
            (todayRows, openRows, monthRows) = try await (t, o, m)
        } catch {
            print("[Widget] 일정 조회 실패 — 기존 위젯 유지: \(error)")
            return nil
        }

        // 색 · 디데이 · 공휴일은 실패해도 기본값으로 렌더한다.
        async let mineResult = try? users.myProfile()
        async let partnerResult = try? users.partnerProfile()
        async let coupleResult = try? couples.myCouple()
        async let holidayResult = specialDays.year(year, kind: .holiday)
        let mine = await mineResult ?? nil
        let partner = await partnerResult ?? nil
        let couple = await coupleResult ?? nil
        let holidayRows = await holidayResult

        let anchor = couple?.ddayAnchorDate.flatMap(WidgetDate.parse)
        let next = anchor.flatMap { Self.nextMilestone(anchor: $0, today: todayDate) }
        let usColor = CouplesRepository.resolveUsCalendarColorID(coupleColor: couple?.usCalendarColor, myColor: mine?.usCalendarColor)
            .map { LinkerColor.calendarColor(for: $0) } ?? LinkerColor.calendarPurple

        return WidgetPayload(
            date: today,
            items: Self.items(from: todayRows, viewerID: viewerID, today: today),
            meColorHex: Self.hex(LinkerColor.calendarColor(for: mine?.calendarColor)),
            partnerColorHex: Self.hex(LinkerColor.calendarColor(for: partner?.calendarColor ?? "pink")),
            usColorHex: Self.hex(usColor),
            openTasks: Self.openTasks(from: openRows, viewerID: viewerID),
            monthEvents: Self.monthEvents(from: monthRows, viewerID: viewerID),
            holidays: Self.holidays(from: holidayRows, year: year, month: month),
            ddayAnchorDate: anchor.map { WidgetDate.string(from: $0) },
            ddayNextMilestoneLabel: next?.label,
            ddayNextMilestoneDate: next.map { WidgetDate.string(from: $0.date) },
            ddayNextMilestoneDelta: next.map { WidgetDate.days(from: todayDate, to: $0.date) }
        )
    }

    // MARK: - 순수 변환 (Kotlin 과 같은 규칙)

    /// 오늘 목록. 상대방 할 일 · 완료한 할 일을 빼고 할 일 → 시각 있는 일정 (시간순) → 종일 일정 순 (#351 · #382).
    /// 같은 그룹 안에서는 조회 순서를 유지한다.
    ///
    /// - Parameters:
    ///   - rows: 오늘과 겹치는 스케줄.
    ///   - viewerID: 현재 유저 id.
    ///   - today: 오늘 `yyyy-MM-dd`. 오늘 시작하는 일정에만 `startTime` · `endTime` 을 싣는다 (#519). nil 이면 싣지 않는다.
    /// - Returns: 위젯 항목.
    static func items(from rows: [Schedule], viewerID: UUID?, today: String? = nil) -> [WidgetPayloadItem] {
        rows.filter { !isPartnerTask($0, viewerID: viewerID) && !($0.type == "task" && $0.isDone) }
            .enumerated()
            .map { index, row -> (index: Int, time: String?, item: WidgetPayloadItem) in
                let isTask = row.type == "task"
                let time = isTask || row.allDay ? nil : row.startTime
                let item = WidgetPayloadItem(
                    id: row.id.uuidString.lowercased(),
                    title: row.title,
                    timeLabel: koreanClock(time),
                    ownerKind: row.ownerKind(forViewer: viewerID),
                    isTask: isTask,
                    isDone: row.isDone,
                    startTime: row.startDate == today ? time.map { String($0.prefix(5)) } : nil,
                    endTime: row.startDate == today && row.endDate == today && time != nil
                        ? row.endTime.map { String($0.prefix(5)) } : nil
                )
                return (index, time, item)
            }
            .sorted { lhs, rhs in
                let lg = lhs.item.isTask ? 0 : 1, rg = rhs.item.isTask ? 0 : 1
                if lg != rg { return lg < rg }
                switch (lhs.time, rhs.time) {
                case let (l?, r?) where l != r: return l < r  // "HH:MM:SS" 사전순 = 시간순
                case (.some, nil): return true
                case (nil, .some): return false
                default: return lhs.index < rhs.index
                }
            }
            .map(\.item)
    }

    /// 분할 위젯 미완료 할 일 (상대방 할 일 제외). 조회 순서 (오래된 것 먼저) 유지.
    ///
    /// - Parameters:
    ///   - rows: 미완료 할 일.
    ///   - viewerID: 현재 유저 id.
    /// - Returns: 위젯 항목.
    static func openTasks(from rows: [Schedule], viewerID: UUID?) -> [WidgetPayloadOpenTask] {
        rows.filter { !isPartnerTask($0, viewerID: viewerID) }.map {
            WidgetPayloadOpenTask(
                id: $0.id.uuidString.lowercased(),
                title: $0.title,
                startDate: $0.startDate,
                ownerKind: $0.ownerKind(forViewer: viewerID)
            )
        }
    }

    /// 달력 위젯 점 표시용. 시작 날짜별 주인 목록 (등장 순 · 중복 제거). 상대방 할 일 제외.
    ///
    /// - Parameters:
    ///   - rows: 이번 달과 겹치는 스케줄.
    ///   - viewerID: 현재 유저 id.
    /// - Returns: 날짜 → 주인 목록.
    static func monthEvents(from rows: [Schedule], viewerID: UUID?) -> [String: [String]] {
        var result: [String: [String]] = [:]
        for row in rows where !isPartnerTask(row, viewerID: viewerID) {
            let owner = row.ownerKind(forViewer: viewerID)
            var owners = result[row.startDate, default: []]
            if !owners.contains(owner) { owners.append(owner) }
            result[row.startDate] = owners
        }
        return result
    }

    /// 이번 달 공휴일 `yyyy-MM-dd` (중복 제거).
    ///
    /// - Parameters:
    ///   - days: 한 해 특일 목록.
    ///   - year: 연도.
    ///   - month: 월 (1–12).
    /// - Returns: 공휴일 날짜.
    static func holidays(from days: [SpecialDay], year: Int, month: Int) -> [String] {
        var seen = Set<String>()
        return days.compactMap { day -> String? in
            guard day.isHoliday, day.locdate > 0 else { return nil }
            let y = day.locdate / 10000, m = (day.locdate / 100) % 100, d = day.locdate % 100
            guard y == year, m == month else { return nil }
            let value = String(format: "%04d-%02d-%02d", y, m, d)
            return seen.insert(value).inserted ? value : nil
        }
    }

    /// 오늘 이후 (오늘 포함) 가장 가까운 기념일. N일 = 시작일 + (N-1) 일, N주년 = 시작일 + N 년 (앱 디데이 화면과 같은 규칙).
    ///
    /// - Parameters:
    ///   - anchor: 디데이 시작 날짜 (UTC 자정).
    ///   - today: 오늘 (UTC 자정).
    /// - Returns: 라벨 · 날짜. 없으면 nil.
    static func nextMilestone(anchor: Date, today: Date) -> (label: String, date: Date)? {
        // 「함께한 날」 위젯과 같은 규칙을 쓰도록 공용 계산에 맡긴다 (#519).
        WidgetGlance.nextMilestone(anchor: anchor, today: today).map { (label: $0.label, date: $0.date) }
    }

    /// "HH:MM:SS" → "오전 10:00" / "오후 06:00". nil · 형식 오류는 nil. Kotlin `toKoreanClock` 이식.
    ///
    /// - Parameter time: DB 시각 문자열.
    /// - Returns: 한국어 시각.
    static func koreanClock(_ time: String?) -> String? {
        guard let time, time.count >= 5, let hour = Int(time.prefix(2)) else { return nil }
        let minute = time.dropFirst(3).prefix(2)
        let (period, hour12): (String, Int) = switch hour {
        case 0: ("오전", 12)
        case ..<12: ("오전", hour)
        case 12: ("오후", 12)
        default: ("오후", hour - 12)
        }
        return "\(period) \(String(format: "%02d", hour12)):\(minute)"
    }

    /// 보는 사람 관점에서 상대방 소유의 할 일인지 (#382). 상대방 "일정" 은 위젯에 보이고 "할 일" 만 숨긴다.
    ///
    /// - Parameters:
    ///   - row: 스케줄.
    ///   - viewerID: 현재 유저 id.
    /// - Returns: 상대방 할 일이면 true.
    static func isPartnerTask(_ row: Schedule, viewerID: UUID?) -> Bool {
        row.type == "task" && row.ownerKind(forViewer: viewerID) == "partner"
    }

    /// 팔레트 색 → `#RRGGBB` (알파 무시).
    ///
    /// - Parameter color: 색.
    /// - Returns: hex 문자열.
    static func hex(_ color: Color) -> String {
        let resolved = color.resolve(in: EnvironmentValues())
        func byte(_ value: Float) -> Int { min(255, max(0, Int((value * 255).rounded()))) }
        return String(format: "#%02X%02X%02X", byte(resolved.red), byte(resolved.green), byte(resolved.blue))
    }
}

/// 위젯 payload 의 `yyyy-MM-dd` 날짜 계산. 날짜 연산은 UTC 그레고리력 자정 기준이라 DST 영향이 없다.
enum WidgetDate {

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// 시각 → 그 달력 (기본: 기기 시간대) 기준 날짜 문자열.
    ///
    /// - Parameters:
    ///   - date: 시각.
    ///   - calendar: 날짜를 자를 달력. 기본은 UTC (이 타입이 만든 자정 값용).
    /// - Returns: `yyyy-MM-dd`.
    static func string(from date: Date, calendar: Calendar? = nil) -> String {
        let c = (calendar ?? utc).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// `yyyy-MM-dd` → UTC 자정. 형식이 틀리거나 없는 날짜면 nil.
    ///
    /// - Parameter string: 날짜 문자열.
    /// - Returns: UTC 자정.
    static func parse(_ string: String) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: utc) else { return nil }
        return utc.date(from: components)
    }

    /// 연 · 월.
    ///
    /// - Parameter date: UTC 자정.
    /// - Returns: (연, 월).
    static func yearMonth(of date: Date) -> (Int, Int) {
        let c = utc.dateComponents([.year, .month], from: date)
        return (c.year ?? 0, c.month ?? 0)
    }

    /// 날짜 더하기 (일).
    ///
    /// - Parameters:
    ///   - days: 더할 일수.
    ///   - date: 기준 UTC 자정.
    /// - Returns: 결과 날짜.
    static func adding(days: Int, to date: Date) -> Date {
        utc.date(byAdding: .day, value: days, to: date)!
    }

    /// 날짜 더하기 (월). 말일은 그 달 마지막 날로 맞춘다.
    ///
    /// - Parameters:
    ///   - months: 더할 개월 수.
    ///   - date: 기준 UTC 자정.
    /// - Returns: 결과 날짜.
    static func adding(months: Int, to date: Date) -> Date {
        utc.date(byAdding: .month, value: months, to: date)!
    }

    /// 날짜 더하기 (년). 2월 29일은 평년에 2월 28일로 맞춘다 (kotlinx-datetime 과 같음).
    ///
    /// - Parameters:
    ///   - years: 더할 연수.
    ///   - date: 기준 UTC 자정.
    /// - Returns: 결과 날짜.
    static func adding(years: Int, to date: Date) -> Date {
        utc.date(byAdding: .year, value: years, to: date)!
    }

    /// 두 날짜 사이 일수 (`to - from`).
    ///
    /// - Parameters:
    ///   - from: 시작 UTC 자정.
    ///   - to: 끝 UTC 자정.
    /// - Returns: 일수.
    static func days(from: Date, to: Date) -> Int {
        utc.dateComponents([.day], from: from, to: to).day ?? 0
    }
}

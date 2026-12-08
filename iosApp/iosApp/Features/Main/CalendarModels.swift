import SwiftUI

// 메인 캘린더 · 날짜 상세가 쓰는 화면 모델. Kotlin `MainScreen.kt` · `DayDetailSheet.kt` 의 data class 이식.

/// 하루 셀 이벤트 종류. 셀 안 정렬 우선순위는 ``priority`` (낮을수록 먼저).
enum CalendarEventType: Hashable, Sendable {
    /// 법정 공휴일 (빨강).
    case holiday
    /// 커플 기념일 · 디데이 milestone (보라 · Us 색).
    case anniversary
    /// 절기 (회색).
    case season
    /// 커플 · 개인 일정.
    case personal

    /// 셀 chip 정렬 순서.
    var priority: Int {
        switch self {
        case .holiday: 0
        case .anniversary: 1
        case .season: 2
        case .personal: 3
        }
    }
}

/// 일정 · 할 일의 소유자 태그 (보는 사람 관점). pill 색은 ``OwnerColors`` 가 정한다.
enum DayOwner: String, Hashable, Sendable {
    case me, partner, us

    /// pill 라벨.
    var label: String {
        switch self {
        case .me: "나"
        case .partner: "상대방"
        case .us: "우리"
        }
    }

    /// `me` · `partner` · 그 외 (`us`) 문자열 → 태그.
    ///
    /// - Parameter kind: 보는 사람 관점 owner_kind.
    init(kind: String) {
        self = DayOwner(rawValue: kind) ?? .us
    }
}

/// 하루 셀 chip 한 개.
struct CalendarEvent: Hashable, Sendable {
    /// 표시 라벨 (원본 그대로 — chip 에서는 괄호 앞까지만 그린다).
    let label: String
    /// 종류.
    let type: CalendarEventType
    /// 일정 chip 의 소유자별 색. nil 이면 종류 기본 팔레트.
    var tint: Color?
    /// 원본 식별자. 월 캐시가 ±7일 겹쳐 같은 일정이 두 달 버킷에 담길 때 이 값으로 중복을 거른다.
    var id: String?
    /// 일정 chip 의 소유자 — 드로워 "내 · 상대방 · 공동 캘린더" 토글 필터. 특일은 nil.
    var owner: DayOwner?
}

/// 하루 셀 부가 정보.
struct CalendarDayEntry: Hashable, Sendable {
    var events: [CalendarEvent] = []
    /// 음력 표기 (예: "7.15"). 없으면 nil.
    var lunarLabel: String?
}

/// 날짜 → 셀 정보.
typealias CalendarEntries = [CalendarDate: CalendarDayEntry]

/// 표시할 달.
struct YearMonth: Hashable, Comparable, Sendable {
    let year: Int
    /// 1...12.
    let month: Int

    /// `months` 개월 뒤 (음수면 앞).
    ///
    /// - Parameter months: 이동할 개월 수.
    /// - Returns: 이동한 달.
    func plusMonths(_ months: Int) -> YearMonth {
        let total = year * 12 + (month - 1) + months
        let y = Int((Double(total) / 12).rounded(.down))
        return YearMonth(year: y, month: total - y * 12 + 1)
    }

    /// `other` 로부터 몇 개월 뒤인지. `other.plusMonths(monthsSince(other)) == self`.
    ///
    /// - Parameter other: 기준 달.
    /// - Returns: 개월 수.
    func monthsSince(_ other: YearMonth) -> Int {
        (year - other.year) * 12 + (month - other.month)
    }

    /// 1일.
    var firstDay: CalendarDate { CalendarDate(year: year, month: month, day: 1) }

    /// 날짜가 속한 달.
    ///
    /// - Parameter date: 날짜.
    init(_ date: CalendarDate) {
        self.init(year: date.year, month: date.month)
    }

    /// - Parameters:
    ///   - year: 연도.
    ///   - month: 월 (1...12).
    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    static func < (lhs: YearMonth, rhs: YearMonth) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }
}

/// 체크박스 할 일 한 개.
struct DayTask: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    var isDone: Bool
    let owner: DayOwner
    /// 보는 사람이 만든 할 일인지. 완료 토글은 만든 사람만 (#197).
    let createdByMe: Bool
}

/// 시각 있는 일정.
struct TimedSchedule: Identifiable, Hashable, Sendable {
    let id: UUID
    /// "오전 10:00" 처럼 포맷된 시작 시각.
    let startTime: String
    let endTime: String?
    let title: String
    let owner: DayOwner
}

/// 종일 일정.
struct AllDaySchedule: Identifiable, Hashable, Sendable {
    let id: UUID
    let title: String
    let owner: DayOwner
    /// true 면 탭해도 편집 화면으로 가지 않는다 (디데이 milestone · 생일 자동 등록, #329 · #334).
    var readOnly = false
}

/// 날짜 상세 시트 내용.
struct DayDetail: Hashable, Sendable {
    let date: CalendarDate
    var lunarLabel: String?
    var tasks: [DayTask] = []
    var timedSchedules: [TimedSchedule] = []
    var allDaySchedules: [AllDaySchedule] = []
    /// 타임라인 보기 항목 (#547). 목록과 같은 rows 에서 ``TimelineItemMapper`` 로 만든다.
    var timelineItems: [TimelineItem] = []
}

// MARK: - 병합 · 필터

enum CalendarEntriesMerge {

    /// 두 맵을 병합한다. 같은 날짜면 events 를 이어 붙이고 (base + override), 음력은 override 우선.
    /// id 있는 chip 은 중복을 거른다 (월 캐시 ±7일 겹침).
    ///
    /// - Parameters:
    ///   - base: 아래 깔 맵.
    ///   - override: 위에 얹을 맵.
    /// - Returns: 병합 결과.
    static func merge(_ base: CalendarEntries, _ override: CalendarEntries) -> CalendarEntries {
        if override.isEmpty { return base }
        if base.isEmpty { return override }
        var out = base
        for (date, ov) in override {
            if let b = out[date] {
                out[date] = CalendarDayEntry(events: distinctByID(b.events + ov.events), lunarLabel: ov.lunarLabel ?? b.lunarLabel)
            } else {
                out[date] = ov
            }
        }
        return out
    }

    /// 드로워 "공휴일 · 절기" 토글로 특일 chip 을 거른다. 남는 게 없으면 그 날짜를 뺀다.
    ///
    /// - Parameters:
    ///   - entries: 특일 맵.
    ///   - display: 표시 옵션.
    /// - Returns: 걸러진 맵.
    static func filterSpecialDays(_ entries: CalendarEntries, display: DrawerDisplayState) -> CalendarEntries {
        if display.showHolidays && display.showSolarTerms { return entries }
        return filter(entries) { event in
            switch event.type {
            case .holiday: display.showHolidays
            case .season: display.showSolarTerms
            case .anniversary, .personal: true
            }
        }
    }

    /// 드로워 "내 · 상대방 · 공동 캘린더" 토글로 일정 chip 을 거른다. owner 없는 chip 은 통과.
    ///
    /// - Parameters:
    ///   - entries: 일정 맵.
    ///   - display: 표시 옵션.
    /// - Returns: 걸러진 맵.
    static func filterOwners(_ entries: CalendarEntries, display: DrawerDisplayState) -> CalendarEntries {
        if display.showMyCalendar && display.showPartnerCalendar && display.showSharedCalendar { return entries }
        return filter(entries) { event in
            switch event.owner {
            case .me: display.showMyCalendar
            case .partner: display.showPartnerCalendar
            case .us: display.showSharedCalendar
            case nil: true
            }
        }
    }

    private static func filter(_ entries: CalendarEntries, keep: (CalendarEvent) -> Bool) -> CalendarEntries {
        var out: CalendarEntries = [:]
        for (date, entry) in entries {
            let kept = entry.events.filter(keep)
            if !kept.isEmpty || entry.lunarLabel != nil {
                out[date] = CalendarDayEntry(events: kept, lunarLabel: entry.lunarLabel)
            }
        }
        return out
    }

    private static func distinctByID(_ events: [CalendarEvent]) -> [CalendarEvent] {
        var seen = Set<String>()
        return events.filter { event in
            guard let id = event.id else { return true }
            return seen.insert(id).inserted
        }
    }
}

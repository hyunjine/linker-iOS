import Foundation

// Kotlin `feature/schedule/ScheduleModels.kt` 이식. 일정 편집 화면 · SchedulesRepository 가 공유하는 도메인 모델.

/// 일정의 성격. 세그먼트 UI 는 두 항목 (`할 일` / `일정`) 만 노출한다. 종일 vs 시간은 ``ScheduleDraft/allDay`` 로 구분.
enum ScheduleType: String, CaseIterable, Hashable, Sendable {
    /// 완료 체크 가능한 항목.
    case task
    /// 시간 or 종일 일정.
    case schedule

    /// 표시 라벨.
    var label: String {
        switch self {
        case .task: "할 일"
        case .schedule: "일정"
        }
    }

    /// DB `schedules.type` 값.
    var dbValue: String { rawValue }

    /// 라우트 진입 종류 → 일정 종류.
    ///
    /// - Parameter entry: 라우트 연관값.
    init(_ entry: ScheduleEntryType) {
        switch entry {
        case .task: self = .task
        case .schedule: self = .schedule
        }
    }
}

/// 시간 있는 일정의 알림 메뉴 항목 (#251). DB `reminder_enabled` + `reminder_minutes_before`.
///
/// ``none`` (알림 없음, #504) 은 `reminder_enabled = false` 에 대응하고, 분 값은 건드리지 않는다.
/// 나머지는 `reminder_enabled = true` + 시작 몇 분 전. 메뉴 순서는 `allCases` 순서라 ``none`` 이 맨 위.
enum ReminderOffset: CaseIterable, Hashable, Sendable {
    case none
    case atTime
    case fiveMinutes
    case tenMinutes
    case fifteenMinutes
    case thirtyMinutes
    case oneHour

    /// 분 값. ``none`` 은 분 값이 없어 nil.
    var minutesBefore: Int? {
        switch self {
        case .none: nil
        case .atTime: 0
        case .fiveMinutes: 5
        case .tenMinutes: 10
        case .fifteenMinutes: 15
        case .thirtyMinutes: 30
        case .oneHour: 60
        }
    }

    /// 표시 라벨.
    var label: String {
        switch self {
        case .none: "알림 없음"
        case .atTime: "정각"
        case .fiveMinutes: "5분 전"
        case .tenMinutes: "10분 전"
        case .fifteenMinutes: "15분 전"
        case .thirtyMinutes: "30분 전"
        case .oneHour: "1시간 전"
        }
    }

    /// 신규 일정 기본값 — 정각 (#504). 기존 일정은 저장값을 그대로 쓴다.
    ///
    /// DB 컬럼 기본값 (`reminder_minutes_before default 5`) 과 다르지만, 앱은 insert 마다 값을 명시해 DB 기본값을 쓰지 않는다.
    static let `default`: ReminderOffset = .atTime

    /// DB 값 → 항목. 꺼져 있으면 ``none``, 알 수 없는 분 값은 기본값.
    ///
    /// - Parameters:
    ///   - enabled: `reminder_enabled`.
    ///   - minutes: `reminder_minutes_before`.
    /// - Returns: 대응 항목.
    static func from(enabled: Bool, minutes: Int) -> ReminderOffset {
        guard enabled else { return .none }
        return allCases.first { $0 != .none && $0.minutesBefore == minutes } ?? .default
    }
}

/// 할 일의 알림 메뉴 항목 (#562). DB `reminder_enabled`.
///
/// ``none`` (알림 없음) 은 `reminder_enabled = false` 에 대응하고, 알림 시각 (`reminder_time`) 은 건드리지 않는다.
/// ``atTime`` 은 `reminder_enabled = true` + 고른 시각. 메뉴 순서는 `allCases` 순서라 ``none`` 이 맨 위.
enum TaskReminderMode: CaseIterable, Hashable, Sendable {
    case none
    case atTime

    /// 표시 라벨.
    var label: String {
        switch self {
        case .none: "알림 없음"
        case .atTime: "시각 지정"
        }
    }

    /// DB 값 → 항목.
    ///
    /// - Parameter enabled: `reminder_enabled`.
    /// - Returns: 대응 항목.
    static func from(enabled: Bool) -> TaskReminderMode {
        enabled ? .atTime : .none
    }
}

/// 일정 소유자 (보는 사람 관점). 편집 · 삭제 권한 판단에 사용.
enum ScheduleOwner: String, CaseIterable, Hashable, Sendable {
    case me
    /// 상대방 일정은 조회만 가능.
    case partner
    /// 양쪽 다 편집 · 삭제 가능.
    case us

    /// 표시 라벨.
    var label: String {
        switch self {
        case .me: "나"
        case .partner: "상대방"
        case .us: "공동"
        }
    }

    /// DB `owner_kind` 값.
    var dbValue: String { rawValue }
}

/// 반복 시리즈 인스턴스를 편집 · 삭제할 때 적용 범위.
enum SeriesEditScope: Sendable {
    /// 이 스케줄만 — 인스턴스를 시리즈에서 떼어 단독 row 로.
    case onlyThis
    /// 이후 모든 반복 — 현재 인스턴스 이후 시리즈 rows 에 일괄 반영.
    case thisAndFuture
}

/// 반복 규칙. 종료 날짜는 ``ScheduleDraft/repeatEndDate`` 로 따로 둔다.
enum RepeatRule: Hashable, Sendable {
    case none
    case daily
    /// 매주 — 요일 다중 선택.
    case weekly(Set<Weekday>)
    /// 매월 — 기준 일.
    case monthly(day: Int)
    /// 매년 — 기준 월 · 일.
    case yearly(month: Int, day: Int)

    /// 표시 라벨.
    var label: String { kind.label }

    /// 서브값을 뺀 종류.
    var kind: RepeatKind {
        switch self {
        case .none: .none
        case .daily: .daily
        case .weekly: .weekly
        case .monthly: .monthly
        case .yearly: .yearly
        }
    }
}

/// ``RepeatRule`` 의 종류 (서브값 없이). 반복 메뉴 피커의 옵션.
enum RepeatKind: CaseIterable, Hashable, Sendable {
    case none, daily, weekly, monthly, yearly

    /// 표시 라벨.
    var label: String {
        switch self {
        case .none: "반복 안함"
        case .daily: "매일"
        case .weekly: "매주"
        case .monthly: "매월"
        case .yearly: "매년"
        }
    }

    /// 반복 종료일 기본값. 종류마다 몇 건 ~ 십수 건이 생기는 기간으로 둔다 (#471).
    ///
    /// 시작일 그대로 두면 「매주」를 골라도 1건만 생기고, 일괄 1년 뒤로 두면 연도 휠을 놓쳤을 때 매일 반복이
    /// 365건이 된다 (#159). 매일 · 매주는 짧게 잡아 실수해도 피해가 작게 한다.
    ///
    /// - Parameter anchor: 일정 시작일.
    /// - Returns: 매일 1개월 · 매주 3개월 · 매월 1년 · 매년 5년 뒤. 반복 없음은 시작일.
    func defaultEndDate(from anchor: CalendarDate) -> CalendarDate {
        switch self {
        case .none: anchor
        case .daily: anchor.adding(months: 1)
        case .weekly: anchor.adding(months: 3)
        case .monthly: anchor.adding(years: 1)
        case .yearly: anchor.adding(years: 5)
        }
    }

    /// 이 종류로 전환한 규칙. 같은 종류면 기존 서브값을 유지하고, 아니면 기준일로 기본값을 만든다.
    ///
    /// - Parameters:
    ///   - current: 지금 규칙.
    ///   - anchor: 기본값 산정 기준일 (일정 시작일).
    /// - Returns: 전환된 규칙.
    func rule(from current: RepeatRule, anchor: CalendarDate) -> RepeatRule {
        if current.kind == self { return current }
        switch self {
        case .none: return .none
        case .daily: return .daily
        case .weekly: return .weekly([anchor.weekday])
        case .monthly: return .monthly(day: anchor.day)
        case .yearly: return .yearly(month: anchor.month, day: anchor.day)
        }
    }
}

/// 편집 중인 일정. 화면이 소유하고 저장 시점에 커밋한다.
///
/// - `startTime` · `endTime` 은 `"HH:mm"` (24h, 5분 스텝).
/// - `repeat` 가 `.none` 이 아니면 `repeatEndDate` 가 함께 있어야 한다 (``selectRepeat(_:keepsEndDate:)`` 가 강제). 저장 시 종료일까지 인스턴스를 미리 만든다.
struct ScheduleDraft: Hashable, Sendable {
    var title: String = ""
    var startDate: CalendarDate
    var endDate: CalendarDate
    var type: ScheduleType = .schedule
    var allDay: Bool = false
    var startTime: String? = ScheduleDraft.defaultStartTimeNow()
    var endTime: String? = ScheduleDraft.defaultEndTimeNow()
    var `repeat`: RepeatRule = .none
    var repeatEndDate: CalendarDate?
    /// 시간 있는 일정의 알림 — 시작 몇 분 전 (#251). ``reminderEnabled`` 가 false 여도 값은 남겨 둔다.
    var reminderMinutesBefore: Int = ReminderOffset.default.minutesBefore ?? 0
    /// 알림 on/off. false 면 「알림 없음」. 시간 있는 일정 (#504) · 할 일 (#562) 이 쓴다. 종일 일정은 쓰지 않는다.
    var reminderEnabled: Bool = true
    /// 불러온 row 의 `reminder_enabled`. 신규는 true. 저장 때 이 컬럼을 보낼지 판단한다 (``reminderEnabledForDB``).
    var loadedReminderEnabled: Bool = true
    /// 종일 · 할 일의 알림 시각 `"HH:mm"` (#251).
    var reminderTime: String = ScheduleDraft.defaultTaskReminderTime
    var owner: ScheduleOwner = .me
    /// 비공개 — 파트너에게 RLS 로 감춘다. `owner = .us` 와는 상호 배제.
    var isPrivate: Bool = false
    /// 원본 row 의 created_by. 신규는 nil.
    var createdBy: UUID?
    /// 반복 시리즈 id. 시리즈 인스턴스 편집이면 채워진다.
    var seriesID: UUID?
    /// 생성 출처 (`internal` · `outlook` · `dday_milestone`). Outlook 재택 미러 (#455) 는 저장 · 삭제 후 원본도 갱신해야 한다.
    var source: String = "internal"
    /// 외부 provider 이벤트 id (Outlook Graph event.id).
    var externalID: String?

    /// 지금 보는 사람이 편집할 수 있는지 (상대방 일정이 아닐 때).
    var isEditableByCurrentUser: Bool { owner != .partner }

    /// 시각 행 노출 여부 — 일정 유형이고 종일이 아닐 때.
    var showsTimeRows: Bool { type == .schedule && !allDay }

    /// 종일 토글 노출 여부 — 일정 유형일 때.
    var showsAllDayToggle: Bool { type == .schedule }

    /// 시간 있는 일정의 알림 메뉴 항목 (#504). 꺼져 있으면 ``ReminderOffset/none``.
    var reminderOffset: ReminderOffset {
        ReminderOffset.from(enabled: reminderEnabled, minutes: reminderMinutesBefore)
    }

    /// 알림 메뉴 항목을 고른다 (#504).
    ///
    /// 「알림 없음」 은 ``reminderEnabled`` 만 끄고 분 값은 남긴다 — `reminder_minutes_before` 는 NOT NULL 이고,
    /// 1.x 앱은 분 값만 읽으므로 의미 있는 값을 유지한다. 나머지는 켜고 분 값을 바꾼다.
    ///
    /// - Parameter offset: 고른 항목.
    mutating func selectReminder(_ offset: ReminderOffset) {
        guard let minutes = offset.minutesBefore else {
            reminderEnabled = false
            return
        }
        reminderEnabled = true
        reminderMinutesBefore = minutes
    }

    /// 할 일의 알림 메뉴 항목 (#562). 꺼져 있으면 ``TaskReminderMode/none``.
    var taskReminderMode: TaskReminderMode {
        TaskReminderMode.from(enabled: reminderEnabled)
    }

    /// 할 일의 알림 메뉴 항목을 고른다 (#562).
    ///
    /// 「알림 없음」 은 ``reminderEnabled`` 만 끄고 ``reminderTime`` 은 남긴다 — `reminder_time` 은 NOT NULL 이고,
    /// 다시 켜면 이전 시각이 그대로 보이게 한다.
    ///
    /// - Parameter mode: 고른 항목.
    mutating func selectTaskReminder(_ mode: TaskReminderMode) {
        reminderEnabled = mode == .atTime
    }

    /// 저장 body 에 실을 `reminder_enabled`. nil 이면 키를 보내지 않는다.
    ///
    /// 켜짐 → 켜짐 (신규 포함) 은 DB 기본값 · 기존 값이 이미 true 라 보낼 필요가 없다.
    /// 그래서 컬럼 (#504 migration) 이 아직 없는 DB 에서도 「알림 없음」 을 쓰지 않는 저장은 그대로 동작한다.
    var reminderEnabledForDB: Bool? {
        reminderEnabled && loadedReminderEnabled ? nil : reminderEnabled
    }

    /// 시작 시각을 바꾼다. 같은 날 일정이면 종료 시각도 같은 만큼 옮겨 기존 길이를 유지한다 (#471).
    ///
    /// 옮긴 종료가 자정을 넘으면 그날 마지막 칸 (23:55) 에 맞춘다 — 같은 날 일정은 종료 ≥ 시작이어야 하므로.
    /// 여러 날 일정은 시작 · 종료 시각이 서로 다른 날이라 종료를 건드리지 않는다.
    ///
    /// - Parameter time: 새 시작 시각 `"HH:mm"`.
    mutating func moveStartTime(to time: String) {
        defer { startTime = time }
        guard startDate == endDate, let newStart = HourMinuteText.minutes(time) else { return }
        let lastSlot = HourMinuteText.lastSlotOfDay
        if let oldStart = startTime.flatMap(HourMinuteText.minutes), let oldEnd = endTime.flatMap(HourMinuteText.minutes) {
            let duration = max(oldEnd - oldStart, 0)
            endTime = HourMinuteText.format(totalMinutes: min(newStart + duration, lastSlot))
        } else if let end = endTime, HourMinuteText.compare(end, time) < 0 {
            // 원래 시작이 없으면 길이를 알 수 없다 — 1시간짜리로 맞춘다.
            endTime = HourMinuteText.format(totalMinutes: min(newStart + 60, lastSlot))
        }
    }

    /// 반복 종류를 고른다 (반복 메뉴 피커, #504).
    ///
    /// 같은 종류면 서브값을 유지하고, 아니면 시작일 기준 기본값을 만든다 (``RepeatKind/rule(from:anchor:)``).
    /// 반복 없음이면 종료일을 지운다. 종료일은 `keepsEndDate` 가 false 거나 비어 있으면 종류별 기본값 (#471) 으로 채운다.
    ///
    /// - Parameters:
    ///   - kind: 고른 종류.
    ///   - keepsEndDate: 사용자가 종료일을 직접 골랐거나 기존 반복의 종료일을 이어받았는지.
    mutating func selectRepeat(_ kind: RepeatKind, keepsEndDate: Bool) {
        `repeat` = kind.rule(from: `repeat`, anchor: startDate)
        guard kind != .none else {
            repeatEndDate = nil
            return
        }
        if keepsEndDate, let end = repeatEndDate {
            repeatEndDate = clampedRepeatEnd(end)
        } else {
            repeatEndDate = clampedRepeatEnd(kind.defaultEndDate(from: startDate))
        }
    }

    /// 시작일을 바꾼다 (#504). 종료일 · 반복 규칙 · 반복 종료일을 새 시작일에 맞춘다.
    ///
    /// - 종료일이 시작일보다 앞서면 시작일로 맞춘다.
    /// - 반복 서브값이 옛 시작일에서 나온 기본값 (매주 = 그 요일 하나, 매월 = 그 일, 매년 = 그 월 · 일) 이면 새 시작일로 옮긴다.
    ///   반복 메뉴는 서브값을 따로 고르지 않으므로, 반복을 먼저 고르고 날짜를 바꿔도 규칙이 시작일을 따라가게 한다.
    /// - 반복 종료일은 `keepsRepeatEndDate` 면 시작일 이상으로만 맞추고, 아니면 종류별 기본값으로 다시 채운다.
    ///
    /// - Parameters:
    ///   - start: 새 시작일.
    ///   - keepsRepeatEndDate: 사용자가 반복 종료일을 직접 골랐거나 기존 반복의 종료일을 이어받았는지.
    mutating func moveStartDate(to start: CalendarDate, keepsRepeatEndDate: Bool) {
        let old = startDate
        startDate = start
        if endDate < start { endDate = start }
        switch `repeat` {
        case let .weekly(days) where days == [old.weekday]:
            `repeat` = .weekly([start.weekday])
        case let .monthly(day) where day == old.day:
            `repeat` = .monthly(day: start.day)
        case let .yearly(month, day) where month == old.month && day == old.day:
            `repeat` = .yearly(month: start.month, day: start.day)
        default:
            break
        }
        guard `repeat` != .none else { return }
        selectRepeat(`repeat`.kind, keepsEndDate: keepsRepeatEndDate)
    }

    /// 반복 종료일 선택 범위 — 시작일 ~ 시작 연도 + 10년 말일. 전개 상한 (1000) 안에서 충분한 범위.
    var repeatEndRange: ClosedRange<CalendarDate> {
        startDate...CalendarDate(year: startDate.year + 10, month: 12, day: 31)
    }

    /// 반복 종료일을 ``repeatEndRange`` 안으로 맞춘다.
    ///
    /// - Parameter date: 후보 종료일.
    /// - Returns: 범위 안의 종료일.
    func clampedRepeatEnd(_ date: CalendarDate) -> CalendarDate {
        min(max(date, repeatEndRange.lowerBound), repeatEndRange.upperBound)
    }

    /// 시각 행이 보이는데 시각이 비어 있으면 (종일 일정을 시간 일정으로 바꾼 경우 등) 기본값을 채운다 (#472).
    ///
    /// 시각 피커는 빈 값을 표시할 수 없어 기본값을 보여 주므로, 보이는 값과 저장 값이 같도록 draft 에도 넣는다.
    /// 시작은 현재 시각 5분 올림, 종료는 시작 + 1시간 (자정을 넘으면 23:55).
    mutating func fillMissingTimes() {
        guard showsTimeRows else { return }
        let start = startTime ?? ScheduleDraft.defaultStartTimeNow()
        startTime = start
        if endTime == nil {
            let startMinutes = HourMinuteText.minutes(start) ?? 0
            endTime = HourMinuteText.format(totalMinutes: min(startMinutes + 60, HourMinuteText.lastSlotOfDay))
        }
    }

    /// 종일 · 할 일 알림 시각 기본값 (오전 9시).
    static let defaultTaskReminderTime = "09:00"

    /// 신규 일정 시작 시각 기본값. 현재 시각을 5분 단위로 올린 `"HH:mm"`.
    ///
    /// - Returns: `"HH:mm"`.
    static func defaultStartTimeNow() -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let total = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let rounded = ((total + 4) / 5) * 5 % (24 * 60)
        return HourMinuteText.format(totalMinutes: rounded)
    }

    /// 신규 일정 종료 시각 기본값. 시작 + 1시간 (24시간 wrap).
    ///
    /// - Returns: `"HH:mm"`.
    static func defaultEndTimeNow() -> String {
        HourMinuteText.plusOneHour(defaultStartTimeNow())
    }
}

/// `"HH:mm"` 문자열 도우미.
enum HourMinuteText {
    /// 하루 마지막 시각 칸 (23:55, 5분 스텝) 의 분 값.
    static let lastSlotOfDay = 23 * 60 + 55

    /// 분 → `"HH:mm"`.
    ///
    /// - Parameter totalMinutes: 0 ... 1439.
    /// - Returns: `"HH:mm"`.
    static func format(totalMinutes: Int) -> String {
        String(format: "%02d:%02d", totalMinutes / 60, totalMinutes % 60)
    }

    /// `"HH:mm"` → 분. 형식이 다르면 nil.
    ///
    /// - Parameter text: `"HH:mm"`.
    /// - Returns: 0 ... 1439.
    static func minutes(_ text: String) -> Int? {
        let p = text.split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    /// `"HH:mm"` → 기준일의 그 시각 `Date` (시각 피커 바인딩용, #472). 형식이 다르면 nil.
    ///
    /// - Parameters:
    ///   - text: `"HH:mm"`.
    ///   - day: 날짜 부분으로 쓸 기준일. 기본 오늘.
    ///   - calendar: 사용할 달력. 기본 현재 달력.
    /// - Returns: 기준일의 그 시각.
    static func date(_ text: String?, on day: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let text, let total = minutes(text), (0..<(24 * 60)).contains(total) else { return nil }
        return calendar.date(bySettingHour: total / 60, minute: total % 60, second: 0, of: day)
    }

    /// `Date` 의 시 · 분 → `"HH:mm"` (#472).
    ///
    /// - Parameters:
    ///   - date: 시각.
    ///   - calendar: 사용할 달력. 기본 현재 달력.
    /// - Returns: `"HH:mm"`.
    static func string(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return format(totalMinutes: (c.hour ?? 0) * 60 + (c.minute ?? 0))
    }

    /// 1시간 뒤 (24시간 wrap).
    ///
    /// - Parameter text: `"HH:mm"`.
    /// - Returns: `"HH:mm"`.
    static func plusOneHour(_ text: String) -> String {
        format(totalMinutes: ((minutes(text) ?? 0) + 60) % (24 * 60))
    }

    /// 두 `"HH:mm"` 비교. 파싱 실패면 같다고 본다.
    ///
    /// - Parameters:
    ///   - a: 왼쪽.
    ///   - b: 오른쪽.
    /// - Returns: 음수 · 0 · 양수.
    static func compare(_ a: String, _ b: String) -> Int {
        guard let am = minutes(a), let bm = minutes(b) else { return 0 }
        return am - bm
    }

    /// `"HH:mm"` 또는 `"HH:mm:ss"` → `"오전 10:00"` (시는 2자리, 상세 시트 · 알림 시각 표기). Kotlin `toKoreanClock`.
    ///
    /// - Parameter text: 시각 문자열.
    /// - Returns: 표시 문자열. 비었거나 형식이 다르면 nil.
    static func koreanClock(_ text: String?) -> String? {
        guard let text, text.count >= 5, let h = Int(text.prefix(2)) else { return nil }
        let m = text.dropFirst(3).prefix(2)
        let (period, hour12): (String, Int) = switch h {
        case 0: ("오전", 12)
        case ..<12: ("오전", h)
        case 12: ("오후", 12)
        default: ("오후", h - 12)
        }
        return "\(period) \(String(format: "%02d", hour12)):\(m)"
    }
}

import Foundation

/// 시간대 없는 달력 날짜 (Kotlin `kotlinx.datetime.LocalDate` 대응).
///
/// DB `date` 컬럼 (`yyyy-MM-dd`) · 캘린더 셀 · 반복 일정 전개처럼 "그 날" 만 다루는 곳에 쓴다.
/// 날짜 연산은 율리우스 일수 (JDN) 로 계산해 서머타임 · 시간대 영향을 받지 않는다.
struct CalendarDate: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// 연도.
    let year: Int
    /// 월 (1...12).
    let month: Int
    /// 일 (1...31).
    let day: Int

    /// 유효성 검사 없이 만든다. 호출부가 범위를 보장할 때만 쓴다.
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - month: 월 (1...12).
    ///   - day: 일.
    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// 존재하는 날짜일 때만 만든다 (예: 평년 2/29 는 nil).
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - month: 월.
    ///   - day: 일.
    init?(validYear year: Int, month: Int, day: Int) {
        guard (1...12).contains(month), day >= 1, day <= Self.daysInMonth(year: year, month: month) else { return nil }
        self.init(year: year, month: month, day: day)
    }

    /// `Date` 를 현재 시간대 (기기 설정) 의 날짜로 바꾼다.
    ///
    /// - Parameters:
    ///   - date: 변환할 시각.
    ///   - calendar: 사용할 달력. 기본 현재 달력.
    init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// `yyyy-MM-dd` (뒤에 시각이 붙어 있어도 앞 10자만 본다) 를 파싱한다.
    ///
    /// - Parameter iso: DB 날짜 문자열.
    init?(iso: String) {
        let parts = iso.prefix(10).split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        self.init(validYear: y, month: m, day: d)
    }

    /// 오늘 (기기 시간대).
    static var today: CalendarDate { CalendarDate(Date()) }

    /// DB 형식 `yyyy-MM-dd`.
    var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }

    var description: String { iso }

    /// 기기 시간대 기준 그날 0시.
    var date: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    /// 요일.
    var weekday: Weekday {
        // JDN 0 은 월요일. (jdn + 1) % 7 → 0 = 일요일.
        Weekday(rawValue: (julianDay + 1) % 7 + 1) ?? .sunday
    }

    /// `days` 일 뒤 날짜 (음수면 앞).
    ///
    /// - Parameter days: 더할 일수.
    /// - Returns: 이동한 날짜.
    func adding(days: Int) -> CalendarDate {
        Self(julianDay: julianDay + days)
    }

    /// `months` 개월 뒤 날짜. 말일을 넘으면 그 달 말일로 맞춘다.
    ///
    /// - Parameter months: 더할 개월 수 (음수 가능).
    /// - Returns: 이동한 날짜.
    func adding(months: Int) -> CalendarDate {
        let total = year * 12 + (month - 1) + months
        let y = Int((Double(total) / 12).rounded(.down))
        let m = total - y * 12 + 1
        return CalendarDate(year: y, month: m, day: min(day, Self.daysInMonth(year: y, month: m)))
    }

    /// 이 날짜부터 `other` 까지의 일수 (`other` 가 뒤면 양수).
    ///
    /// - Parameter other: 비교할 날짜.
    /// - Returns: 일수 차.
    func days(until other: CalendarDate) -> Int {
        other.julianDay - julianDay
    }

    static func < (lhs: CalendarDate, rhs: CalendarDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// 그 달의 일수 (윤년 반영).
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - month: 월.
    /// - Returns: 28...31.
    static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: 31
        case 4, 6, 9, 11: 30
        case 2: (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28
        default: 30
        }
    }

    // MARK: - 율리우스 일수

    private var julianDay: Int {
        let a = (14 - month) / 12
        let y = year + 4800 - a
        let m = month + 12 * a - 3
        return day + (153 * m + 2) / 5 + 365 * y + y / 4 - y / 100 + y / 400 - 32045
    }

    private init(julianDay jdn: Int) {
        let a = jdn + 32044
        let b = (4 * a + 3) / 146097
        let c = a - 146097 * b / 4
        let d = (4 * c + 3) / 1461
        let e = c - 1461 * d / 4
        let m = (5 * e + 2) / 153
        self.init(
            year: 100 * b + d - 4800 + m / 10,
            month: m + 3 - 12 * (m / 10),
            day: e - (153 * m + 2) / 5 + 1
        )
    }
}

/// 요일. raw 값은 Foundation `Calendar` 의 weekday (일요일 = 1 ... 토요일 = 7) 와 같다.
enum Weekday: Int, CaseIterable, Hashable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// 한 글자 한국어 표기 ("일" ... "토").
    var koreanShort: String {
        switch self {
        case .sunday: "일"
        case .monday: "월"
        case .tuesday: "화"
        case .wednesday: "수"
        case .thursday: "목"
        case .friday: "금"
        case .saturday: "토"
        }
    }

    /// 월요일 = 0 ... 일요일 = 6 (Kotlin `DayOfWeek.ordinal`). `schedule_repeat_rules.weekly_days` bitmask 위치.
    var mondayBasedIndex: Int { (rawValue + 5) % 7 }
}

// MARK: - 디데이 · 기념일 (#451)

extension CalendarDate {
    /// 화면 표기 `yyyy. MM. dd` (Kotlin 디데이 카운터 · 다음 기념일 카드).
    var dottedSpaced: String { String(format: "%d. %02d. %02d", year, month, day) }

    /// 화면 표기 `yyyy.MM.dd` (Kotlin 디데이 milestone 행).
    var dottedCompact: String { String(format: "%d.%02d.%02d", year, month, day) }

    /// 연 수를 더한다. 2월 29일 + 1년은 2월 28일 (kotlinx `plus(YEAR)` 와 같음).
    ///
    /// - Parameter years: 더할 연 수 (음수 가능).
    /// - Returns: 이동한 날짜.
    func adding(years: Int) -> CalendarDate {
        adding(months: years * 12)
    }
}

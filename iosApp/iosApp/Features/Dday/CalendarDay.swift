import Foundation

/// 시각 · 시간대가 없는 달력 날짜 (Kotlin `kotlinx.datetime.LocalDate` 대응). DB `date` 컬럼 (`yyyy-MM-dd`) 과 1:1.
///
/// 날짜 계산은 UTC 그레고리력으로 해서 기기 시간대 · 서머타임과 무관하게 같은 결과를 낸다 (순수 함수).
/// "오늘" 만 기기 시간대로 정한다 (``today(in:now:)``).
struct CalendarDay: Hashable, Comparable, Sendable, CustomStringConvertible {
    /// 연도.
    let year: Int
    /// 월 (1...12).
    let month: Int
    /// 일 (1...31).
    let day: Int

    /// - Parameters:
    ///   - year: 연도.
    ///   - month: 월 (1...12).
    ///   - day: 일 (1...31).
    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// `yyyy-MM-dd` 문자열을 파싱한다. 존재하지 않는 날짜 (예: 2월 30일) 는 nil.
    ///
    /// - Parameter isoString: `yyyy-MM-dd`.
    init?(isoString: String) {
        let parts = isoString.split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        let candidate = CalendarDay(year: y, month: m, day: d)
        // 2월 30일 같은 값은 Calendar 가 다음 달로 넘겨 버리므로 왕복 비교로 거른다.
        guard let date = candidate.utcDate, CalendarDay(utcDate: date) == candidate else { return nil }
        self = candidate
    }

    /// DB 저장 형식 `yyyy-MM-dd`.
    var isoString: String { String(format: "%04d-%02d-%02d", year, month, day) }

    var description: String { isoString }

    /// 화면 표기 `yyyy. MM. dd` (Kotlin 디데이 카운터 · 다음 기념일 카드).
    var dottedSpaced: String { String(format: "%d. %02d. %02d", year, month, day) }

    /// 화면 표기 `yyyy.MM.dd` (Kotlin 디데이 milestone 행).
    var dottedCompact: String { String(format: "%d.%02d.%02d", year, month, day) }

    /// 날짜에 일 수를 더한다 (음수면 뺀다).
    ///
    /// - Parameter days: 더할 일 수.
    /// - Returns: 결과 날짜.
    func adding(days: Int) -> CalendarDay {
        adding(.day, days)
    }

    /// 날짜에 연 수를 더한다. 2월 29일 + 1년은 2월 28일 (kotlinx `plus(YEAR)` 와 같음).
    ///
    /// - Parameter years: 더할 연 수.
    /// - Returns: 결과 날짜.
    func adding(years: Int) -> CalendarDay {
        adding(.year, years)
    }

    /// 이 날짜부터 `other` 까지 지난 일 수 (kotlinx `daysUntil`). `other` 가 과거면 음수.
    ///
    /// - Parameter other: 비교 날짜.
    /// - Returns: 부호 있는 일 수.
    func days(until other: CalendarDay) -> Int {
        guard let from = utcDate, let to = other.utcDate else { return 0 }
        return Self.utc.dateComponents([.day], from: from, to: to).day ?? 0
    }

    static func < (lhs: CalendarDay, rhs: CalendarDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    // MARK: - 기기 시간대 변환 (화면 · 피커 전용)

    /// 기기 시간대 기준 오늘.
    ///
    /// - Parameters:
    ///   - calendar: 기준 달력. 기본 `Calendar.current`.
    ///   - now: 현재 시각. 테스트에서 교체.
    /// - Returns: 오늘 날짜.
    static func today(in calendar: Calendar = .current, now: Date = Date()) -> CalendarDay {
        CalendarDay(date: now, calendar: calendar)
    }

    /// `Date` 를 주어진 달력 시간대의 날짜로 자른다.
    ///
    /// - Parameters:
    ///   - date: 시각.
    ///   - calendar: 기준 달력. 기본 `Calendar.current`.
    init(date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// 주어진 달력 시간대의 이 날짜 0시. 휠 피커 바인딩용.
    ///
    /// - Parameter calendar: 기준 달력. 기본 `Calendar.current`.
    /// - Returns: 0시 `Date`.
    func startOfDay(in calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
    }

    // MARK: - 내부

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private var utcDate: Date? {
        Self.utc.date(from: DateComponents(year: year, month: month, day: day))
    }

    private init(utcDate: Date) {
        self.init(date: utcDate, calendar: Self.utc)
    }

    private func adding(_ component: Calendar.Component, _ value: Int) -> CalendarDay {
        guard let base = utcDate, let result = Self.utc.date(byAdding: component, value: value, to: base) else { return self }
        return CalendarDay(utcDate: result)
    }
}

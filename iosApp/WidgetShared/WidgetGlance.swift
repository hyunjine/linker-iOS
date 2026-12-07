import Foundation

// 앱 target 과 위젯 extension target 이 같이 컴파일하는 순수 계산 로직 (#519).
// - 앱: 단위 테스트 (`iosAppTests`) · `WidgetPayloadBuilder` 의 다음 기념일 계산.
// - 위젯: 「오늘의 우리」 · 「함께한 날」 위젯이 App Group 스냅샷 + 현재 시각으로 화면 값을 만든다.
// SwiftUI · Supabase 등 어느 쪽 target 에만 있는 의존성을 쓰지 않는다 (Foundation 만).

/// 위젯 화면 값 계산. 날짜는 `yyyy-MM-dd` 문자열, 시각은 `HH:mm` 문자열로 주고받는다.
/// 날짜 연산은 UTC 그레고리력 자정 기준이라 DST · 기기 시간대 영향이 없다.
enum WidgetGlance {

    // MARK: - 날짜 기본 연산

    /// UTC 그레고리력. `yyyy-MM-dd` 를 자정 값으로 바꿔 일수를 셀 때만 쓴다.
    static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// `yyyy-MM-dd` → UTC 자정.
    ///
    /// - Parameter iso: 날짜 문자열.
    /// - Returns: UTC 자정. 형식이 틀리거나 없는 날짜면 nil.
    static func date(_ iso: String) -> Date? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard components.isValidDate(in: utcCalendar) else { return nil }
        return utcCalendar.date(from: components)
    }

    /// UTC 자정 → `yyyy-MM-dd`.
    ///
    /// - Parameter date: UTC 자정.
    /// - Returns: 날짜 문자열.
    static func iso(_ date: Date) -> String {
        let c = utcCalendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 시각 → 주어진 달력 (기본: 기기 달력) 기준 오늘 `yyyy-MM-dd`.
    ///
    /// - Parameters:
    ///   - now: 시각.
    ///   - calendar: 날짜를 자를 달력.
    /// - Returns: 날짜 문자열.
    static func todayISO(now: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 두 날짜 사이 일수 (`to - from`).
    ///
    /// - Parameters:
    ///   - from: 시작 UTC 자정.
    ///   - to: 끝 UTC 자정.
    /// - Returns: 일수.
    static func days(from: Date, to: Date) -> Int {
        utcCalendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    // MARK: - 함께한 날 · 기념일

    /// 기념일 하나.
    struct Milestone: Equatable, Sendable {
        /// "100일" · "1주년".
        let label: String
        /// 도래일 UTC 자정.
        let date: Date
    }

    /// 「함께한 날」 위젯 한 장에 필요한 값.
    struct Together: Equatable, Sendable {
        /// 함께한 일수 (시작일 = 1일째).
        let days: Int
        /// 다음 기념일 (오늘 포함). 30주년 이후면 nil.
        let next: Milestone?
        /// 다음 기념일까지 남은 일수 (오늘 = 0).
        let daysUntilNext: Int?
        /// 직전 기념일 (없으면 시작일) → 다음 기념일 진행률 0...1.
        let progress: Double
    }

    /// 앱 디데이 화면과 같은 기념일 목록. N일 = 시작일 + (N-1) 일, N주년 = 시작일 + N 년. 날짜 오름차순.
    ///
    /// - Parameter anchor: 디데이 시작 날짜 (UTC 자정).
    /// - Returns: 기념일 목록.
    static func milestones(anchor: Date) -> [Milestone] {
        let dayMarks = [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 2000, 3000, 5000, 10000]
        var all = dayMarks.map { Milestone(label: "\($0)일", date: utcCalendar.date(byAdding: .day, value: $0 - 1, to: anchor)!) }
        all += (1...30).map { Milestone(label: "\($0)주년", date: utcCalendar.date(byAdding: .year, value: $0, to: anchor)!) }
        return all.sorted { $0.date < $1.date }
    }

    /// 오늘 이후 (오늘 포함) 가장 가까운 기념일.
    ///
    /// - Parameters:
    ///   - anchor: 디데이 시작 날짜 (UTC 자정).
    ///   - today: 오늘 (UTC 자정).
    /// - Returns: 기념일. 없으면 nil.
    static func nextMilestone(anchor: Date, today: Date) -> Milestone? {
        milestones(anchor: anchor).first { $0.date >= today }
    }

    /// 「함께한 날」 값 계산. 앱이 쓴 다음 기념일 필드가 아니라 시작일만 믿고 매번 다시 계산한다 —
    /// 앱을 열지 않아도 자정마다 일수 · D-N 이 넘어가게.
    ///
    /// - Parameters:
    ///   - anchorISO: 디데이 시작 날짜 `yyyy-MM-dd`.
    ///   - todayISO: 오늘 `yyyy-MM-dd`.
    /// - Returns: 계산 결과. 날짜가 잘못됐거나 시작일이 미래면 nil.
    static func together(anchorISO: String, todayISO: String) -> Together? {
        guard let anchor = date(anchorISO), let today = date(todayISO), anchor <= today else { return nil }
        let all = milestones(anchor: anchor)
        let next = all.first { $0.date >= today }
        let previous = all.last { $0.date < (next?.date ?? today) }?.date ?? anchor
        let progress: Double
        if let next {
            let span = days(from: previous, to: next.date)
            progress = span <= 0 ? 1 : min(1, max(0, Double(days(from: previous, to: today)) / Double(span)))
        } else {
            progress = 1
        }
        return Together(
            days: days(from: anchor, to: today) + 1,
            next: next,
            daysUntilNext: next.map { days(from: today, to: $0.date) },
            progress: progress
        )
    }

    /// D-N 배지. 0 이면 "D-DAY", 지난 날은 "D+N".
    ///
    /// - Parameter delta: 남은 일수.
    /// - Returns: 배지 문자열.
    static func dBadge(_ delta: Int) -> String {
        switch delta {
        case 0: "D-DAY"
        case ..<0: "D+\(-delta)"
        default: "D-\(delta)"
        }
    }

    /// 세 자리마다 쉼표 (`1024` → `"1,024"`). 기기 로캘과 무관하게 고정.
    ///
    /// - Parameter value: 정수.
    /// - Returns: 포맷한 문자열.
    static func grouped(_ value: Int) -> String {
        let digits = String(abs(value))
        var out = ""
        for (index, char) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(char)
        }
        return value < 0 ? "-" + out : out
    }

    // MARK: - 오늘의 우리 · 다음 일정

    /// 「다음 일정」 후보 한 줄. 위젯 · 테스트가 각자 모델에서 이 값만 뽑아 넘긴다.
    struct TimedItem: Equatable, Sendable {
        /// 시작 `HH:mm`. 종일 · 할 일은 nil (다음 일정 후보가 아니다).
        let startTime: String?
        /// 끝 `HH:mm`. 없으면 시작 시각에 끝나는 것으로 본다.
        let endTime: String?
    }

    /// 다음 일정의 상태.
    enum NextState: Equatable, Sendable {
        /// 아직 시작 전 — 시작까지 남은 분.
        case upcoming(minutes: Int)
        /// 진행 중 (시작 ≤ 지금 < 끝).
        case ongoing
    }

    /// `HH:mm` (또는 `HH:mm:ss`) → 자정부터 분.
    ///
    /// - Parameter time: 시각 문자열.
    /// - Returns: 분. 형식 오류면 nil.
    static func minutes(_ time: String?) -> Int? {
        guard let time, time.count >= 5 else { return nil }
        let parts = time.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]), (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }

    /// 지금 기준 다음 일정. 진행 중인 일정이 있으면 그걸, 없으면 가장 먼저 시작할 일정을 고른다.
    ///
    /// - Parameters:
    ///   - items: 오늘 항목 (순서 무관).
    ///   - nowMinutes: 지금 (자정부터 분).
    /// - Returns: 고른 항목의 인덱스와 상태. 남은 일정이 없으면 nil.
    static func nextItem(_ items: [TimedItem], nowMinutes: Int) -> (index: Int, state: NextState)? {
        var best: (index: Int, start: Int, state: NextState)?
        for (index, item) in items.enumerated() {
            guard let start = minutes(item.startTime) else { continue }
            let end = max(start, minutes(item.endTime) ?? start)
            let state: NextState
            if start > nowMinutes {
                state = .upcoming(minutes: start - nowMinutes)
            } else if nowMinutes < end {
                state = .ongoing
            } else {
                continue
            }
            if best == nil || start < best!.start { best = (index, start, state) }
        }
        return best.map { ($0.index, $0.state) }
    }

    /// 다음 일정 상태 라벨. "곧 시작" · "20분 후" · "1시간 후" · "1시간 20분 후" · "진행 중".
    ///
    /// - Parameter state: 다음 일정 상태.
    /// - Returns: 라벨.
    static func remainingLabel(_ state: NextState) -> String {
        switch state {
        case .ongoing:
            return "진행 중"
        case .upcoming(let minutes) where minutes < 1:
            return "곧 시작"
        case .upcoming(let minutes):
            let h = minutes / 60, m = minutes % 60
            switch (h, m) {
            case (0, _): return "\(m)분 후"
            case (_, 0): return "\(h)시간 후"
            default: return "\(h)시간 \(m)분 후"
            }
        }
    }

    /// `HH:mm` → "오전 9:00" · "오후 2:00" (시 앞 0 없음).
    ///
    /// - Parameter time: 시각 문자열.
    /// - Returns: 한국어 시각. 형식 오류면 nil.
    static func clock(_ time: String?) -> String? {
        guard let total = minutes(time) else { return nil }
        let h = total / 60, m = total % 60
        let period = h < 12 ? "오전" : "오후"
        let h12 = h % 12 == 0 ? 12 : h % 12
        return String(format: "%@ %d:%02d", period, h12, m)
    }

    /// 날짜 헤더 "12월 3일 목요일".
    ///
    /// - Parameter iso: `yyyy-MM-dd`.
    /// - Returns: 헤더 문자열. 형식 오류면 nil.
    static func dateHeader(_ iso: String) -> String? {
        guard let date = date(iso) else { return nil }
        let c = utcCalendar.dateComponents([.month, .day, .weekday], from: date)
        let weekdays = ["일", "월", "화", "수", "목", "금", "토"]
        guard let month = c.month, let day = c.day, let weekday = c.weekday else { return nil }
        return "\(month)월 \(day)일 \(weekdays[weekday - 1])요일"
    }
}

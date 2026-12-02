import Foundation

/// 디데이 milestone 한 건 (Kotlin `DdayMilestone`, #329). 리스트 row 에 그대로 매핑된다.
struct DdayMilestone: Hashable, Sendable {
    /// "100일" · "1주년" 등 사용자에게 보여줄 이름.
    let label: String
    /// 실제 도래 날짜.
    let date: CalendarDate
    /// `date - today` 부호 있는 차이. 미래는 양수 (D-N), 과거는 음수 (D+N 로 표기).
    let deltaDays: Int

    /// D-badge 라벨. 오늘이면 "D-DAY", 미래면 "D-N", 과거면 "D+N".
    var badgeLabel: String {
        if deltaDays == 0 { return "D-DAY" }
        return deltaDays > 0 ? "D-\(deltaDays)" : "D+\(-deltaDays)"
    }

    /// 이미 지난 milestone 인지.
    var isPast: Bool { deltaDays < 0 }
    /// 아직 오지 않은 milestone 인지 (오늘 제외).
    var isFuture: Bool { deltaDays > 0 }
}

/// 디데이 날짜 계산 (Kotlin `DdayMilestones.kt` 이식). 모두 순수 함수라 "오늘" 을 인자로 받는다.
///
/// 규칙 (당일 = 1일째 카운팅, 사용자 스펙):
/// - N일 milestone → anchor 로부터 (N - 1) 일 뒤. 예) anchor 2025.03.22 의 100일 = 2025.06.29.
/// - 주년 → anchor 로부터 N 년 뒤 (달력 기반, 2월 29일 → 평년 2월 28일).
enum DdayMilestones {

    /// 기본 일수 milestone 프리셋. 50일 · 100단위 · 500/1000/2000 ...
    static let defaultDayMilestones: [Int] =
        [50, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000, 2000, 3000, 5000, 10000]

    /// 기본 주년 상한.
    static let defaultMaxYears = 30

    /// anchor 를 시작점으로 milestone (라벨, 날짜) 목록을 만든다. 날짜 오름차순 (같은 날이면 입력 순서 유지).
    ///
    /// - Parameters:
    ///   - anchor: 디데이 시작 날짜 (1일째).
    ///   - dayMilestones: 일수 milestone 목록.
    ///   - maxYears: 주년 상한 (1...maxYears).
    /// - Returns: (라벨, 도래 날짜) 목록.
    static func build(
        anchor: CalendarDate,
        dayMilestones: [Int] = defaultDayMilestones,
        maxYears: Int = defaultMaxYears
    ) -> [(label: String, date: CalendarDate)] {
        var out: [(label: String, date: CalendarDate)] = dayMilestones.map { ("\($0)일", anchor.adding(days: $0 - 1)) }
        if maxYears >= 1 {
            out += (1...maxYears).map { ("\($0)주년", anchor.adding(years: $0)) }
        }
        // Kotlin sortedBy 는 안정 정렬 — 같은 날짜면 원래 순서를 유지한다.
        return out.enumerated()
            .sorted { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }
            .map(\.element)
    }

    /// ``build(anchor:dayMilestones:maxYears:)`` 결과에 today 기준 차이를 붙인다.
    ///
    /// - Parameters:
    ///   - anchor: 디데이 시작 날짜.
    ///   - today: 오늘.
    /// - Returns: 날짜 오름차순 milestone 목록.
    static func compute(anchor: CalendarDate, today: CalendarDate) -> [DdayMilestone] {
        build(anchor: anchor).map { DdayMilestone(label: $0.label, date: $0.date, deltaDays: today.days(until: $0.date)) }
    }

    /// 앞으로 도래할 milestone (deltaDays ≥ 0) 만 · 가까운 순.
    ///
    /// - Parameter all: 전체 milestone.
    /// - Returns: 다가오는 milestone.
    static func upcoming(_ all: [DdayMilestone]) -> [DdayMilestone] {
        all.filter { $0.deltaDays >= 0 }.sorted { $0.deltaDays < $1.deltaDays }
    }

    /// 이미 지난 milestone (deltaDays < 0) 만 · 최근 순.
    ///
    /// - Parameter all: 전체 milestone.
    /// - Returns: 지나온 milestone.
    static func past(_ all: [DdayMilestone]) -> [DdayMilestone] {
        all.filter { $0.deltaDays < 0 }.sorted { $0.deltaDays > $1.deltaDays }
    }

    /// anchor 부터 today 까지 며칠째인지 (당일 = 1일째). D+N 카운터에 그대로 노출.
    /// anchor 가 미래인 경우는 피커 최대값 (= 오늘) 으로 막혀 고려하지 않는다.
    ///
    /// - Parameters:
    ///   - anchor: 디데이 시작 날짜.
    ///   - today: 오늘.
    /// - Returns: 며칠째.
    static func daysSinceAnchor(anchor: CalendarDate, today: CalendarDate) -> Int {
        anchor.days(until: today) + 1
    }
}

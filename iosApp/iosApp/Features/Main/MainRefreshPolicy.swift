import Foundation

/// 메인 캘린더 재조회 규칙 (#422). Kotlin `MainRefreshPolicy.kt` 이식 — 상태가 없어 단위 테스트 대상이다.
enum MainRefreshPolicy {

    /// 월 일정 조회 재시도 사이 대기. 1 → 2 → 4 → 8초 지수 backoff (첫 시도 포함 최대 5회).
    static let monthFetchRetryDelays: [Duration] = [.seconds(1), .seconds(2), .seconds(4), .seconds(8)]

    /// 재진입 시 캐시된 달 재조회 · 프로필 갱신의 최소 간격. 캐시에 없는 달은 throttle 없이 받는다.
    static let resumeRefreshInterval: Duration = .seconds(30)

    /// 이 시간 (초) 안에 만료될 토큰은 조회 전에 갱신한다.
    static let sessionExpiryMargin: TimeInterval = 30

    /// 재진입 · 세션 복구 시 다시 받을 달.
    /// 캐시에 없는 달 (조회 실패로 비어 있는 달 포함) 은 **항상**, 캐시된 달은 `includeCached` 일 때만.
    ///
    /// - Parameters:
    ///   - requested: 화면에 한 번이라도 요청된 달.
    ///   - cached: 지금 캐시에 있는 달.
    ///   - includeCached: 캐시된 달까지 받을지 (throttle 통과 여부).
    /// - Returns: 다시 받을 달.
    static func monthsToRefetch(requested: Set<YearMonth>, cached: Set<YearMonth>, includeCached: Bool) -> Set<YearMonth> {
        includeCached ? requested.union(cached) : requested.subtracting(cached)
    }

    /// 한 달 조회 범위 — 그리드 앞뒤 주까지 덮도록 1일 - 7일 ... 다음 달 1일 + 7일.
    ///
    /// - Parameter month: 대상 달.
    /// - Returns: (시작, 끝) 포함 범위.
    static func fetchRange(for month: YearMonth) -> (from: CalendarDate, to: CalendarDate) {
        let first = month.firstDay
        return (first.adding(days: -7), first.adding(months: 1).adding(days: 7))
    }
}

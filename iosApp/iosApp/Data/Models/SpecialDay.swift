import Foundation

/// 하루짜리 특일 응답 항목. Kotlin `SpecialDayDto` 이식.
struct SpecialDay: Hashable, Sendable {
    /// `yyyyMMdd` 정수.
    let locdate: Int
    /// 이름 (예: "광복절", "대체공휴일(추석)").
    let dateName: String
    /// 공휴일 (쉬는 날) 여부 — 응답 `isHoliday == "Y"`.
    let isHoliday: Bool

    /// `locdate` → 날짜. 0 이하 · 존재하지 않는 날짜면 nil.
    var date: CalendarDate? {
        guard locdate > 0 else { return nil }
        return CalendarDate(validYear: locdate / 10000, month: (locdate / 100) % 100, day: locdate % 100)
    }
}

/// data.go.kr `SpcdeInfoService` 엔드포인트 카테고리. 응답 스키마는 같고 캘린더 chip 으로 그리는 방식만 다르다.
enum SpecialDayKind: CaseIterable, Hashable, Sendable {
    /// 국경일 · 공휴일. 대체공휴일 여부가 중요해 `isHoliday == Y` 만 쓴다.
    case holiday
    /// 24절기. 정의상 `isHoliday == N` 이라 전부 쓴다.
    case solarTerm

    /// API path 마지막 조각.
    var endpoint: String {
        switch self {
        case .holiday: "getRestDeInfo"
        case .solarTerm: "get24DivisionsInfo"
        }
    }

    /// `true` 면 응답 항목 전부, `false` 면 `isHoliday` 만.
    var includeAll: Bool {
        switch self {
        case .holiday: false
        case .solarTerm: true
        }
    }
}

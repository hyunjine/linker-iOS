import Foundation

/// 날짜 상세 시트 보기 (#547). 헤더 줄 오른쪽 「목록 | 타임라인」 토글로 바꾼다.
enum DayDetailViewMode: String, CaseIterable, Hashable, Sendable {
    /// 할 일 · 하루 일정 · 종일 일정 섹션 목록.
    case list
    /// 시간 축 위 블록 (``DayTimelineView``).
    case timeline

    /// 토글 라벨.
    var label: String {
        switch self {
        case .list: "목록"
        case .timeline: "타임라인"
        }
    }
}

/// 마지막으로 고른 날짜 상세 보기를 기기에 기억한다 (UserDefaults, #547). 앱을 다시 켜도 유지된다.
///
/// 시트는 같은 ``key`` 로 `@AppStorage` 를 쓰고 (rawValue 저장 · 알 수 없는 값은 기본값), 이 타입은 그 규칙을 테스트 · 코드에서 읽고 쓴다.
enum DayDetailViewModeLocal {
    /// UserDefaults 키.
    static let key = "dayDetail.viewMode"

    /// 저장된 보기. 저장 전이거나 알 수 없는 값이면 ``DayDetailViewMode/list``.
    ///
    /// - Parameter defaults: 저장소.
    /// - Returns: 보기.
    static func load(_ defaults: UserDefaults = .standard) -> DayDetailViewMode {
        defaults.string(forKey: key).flatMap(DayDetailViewMode.init(rawValue:)) ?? .list
    }

    /// 보기 저장.
    ///
    /// - Parameters:
    ///   - mode: 저장할 보기.
    ///   - defaults: 저장소.
    static func save(_ mode: DayDetailViewMode, _ defaults: UserDefaults = .standard) {
        defaults.set(mode.rawValue, forKey: key)
    }
}

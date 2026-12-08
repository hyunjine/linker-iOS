import Foundation

/// 날짜 상세 시트 상단 추가 chip 종류 (#518). 표시 순서는 case 순서 — 할 일 · 일정.
///
/// 사진은 사진첩에서만 올린다 — 날짜 상세에는 사진 chip · 섹션을 두지 않는다.
enum DayAddAction: CaseIterable, Hashable, Sendable {
    /// 할 일 추가 → 일정 추가 화면 (할 일 탭).
    case task
    /// 일정 추가 → 일정 추가 화면 (일정 탭).
    case schedule

    /// chip 라벨.
    var label: String {
        switch self {
        case .task: "할 일"
        case .schedule: "일정"
        }
    }

    /// chip 아이콘 (SF Symbol).
    var systemImage: String {
        switch self {
        case .task: "checklist"
        case .schedule: "calendar"
        }
    }

    /// 일정 추가 화면에서 처음 선택할 탭.
    var entryType: ScheduleEntryType {
        switch self {
        case .task: .task
        case .schedule: .schedule
        }
    }
}

import SwiftUI

/// 일정 등록 · 수정 화면. #450 에서 구현한다.
struct CreateScheduleView: View {
    /// 수정할 일정 id. nil 이면 신규.
    var scheduleID: UUID? = nil
    /// 신규 일정에 seed 할 날짜. nil 이면 오늘.
    var initialDate: Date? = nil
    /// 신규 진입 시 기본 종류. nil 이면 일정.
    var initialType: ScheduleEntryType? = nil

    var body: some View {
        PlaceholderScreen(title: "일정", issue: 450, detail: "id=\(scheduleID?.uuidString ?? "new") type=\(initialType?.rawValue ?? "-")")
    }
}

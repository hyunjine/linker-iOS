import SwiftUI

/// 디데이 미설정 상태 (Figma 434:2281, ``LinkerEmptyState``). "디데이 설정하기" CTA → 달력 시트 (iOS 기본 `.graphical`, #472).
struct DdayEmptyContent: View {
    /// 피커에서 날짜를 확정했을 때. 저장은 상위 (화면 모델) 몫.
    let onConfirmDate: (CalendarDate) -> Void

    @State private var pickerShown = false
    /// 시트 기본값 — 화면 진입 시점의 오늘.
    @State private var today = CalendarDate.today

    var body: some View {
        LinkerEmptyState(
            "아직 디데이가 없어요",
            systemImage: "calendar",
            description: "특별한 날을 설정하고\n함께한 시간을 확인해보세요",
            actionLabel: "디데이 설정하기"
        ) {
            pickerShown = true
        }
        .calendarPickerSheet(
            isPresented: $pickerShown,
            date: today.date,
            in: ddayPickerRange(today: today),
            onConfirm: { onConfirmDate(CalendarDate($0)) }
        )
    }
}

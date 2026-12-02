import SwiftUI

/// 캘린더 날짜 상세 시트 (그날 일정 · 할 일 목록). #450 에서 구현한다.
struct DayDetailSheet: View {
    /// 상세를 볼 날짜.
    var date: Date

    var body: some View {
        PlaceholderScreen(title: "날짜 상세", issue: 450, detail: date.formatted(date: .long, time: .omitted))
    }
}

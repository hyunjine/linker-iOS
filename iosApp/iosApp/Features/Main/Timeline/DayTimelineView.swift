import SwiftUI

// 날짜 상세 타임라인 화면 (#544).
// 아래는 병렬 작업용 스텁이다. 타임라인 UI 이슈에서만 본문을 구현하고, 다른 브랜치는 이 파일을 그대로 둔다.
struct DayTimelineView: View {
    let date: Date
    let items: [TimelineItem]
    /// 지금 시각 (오늘이면 현재 시각 선을 그린다). 테스트 · 프리뷰에서 고정할 수 있게 주입.
    let now: Date
    var onSelect: (TimelineItem) -> Void = { _ in }

    var body: some View {
        Color.clear
    }
}

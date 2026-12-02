import SwiftUI

/// 아직 구현 전인 화면 자리표시. 기능 이슈가 실제 화면으로 바꾸면서 지운다 — 디자인 시스템 컴포넌트가 아니다.
struct PlaceholderScreen: View {
    /// 화면 제목.
    let title: String
    /// 이 화면을 구현할 이슈 번호.
    let issue: Int
    /// 부가 설명 (route 연관값 등).
    var detail: String?

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: "hammer")
        } description: {
            Text("#\(issue) 에서 구현 예정" + (detail.map { "\n\($0)" } ?? ""))
        }
        .navigationTitle(title)
    }
}

#Preview {
    NavigationStack { PlaceholderScreen(title: "검색", issue: 450) }
}

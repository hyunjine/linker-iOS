import SwiftUI

/// 로그인 화면 본문 (카카오 · Apple · Google 로그인 버튼, Debug 이메일 로그인). #449 에서 구현.
/// 로그인에 성공하면 세션 상태가 `.authenticated` 로 바뀌고 `RootView` 부트스트랩이 다음 단계로 보낸다 — 이 화면이 직접 이동하지 않는다.
struct LoginView: View {
    var body: some View {
        VStack(spacing: 8) {
            Text("로그인")
                .font(.headline)
            Text("#449 에서 구현 예정")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

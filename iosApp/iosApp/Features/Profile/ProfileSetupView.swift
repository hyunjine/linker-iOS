import SwiftUI

/// 온보딩 프로필 설정 화면 (프로필 설정 단계의 루트). #449 에서 구현한다.
/// 저장에 성공하면 `router.goHome()` 으로 메인 단계로 간다. 온보딩 중 뒤로가기 = 로그아웃 (갈 곳이 없으므로).
struct ProfileSetupView: View {
    @Environment(AppRouter.self) private var router
    @Environment(SessionManager.self) private var session

    var body: some View {
        PlaceholderScreen(title: "프로필 설정", issue: 449)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("로그아웃") { Task { await session.signOut() } }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("메인으로") { router.goHome() }
                }
            }
    }
}

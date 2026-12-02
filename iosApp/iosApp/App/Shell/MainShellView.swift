import SwiftUI

/// 메인 단계 셸. 메인 화면 (`MainView`) 을 루트로 하는 NavigationStack + 좌측 드로어 + 공용 시트를 묶는다.
/// Kotlin `MainScreen` 의 `AppDrawer` · 시트 배치 대응. 모양은 #448 디자인 시스템이 입힌다.
struct MainShellView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        ZStack(alignment: .leading) {
            NavigationStack(path: $router.path) {
                MainView()
                    .navigationDestination(for: AppRoute.self) { $0.destination }
            }

            if router.isDrawerOpen {
                Color.black.opacity(0.3)
                    .ignoresSafeArea()
                    .onTapGesture { router.closeDrawer() }
                    .transition(.opacity)
                MainDrawerView()
                    .frame(maxWidth: 300, maxHeight: .infinity)
                    .background(.background)
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.snappy, value: router.isDrawerOpen)
        .sheet(item: $router.sheet) { $0.content }
    }
}

/// 프로필 설정 단계 셸. 프로필 설정 화면을 루트로 하는 NavigationStack (커플 연결 등 이어지는 화면을 push).
struct OnboardingShellView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        NavigationStack(path: $router.path) {
            ProfileSetupView()
                .navigationDestination(for: AppRoute.self) { $0.destination }
        }
    }
}

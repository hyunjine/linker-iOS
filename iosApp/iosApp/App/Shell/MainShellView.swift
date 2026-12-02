import SwiftUI

/// 메인 단계 셸. 메인 화면 (`MainView`) 을 루트로 하는 NavigationStack + 좌측 드로어 + 공용 시트를 묶는다.
/// Kotlin `MainScreen` 의 `AppDrawer` · 시트 배치 대응.
///
/// 캘린더 상태 (`MainModel`) 를 여기서 소유해 environment 로 내려준다 — 메인 · 드로어 · 날짜 상세 시트 ·
/// push 된 화면 (일정 편집 등) 이 같은 인스턴스를 본다 (#450).
struct MainShellView: View {
    @Environment(AppRouter.self) private var router
    @Environment(OutlookLinkModel.self) private var outlook
    @State private var mainModel = MainModel()

    var body: some View {
        @Bindable var router = router
        AppDrawer(isOpen: $router.isDrawerOpen) {
            MainDrawerView()
        } content: {
            NavigationStack(path: $router.path) {
                MainView()
                    .navigationDestination(for: AppRoute.self) { $0.destination }
            }
        }
        .sheet(item: $router.sheet) { $0.content }
        .environment(mainModel)
        // 다른 화면에서 바꾼 프로필 · 커플 (#449) → 메인 · 드로어 재조회 (Kotlin refresh tick 대응).
        .onReceive(NotificationCenter.default.publisher(for: .linkerProfileDidChange)) { _ in
            Task { await mainModel.refreshProfile() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .linkerCoupleDidChange)) { _ in
            mainModel.coupleDidChange()
        }
        // Outlook 재택 미러 동기화 · 해제 (#455) → 달력 재조회.
        .onChange(of: outlook.mirrorRevision) {
            mainModel.refreshSchedules()
            WidgetSync.requestRefresh()
        }
        .onDisappear { mainModel.stop() }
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

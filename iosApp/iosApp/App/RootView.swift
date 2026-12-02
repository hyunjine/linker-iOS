import SwiftUI

/// 앱 루트. 세션 상태에 따라 단계 (로그인 게이트 · 프로필 설정 · 메인) 를 고르고, 포그라운드 복귀 시 세션을 검사한다.
/// Kotlin `App.kt` 의 부트스트랩 `LaunchedEffect(status::class)` · `LifecycleResumeEffect` 대응.
struct RootView: View {
    @Environment(SessionManager.self) private var session
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    private let bootstrapper = AppBootstrapper()

    var body: some View {
        Group {
            switch router.phase {
            case .authGate:
                AuthGateView()
            case .profileSetup:
                OnboardingShellView()
            case .main:
                MainShellView()
            }
        }
        .animation(.default, value: router.phase)
        // 푸시 · 위젯 탭 딥링크 (#456) — 메인 단계 준비 후 적용.
        .handlesDeepLinks()
        // 종류가 바뀔 때만 재시작 — 부트스트랩 중 토큰 갱신 (authenticated 재방출) 으로 취소되지 않도록.
        .task(id: session.status.kind) {
            await route(for: session.status.kind)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                session.handleBecameActive(bootstrapped: router.bootstrapped)
            }
        }
    }

    /// 세션 상태 종류에 맞춰 단계를 정한다.
    ///
    /// - Parameter kind: 현재 세션 상태 종류.
    private func route(for kind: SessionStatus.Kind) async {
        switch kind {
        case .initializing:
            break  // 게이트 (스플래시) 유지
        case .notAuthenticated:
            router.resetToAuthGate()
            WidgetSync.requestRefresh()  // 이전 계정 데이터가 위젯에 남지 않게 비운다 (#456)
        case .authenticated:
            guard !router.bootstrapped else {
                print("[Auth] authenticated — 부트스트랩 완료 상태라 라우팅 생략")
                return
            }
            // 로그인 (세션 복원 포함) 시 기기 등록 · 위젯 갱신 (#456) — 한 세션 안 계정 교체도 덮는다 (#317). 라우팅은 기다리지 않는다.
            Task { await PushService.shared.registerCurrentDevice() }
            WidgetSync.requestRefresh()
            guard let target = await bootstrapper.decideTarget(session: session), !Task.isCancelled else { return }
            print("[Auth] authenticated → \(target)")
            if router.phase != target { router.enter(target) }
            router.bootstrapped = true
        }
    }
}

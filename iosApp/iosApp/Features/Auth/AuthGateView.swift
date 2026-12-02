import SwiftUI

/// 스플래시 ↔ 로그인 표시 단계. Kotlin `AuthGateMode` 대응.
enum AuthGateMode: Sendable {
    case splash
    case login
}

/// 로그인 게이트 (스플래시 + 로그인). 세션 상태로 [AuthGateMode] 를 고른다 — Kotlin `App.kt` `entry<AuthRoute>` 이식.
///
/// - 최소 1.5초는 스플래시를 보여준다.
/// - 로그아웃이 확정 (`.notAuthenticated`) 돼야 로그인으로 넘어간다. 복원 중 · 부트스트랩 (프로필 확인) 중에는 스플래시 유지 (#424).
/// - 한 번 로그인을 보여준 뒤 (소셜 로그인 성공 → 부트스트랩) 에는 스플래시로 되돌리지 않는다.
/// - 스플래시가 5초 넘게 이어지면 네트워크 확인 안내를 띄운다 (#424).
///
/// 판정 로직은 이 파일, 실제 로그인 UI 는 `LoginView` (#449), 모양은 #448 디자인 시스템 몫.
struct AuthGateView: View {
    @Environment(SessionManager.self) private var session

    @State private var minSplashElapsed = false
    @State private var loginShown = false
    @State private var splashStalled = false

    /// 스플래시 최소 노출 시간.
    private static let minSplash: Duration = .milliseconds(1_500)
    /// 스플래시가 이 시간 넘게 이어지면 네트워크 안내.
    private static let networkHintDelay: Duration = .seconds(5)

    private var signedOut: Bool { session.status == .notAuthenticated }

    private var mode: AuthGateMode {
        minSplashElapsed && (signedOut || loginShown) ? .login : .splash
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Text("Linker")
                .font(.largeTitle.bold())
            switch mode {
            case .splash:
                ProgressView()
                if splashStalled && !signedOut {
                    Text("네트워크 연결을 확인해 주세요")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            case .login:
                LoginView()
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Spacer()
        }
        .padding()
        .animation(.easeInOut, value: mode)
        .task {
            try? await Task.sleep(for: Self.minSplash)
            minSplashElapsed = true
        }
        .task(id: mode) {
            splashStalled = false
            if mode == .login {
                loginShown = true
                return
            }
            try? await Task.sleep(for: Self.networkHintDelay)
            if !Task.isCancelled { splashStalled = true }
        }
    }
}

import SwiftUI

/// 스플래시 ↔ 로그인 표시 단계. Kotlin `AuthGateMode` 대응.
enum AuthGateMode: Sendable {
    case splash
    case login
}

/// 로그인 게이트 (스플래시 + 로그인). 세션 상태로 [AuthGateMode] 를 고른다 — Kotlin `App.kt` `entry<AuthRoute>` · `AuthGateScreen` 이식.
///
/// - 최소 1.5초는 스플래시를 보여준다.
/// - 로그아웃이 확정 (`.notAuthenticated`) 돼야 로그인으로 넘어간다. 복원 중 · 부트스트랩 (프로필 확인) 중에는 스플래시 유지 (#424).
/// - 한 번 로그인을 보여준 뒤 (소셜 로그인 성공 → 부트스트랩) 에는 스플래시로 되돌리지 않는다.
/// - 스플래시가 5초 넘게 이어지면 네트워크 확인 안내를 띄운다 (#424).
///
/// 스플래시와 로그인을 한 화면에 두어 로고 · 타이틀이 위로 미끄러지며 로그인 버튼이 나타난다.
/// 세로 위치는 Figma 캔버스 (높이 852) 비율을 safe area 높이에 매핑한다.
struct AuthGateView: View {
    @Environment(SessionManager.self) private var session

    @State private var minSplashElapsed = false
    @State private var loginShown = false
    @State private var splashStalled = false
    @State private var loginModel = LoginModel()
    @State private var debugSheetShown = false

    /// 스플래시 최소 노출 시간.
    private static let minSplash: Duration = .milliseconds(1_500)
    /// 스플래시가 이 시간 넘게 이어지면 네트워크 안내.
    private static let networkHintDelay: Duration = .seconds(5)
    /// Figma 캔버스 높이.
    private static let designHeight: CGFloat = 852
    /// 로고 지름.
    private static let logoSize: CGFloat = 112

    private var signedOut: Bool { session.status == .notAuthenticated }

    private var mode: AuthGateMode {
        minSplashElapsed && (signedOut || loginShown) ? .login : .splash
    }

    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            let y = { (figma: CGFloat) in h * figma / Self.designHeight }
            let isLogin = mode == .login

            ZStack(alignment: .top) {
                // AppLogo 는 빌드 시 AppIcon 원본 (라이트 · 다크) 에서 복사된다 — scripts/sync_app_logo.sh (#535).
                Image("AppLogo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: Self.logoSize, height: Self.logoSize)
                    .clipShape(.circle)
                    .padding(.top, isLogin ? y(167) : y(320))

                Text("현진이랑민교")
                    .font(.linker(32, weight: .bold))
                    .tracking(-0.64)
                    .foregroundStyle(LinkerColor.textPrimary)
                    .padding(.top, isLogin ? y(307) : y(460))

                if !isLogin {
                    Text("커플 캘린더")
                        .font(.linker(15))
                        .foregroundStyle(LinkerColor.textSecondary)
                        .padding(.top, y(508))
                        .transition(.opacity.animation(.easeOut(duration: 0.25)))
                }

                if isLogin {
                    LoginView(model: loginModel)
                        .padding(.horizontal, 20)
                        .padding(.top, y(510))
                        .transition(.opacity.animation(.easeIn(duration: 0.4).delay(0.25)))
                }

                bottomContent
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 40)
            }
            .frame(maxWidth: .infinity)
            .animation(.easeInOut(duration: 0.55), value: mode)
        }
        .background(LinkerColor.background)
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
        #if DEBUG
        .appBottomSheet(isPresented: $debugSheetShown, onDismiss: { loginModel.clearDebugError() }) {
            DebugLoginSheet(model: loginModel) { debugSheetShown = false }
        }
        #endif
    }

    /// 하단 영역 — 스플래시가 오래 걸리면 네트워크 안내, 로그인 (Debug 빌드) 이면 테스트 계정 진입.
    @ViewBuilder
    private var bottomContent: some View {
        switch mode {
        case .splash:
            if splashStalled && !signedOut {
                VStack(spacing: 4) {
                    Text("네트워크 연결을 확인해 주세요")
                        .font(.linker(14, weight: .medium))
                        .foregroundStyle(LinkerColor.textTertiary)
                    Text("연결되면 자동으로 이어서 진행돼요")
                        .font(.linker(13))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .transition(.opacity)
            }
        case .login:
            #if DEBUG
            Button {
                debugSheetShown = true
            } label: {
                Text("테스트 계정으로 로그인")
                    .font(.linker(13))
                    .foregroundStyle(LinkerColor.textPrimary.opacity(0.6))
                    .padding(8)
            }
            .buttonStyle(.plain)
            .transition(.opacity.animation(.easeIn(duration: 0.4).delay(0.4)))
            #endif
        }
    }
}

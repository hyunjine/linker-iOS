import SwiftUI

/// 로그인 화면의 소셜 로그인 버튼 묶음 (Apple · Google). Kotlin `AuthGateScreen` 의 로그인 버튼 영역 이식.
///
/// 로그인에 성공하면 세션 상태가 `.authenticated` 로 바뀌고 `RootView` 부트스트랩이 다음 단계로 보낸다 — 이 화면이 직접 이동하지 않는다.
struct LoginView: View {
    /// 로그인 상태 (게이트가 소유).
    let model: LoginModel

    var body: some View {
        VStack(spacing: 12) {
            SocialLoginButton(provider: .apple, loading: model.inFlight == .apple) {
                Task { await model.signInWithApple() }
            }
            SocialLoginButton(provider: .google, loading: model.inFlight == .google) {
                Task { await model.signInWithGoogle() }
            }
        }
        .disabled(model.inFlight != nil)
    }
}

/// 소셜 로그인 provider 별 시각 스펙 (Compose `SocialLoginProvider`).
private enum SocialLoginStyle {
    case apple
    case google

    /// 버튼 라벨.
    var title: String {
        switch self {
        case .apple: "애플로 시작하기"
        case .google: "구글로 시작하기"
        }
    }

    /// 버튼 배경. 각 provider 브랜드 가이드의 검정 · 흰색.
    var background: Color {
        switch self {
        case .apple: .black
        case .google: .white
        }
    }

    /// 라벨 색.
    var foreground: Color {
        switch self {
        case .apple: .white
        case .google: .black
        }
    }

    /// 테두리 색. nil 이면 테두리 없음.
    var stroke: Color? {
        switch self {
        case .apple: nil
        case .google: LinkerColor.separator
        }
    }
}

/// 소셜 로그인 공통 버튼 (Compose `SocialLoginButton`). 높이 54 · 모서리 14 · 아이콘 18 · 17pt SemiBold.
private struct SocialLoginButton: View {
    let provider: SocialLoginStyle
    let loading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon
                    .frame(width: 18, height: 18)
                Text(provider.title)
                    .font(.pretendard(17, weight: .semibold))
            }
            .opacity(loading ? 0 : 1)
            .overlay {
                if loading { ProgressView().tint(provider.foreground) }
            }
            .foregroundStyle(provider.foreground)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(provider.background, in: .rect(cornerRadius: 14))
            .overlay {
                if let stroke = provider.stroke {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(stroke, lineWidth: 1)
                }
            }
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var icon: some View {
        switch provider {
        case .apple:
            Image(systemName: "apple.logo")
                .resizable()
                .scaledToFit()
        case .google:
            Image("GoogleLogo")
                .resizable()
                .scaledToFit()
        }
    }
}

#Preview {
    LoginView(model: LoginModel())
        .padding(20)
}

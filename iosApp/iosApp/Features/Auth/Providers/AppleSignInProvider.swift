import AuthenticationServices
import UIKit

/// Apple 로그인 성공 결과. Kotlin `AppleLoginResult.Success` 이식.
struct AppleSignInCredential: Sendable {
    /// Apple 이 발급한 OIDC id_token (JWT).
    let idToken: String
    /// 요청 때 만든 원본 nonce. Supabase 검증용.
    let rawNonce: String
    /// 성 + 이름 (한국어 관례로 공백 없이). Apple 은 **최초 로그인 때만** 넘겨주고 재로그인 시 nil.
    let fullName: String?
}

/// `ASAuthorizationController` 로 Sign in with Apple 을 실행한다. 1.x `AppleLoginProvider` (Kotlin 브리지) 를 async 로 옮긴 것.
///
/// - 랜덤 nonce 의 SHA256 을 Apple 에 요청하고, raw nonce 는 결과에 담아 Supabase 로 넘긴다.
/// - 동시에 한 요청만 처리한다 (진행 중이면 이전 요청을 실패로 끝낸다).
@MainActor
final class AppleSignInProvider: NSObject {

    /// 앱 공유 인스턴스. `ASAuthorizationController` 는 delegate 를 weak 로 잡아 provider 가 살아 있어야 한다.
    static let shared = AppleSignInProvider()

    private var nonce: SignInNonce?
    private var continuation: CheckedContinuation<SocialSignInResult<AppleSignInCredential>, any Error>?

    /// Apple 로그인 다이얼로그를 띄우고 결과를 기다린다.
    ///
    /// - Returns: 성공 credential, 또는 사용자 취소.
    /// - Throws: ``SocialSignInError`` — Apple 서비스 · 네트워크 오류.
    func signIn() async throws -> SocialSignInResult<AppleSignInCredential> {
        finish(.failure(SocialSignInError(reason: "새 Apple 로그인 요청으로 이전 요청 취소")))

        let nonce = SignInNonce()
        self.nonce = nonce
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        request.nonce = nonce.hashed

        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    /// 진행 중인 요청을 끝낸다. 없으면 아무것도 하지 않는다.
    ///
    /// - Parameter result: 돌려줄 결과.
    private func finish(_ result: Result<SocialSignInResult<AppleSignInCredential>, any Error>) {
        let continuation = self.continuation
        self.continuation = nil
        nonce = nil
        continuation?.resume(with: result)
    }

    /// Apple credential 의 이름 → "성이름" (공백 없이). 둘 다 비면 nil.
    ///
    /// - Parameter components: Apple 이 넘긴 이름 구성요소.
    /// - Returns: 표시 이름.
    private static func fullName(from components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        let joined = [components.familyName, components.givenName]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined()
        return joined.isEmpty ? nil : joined
    }
}

extension AppleSignInProvider: ASAuthorizationControllerDelegate {

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        let credential = authorization.credential as? ASAuthorizationAppleIDCredential
        let idToken = credential?.identityToken.flatMap { String(data: $0, encoding: .utf8) }
        let name = credential?.fullName
        MainActor.assumeIsolated {
            guard credential != nil else {
                finish(.failure(SocialSignInError(reason: "unexpected credential type: \(type(of: authorization.credential))")))
                return
            }
            guard let idToken, !idToken.isEmpty else {
                finish(.failure(SocialSignInError(reason: "identityToken missing/empty")))
                return
            }
            guard let raw = nonce?.raw else {
                finish(.failure(SocialSignInError(reason: "nonce state lost — 중복 요청?")))
                return
            }
            let fullName = Self.fullName(from: name)
            print("[AppleLogin] ok — fullName=\(fullName ?? "nil")")
            finish(.success(.success(AppleSignInCredential(idToken: idToken, rawNonce: raw, fullName: fullName))))
        }
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController,
        didCompleteWithError error: any Error
    ) {
        let nsError = error as NSError
        let cancelled = nsError.domain == ASAuthorizationError.errorDomain
            && nsError.code == ASAuthorizationError.canceled.rawValue
        let reason = "\(error)"
        MainActor.assumeIsolated {
            if cancelled {
                print("[AppleLogin] cancelled")
                finish(.success(.cancelled))
            } else {
                print("[AppleLogin] error: \(reason)")
                finish(.failure(SocialSignInError(reason: reason)))
            }
        }
    }
}

extension AppleSignInProvider: ASAuthorizationControllerPresentationContextProviding {

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            if let window = UIApplication.shared.activeKeyWindow { return window }
            // 로그인 버튼은 화면이 떠 있을 때만 눌리므로 씬은 항상 있다.
            guard let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene else {
                preconditionFailure("[AppleLogin] 표시할 window scene 없음")
            }
            return UIWindow(windowScene: scene)
        }
    }
}

extension UIApplication {
    /// 활성 (foreground) 씬의 key window. 로그인 SDK 의 표시 기준 창으로 쓴다.
    @MainActor
    var activeKeyWindow: UIWindow? {
        connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?
            .windows
            .first { $0.isKeyWindow }
    }
}

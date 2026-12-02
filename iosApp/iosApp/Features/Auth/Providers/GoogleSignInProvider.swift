import GoogleSignIn
import UIKit

/// Google 로그인 성공 결과. Kotlin `GoogleLoginResult.Success` 이식.
struct GoogleSignInCredential: Sendable {
    /// Google 이 발급한 OIDC id_token (JWT).
    let idToken: String
    /// 요청 때 만든 원본 nonce. Supabase 검증용.
    let rawNonce: String
}

/// GoogleSignIn SDK (`GIDSignIn`) 로 로그인한다. 1.x `GoogleLoginProvider` (Kotlin 브리지) 를 async 로 옮긴 것.
///
/// - 클라이언트 id 는 ``configure()`` 가 `GoogleService-Info.plist` 의 `CLIENT_ID` 에서 읽는다.
/// - URL 콜백 (`REVERSED_CLIENT_ID` 스킴) 은 앱 `.onOpenURL` 에서 `GIDSignIn.sharedInstance.handle(_:)` 로 넘긴다.
/// - 이름 · 이메일 · 사진은 id_token 에 담겨 Supabase 가 `user_metadata` (name · avatar_url) 로 매핑한다.
@MainActor
enum GoogleSignInProvider {

    /// `GoogleService-Info.plist` 의 `CLIENT_ID` 로 GIDSignIn 을 설정한다. 앱 시작 시 한 번 호출.
    static func configure() {
        guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let plist = NSDictionary(contentsOfFile: path),
              let clientID = plist["CLIENT_ID"] as? String else {
            print("[GoogleLogin] GoogleService-Info.plist 에 CLIENT_ID 없음 — 재다운로드 필요")
            return
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
    }

    /// Google 로그인 화면을 띄우고 결과를 기다린다.
    ///
    /// - Returns: 성공 credential, 또는 사용자 취소.
    /// - Throws: ``SocialSignInError`` — SDK · 네트워크 · Google 서버 오류.
    static func signIn() async throws -> SocialSignInResult<GoogleSignInCredential> {
        guard let presenter = topViewController() else {
            throw SocialSignInError(reason: "no presenting view controller")
        }
        let nonce = SignInNonce()
        return try await withCheckedThrowingContinuation { continuation in
            GIDSignIn.sharedInstance.signIn(
                withPresenting: presenter,
                hint: nil,
                additionalScopes: nil,
                nonce: nonce.hashed
            ) { result, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.domain == kGIDSignInErrorDomain, nsError.code == GIDSignInError.canceled.rawValue {
                        print("[GoogleLogin] cancelled")
                        continuation.resume(returning: .cancelled)
                    } else {
                        print("[GoogleLogin] error: \(error)")
                        continuation.resume(throwing: SocialSignInError(reason: "\(error)"))
                    }
                    return
                }
                guard let idToken = result?.user.idToken?.tokenString, !idToken.isEmpty else {
                    continuation.resume(throwing: SocialSignInError(reason: "idToken missing/empty"))
                    return
                }
                print("[GoogleLogin] ok")
                continuation.resume(returning: .success(GoogleSignInCredential(idToken: idToken, rawNonce: nonce.raw)))
            }
        }
    }

    /// 활성 창의 최상단 view controller (SDK 표시 기준).
    ///
    /// - Returns: 표시 기준 view controller. 창이 없으면 nil.
    private static func topViewController() -> UIViewController? {
        var top = UIApplication.shared.activeKeyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

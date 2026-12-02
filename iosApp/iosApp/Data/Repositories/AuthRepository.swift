import Foundation
import Supabase

/// Supabase Auth 로그인 호출. Kotlin `auth/AuthActions.kt` (signInWithApple · signInWithGoogle · signInWithEmail) 이식.
///
/// 로그인에 성공하면 supabase-swift 가 `signedIn` 이벤트를 내보내고 `SessionManager.status` 가 `.authenticated` 로
/// 바뀐다 — 다음 화면 이동은 `RootView` 부트스트랩 몫이라 여기서는 세션만 만든다.
/// 로그아웃 · 세션 정리는 `SessionManager` 에 있다.
struct AuthRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// Apple id_token 으로 Supabase 세션을 만든다. Supabase 가 서명 · aud · SHA256(rawNonce) == nonce claim 을 검증한다.
    ///
    /// Apple 은 최초 로그인 때만 이름을 주므로, 있으면 `user_metadata.full_name` 에 저장해 프로필 설정 프리필에 쓴다.
    /// 이름 저장 실패는 로그인 실패로 보지 않는다 (**오류를 삼킨다**).
    ///
    /// - Parameter credential: Apple 로그인 결과.
    func signInWithApple(_ credential: AppleSignInCredential) async throws {
        try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(
            provider: .apple,
            idToken: credential.idToken,
            nonce: credential.rawNonce
        ))
        print("[Auth] Supabase 세션 발급 완료 (Apple)")
        guard let name = credential.fullName, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            try await client.auth.update(user: UserAttributes(data: ["full_name": .string(name)]))
            print("[Auth] Apple user_metadata.full_name 저장 완료")
        } catch {
            print("[Auth] Apple user_metadata 저장 실패 (무시): \(error)")
        }
    }

    /// Google id_token 으로 Supabase 세션을 만든다. 이름 · 사진은 Supabase 가 `user_metadata` 로 자동 매핑한다.
    ///
    /// - Parameter credential: Google 로그인 결과.
    func signInWithGoogle(_ credential: GoogleSignInCredential) async throws {
        try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(
            provider: .google,
            idToken: credential.idToken,
            nonce: credential.rawNonce
        ))
        print("[Auth] Supabase 세션 발급 완료 (Google)")
    }

    /// DEBUG 전용 email / password 로그인. Supabase 대시보드에서 만든 테스트 유저로 두 유저 흐름 (커플 · Realtime) 을 확인할 때 쓴다.
    ///
    /// - Parameters:
    ///   - email: 이메일.
    ///   - password: 비밀번호.
    func signInWithEmail(_ email: String, password: String) async throws {
        try await client.auth.signIn(email: email, password: password)
        print("[Auth] Supabase 세션 발급 완료 (email)")
    }
}

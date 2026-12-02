import CryptoKit
import Foundation
import Security

/// OIDC 로그인 nonce. 클라이언트가 raw 값을 만들어 SHA256 해시만 provider (Apple · Google) 에 보내고,
/// raw 값은 Supabase 에 넘긴다 — Supabase 가 SHA256(raw) 를 계산해 id_token 의 nonce claim 과 비교한다.
struct SignInNonce: Sendable {
    /// Supabase `signInWithIdToken` 에 넘길 원본 nonce.
    let raw: String

    /// provider 요청에 담을 SHA256 hex.
    var hashed: String {
        SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 새 랜덤 nonce 를 만든다 (Apple 문서 예제 charset).
    ///
    /// - Parameter length: nonce 길이. 기본 32.
    init(length: Int = 32) {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        while result.count < length {
            var bytes = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
            precondition(status == errSecSuccess, "SecRandomCopyBytes failed: \(status)")
            for byte in bytes where result.count < length && Int(byte) < charset.count {
                result.append(charset[Int(byte)])
            }
        }
        raw = result
    }
}

/// 소셜 로그인 SDK 단계의 결과. 사용자 취소는 오류가 아니라 [cancelled] 로 구분한다.
enum SocialSignInResult<Credential: Sendable>: Sendable {
    /// provider 로그인 성공.
    case success(Credential)
    /// 사용자가 다이얼로그를 닫았다 — 로그인 화면에서 조용히 무시.
    case cancelled
}

/// 소셜 로그인 SDK 단계의 실패 (취소 제외). 개발자 로그용 사유를 담는다.
struct SocialSignInError: LocalizedError {
    /// 실패 사유.
    let reason: String

    var errorDescription: String? { reason }
}

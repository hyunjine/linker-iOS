import Foundation
import Supabase

/// `public.user_devices` upsert — 푸시 발송 대상 기기 등록. Kotlin `UserDevicesRepository.kt` 이식.
///
/// - 세션이 없으면 아무것도 하지 않는다 (로그인 후 다시 호출된다).
/// - `(user_id, fcm_token)` unique 로 중복을 막고, 충돌 시 갱신만 한다 — 반복 호출해도 안전.
struct UserDevicesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 내 기기의 FCM 토큰을 등록한다.
    ///
    /// - Parameters:
    ///   - token: FCM 등록 토큰.
    ///   - platform: `ios` · `android`.
    /// - Returns: 실제로 upsert 했으면 true, 세션이 없어 건너뛰었으면 false.
    @discardableResult
    func upsertMyDevice(token: String, platform: String) async throws -> Bool {
        guard let uid = client.auth.currentUser?.id else {
            print("[FCM] 세션 없음 — device upsert 스킵")
            return false
        }
        try await client.from("user_devices")
            .upsert(
                UpsertPayload(userID: uid, fcmToken: token, platform: platform),
                onConflict: "user_id,fcm_token"
            )
            .execute()
        return true
    }
}

/// `user_devices` upsert body.
private struct UpsertPayload: Encodable, Sendable {
    let userID: UUID
    let fcmToken: String
    let platform: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case fcmToken = "fcm_token"
        case platform
    }
}

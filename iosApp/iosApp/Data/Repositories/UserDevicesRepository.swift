import Foundation
import Supabase

/// `public.user_devices` upsert — 푸시 발송 대상 기기 등록. Kotlin `UserDevicesRepository.kt` 이식.
///
/// - 세션이 없으면 아무것도 하지 않는다 (로그인 후 다시 호출된다).
/// - 토큰 기기는 `(user_id, fcm_token)`, FID 기기는 `(user_id, fid)` unique 로 중복을 막고 충돌 시 갱신만 한다 — 반복 호출해도 안전.
/// - `fid` 컬럼 · `fcm_token` nullable 은 마이그레이션 `20261202024710__user_devices_fid` (#178) 이후에만 존재한다.
///   FID 경로는 Info.plist `FirebaseMessagingInstallationIdEnabled = YES` 일 때만 쓰이므로, 그 플래그를 켜기 전에 마이그레이션이 적용돼 있어야 한다.
struct UserDevicesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 내 기기의 FCM 등록 토큰을 등록한다 (레거시 토큰 경로).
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
                TokenPayload(userID: uid, fcmToken: token, platform: platform),
                onConflict: "user_id,fcm_token"
            )
            .execute()
        return true
    }

    /// 내 기기의 Firebase Installation ID (FID) 를 등록한다 (#178). 서버는 `fid` 가 있으면 `message.fid` 로 보낸다.
    ///
    /// - Parameters:
    ///   - fid: FCM 에 등록된 Firebase Installation ID.
    ///   - platform: `ios` · `android`.
    /// - Returns: 실제로 upsert 했으면 true, 세션이 없어 건너뛰었으면 false.
    @discardableResult
    func upsertMyDevice(fid: String, platform: String) async throws -> Bool {
        guard let uid = client.auth.currentUser?.id else {
            print("[FCM] 세션 없음 — device upsert 스킵")
            return false
        }
        try await client.from("user_devices")
            .upsert(
                FIDPayload(userID: uid, fid: fid, platform: platform),
                onConflict: "user_id,fid"
            )
            .execute()
        return true
    }

    /// 내 계정의 특정 토큰 row 를 지운다. FID 로 옮겨 간 기기가 예전 토큰 row 로 중복 수신하지 않도록 (#178).
    /// RLS (`user_id = auth.uid()`) 로 내 row 만 지워진다.
    ///
    /// - Parameter token: 지울 FCM 등록 토큰.
    func deleteMyDevice(token: String) async throws {
        guard let uid = client.auth.currentUser?.id else { return }
        try await client.from("user_devices")
            .delete()
            .eq("user_id", value: uid)
            .eq("fcm_token", value: token)
            .execute()
    }
}

/// 토큰 기기 `user_devices` upsert body.
private struct TokenPayload: Encodable, Sendable {
    let userID: UUID
    let fcmToken: String
    let platform: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case fcmToken = "fcm_token"
        case platform
    }
}

/// FID 기기 `user_devices` upsert body. `fcm_token` 은 보내지 않는다 (NULL).
private struct FIDPayload: Encodable, Sendable {
    let userID: UUID
    let fid: String
    let platform: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case fid
        case platform
    }
}

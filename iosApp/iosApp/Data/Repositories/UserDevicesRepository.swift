import Foundation
import Supabase

/// `public.user_devices` upsert — 푸시 발송 대상 기기 등록. Kotlin `UserDevicesRepository.kt` 이식.
///
/// - 세션이 없으면 아무것도 하지 않는다 (로그인 후 다시 호출된다).
/// - 2.0.0 앱은 FID 로만 등록한다 (#178, Info.plist `FirebaseMessagingInstallationIdEnabled = YES`). `(user_id, fid)` unique 로
///   중복을 막고 충돌 시 갱신만 한다 — 반복 호출해도 안전. 토큰 row (`fcm_token`) 는 1.x 앱이 만든다.
/// - `fid` 컬럼 · `fcm_token` nullable 은 마이그레이션 `20261202024710__user_devices_fid` (#178) 이후에만 존재한다 (production 적용 완료).
struct UserDevicesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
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

    /// FID 로 옮겨 간 이 기기의 레거시 토큰 row 를 내 계정에서 지운다 (#178). 남아 있으면 같은 기기가 토큰 · FID 로 두 번 받는다.
    /// RLS (`user_id = auth.uid()`) 로 내 row 만 지워진다.
    ///
    /// FCM 등록 토큰은 `<FID>:<APA91…>` 형식이라 `fcm_token` 이 `<fid>:` 로 시작하는 row 가 이 기기 것이다 —
    /// 토큰을 기억해 두지 않은 1.x 에서 올라온 기기도 이걸로 찾는다. 기억해 둔 토큰이 있으면 그 row 도 지운다.
    ///
    /// - Parameters:
    ///   - fid: 이 기기의 Firebase Installation ID.
    ///   - rememberedToken: 레거시 모드에서 마지막으로 등록해 기억해 둔 토큰. 없으면 nil.
    /// - Returns: 지운 row 수.
    @discardableResult
    func deleteMyLegacyTokens(fid: String, rememberedToken: String?) async throws -> Int {
        guard let uid = client.auth.currentUser?.id else { return 0 }
        var removed = try await client.from("user_devices")
            .delete(returning: .minimal, count: .exact)
            .eq("user_id", value: uid)
            .like("fcm_token", pattern: Self.legacyTokenPattern(fid: fid))
            .execute()
            .count ?? 0
        if let rememberedToken, !Self.isToken(rememberedToken, of: fid) {
            removed += try await client.from("user_devices")
                .delete(returning: .minimal, count: .exact)
                .eq("user_id", value: uid)
                .eq("fcm_token", value: rememberedToken)
                .execute()
                .count ?? 0
        }
        return removed
    }

    /// `fcm_token` 이 이 FID 의 레거시 토큰인지 고르는 LIKE 패턴 (`<fid>:%`).
    /// FID 는 base64url (`A-Z a-z 0-9 - _`) 이라 LIKE 와일드카드 `_` 를 이스케이프한다.
    ///
    /// - Parameter fid: Firebase Installation ID.
    /// - Returns: LIKE 패턴.
    static func legacyTokenPattern(fid: String) -> String {
        let escaped = fid
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
        return "\(escaped):%"
    }

    /// 토큰이 이 FID 로 발급된 레거시 FCM 등록 토큰인지 (`<fid>:` 로 시작).
    ///
    /// - Parameters:
    ///   - token: FCM 등록 토큰.
    ///   - fid: Firebase Installation ID.
    /// - Returns: 같은 설치 (기기) 의 토큰이면 true.
    static func isToken(_ token: String, of fid: String) -> Bool {
        token.hasPrefix("\(fid):")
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

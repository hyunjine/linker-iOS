import Foundation
import Supabase

/// `public.users` 프로필 조회 · 수정. Kotlin `UsersRepository.kt` 이식.
///
/// RLS `users_update_self` 로 `auth.uid()` 와 일치하는 row 만 갱신되므로 별도 권한 체크 없이 항상 "내 것" 만 조작한다.
/// 파트너 조회는 RLS `users_select_self_or_partner` 로 같은 커플 멤버 SELECT 가 허용된다.
///
/// Repository 규칙: 상태 없는 `struct` + `init(client:)` 주입, `async throws` 로 오류를 그대로 올린다
/// (표시 · 재시도 판단은 화면 모델 몫). 오류를 삼키는 메서드는 이름 · 문서에 그 사실을 밝힌다 ([setOutlookConnected]).
struct UsersRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 현재 유저의 `public.users` row. 세션이 없거나 트리거가 아직 안 돌았으면 nil.
    ///
    /// - Returns: 내 프로필. 없으면 nil.
    func myProfile() async throws -> UserProfile? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        return try await profile(id: uid)
    }

    /// 파트너 (같은 커플의 다른 멤버) 프로필. 커플이 없거나 아직 혼자면 nil.
    ///
    /// - Returns: 파트너 프로필. 없으면 nil.
    func partnerProfile() async throws -> UserProfile? {
        guard let myID = client.auth.currentUser?.id else { return nil }
        let mine: [CoupleMemberRef] = try await client.from("couple_members")
            .select("couple_id, user_id")
            .eq("user_id", value: myID)
            .limit(1)
            .execute()
            .value
        guard let coupleID = mine.first?.coupleID else { return nil }
        let partners: [CoupleMemberRef] = try await client.from("couple_members")
            .select("couple_id, user_id")
            .eq("couple_id", value: coupleID)
            .neq("user_id", value: myID)
            .limit(1)
            .execute()
            .value
        guard let partnerID = partners.first?.userID else { return nil }
        return try await profile(id: partnerID)
    }

    /// 온보딩 프로필 설정 완료 저장. `profile_completed_at` 을 지금 시각으로 채워 이후 부트스트랩이 설정 화면을 건너뛰게 한다.
    ///
    /// - Parameters:
    ///   - nickname: 표시 닉네임 (필수).
    ///   - birthDate: 생년월일 (`yyyy-MM-dd`). nil 이면 컬럼을 NULL 로 둔다.
    ///   - profileImageUrl: 프로필 사진 URL. 카카오 avatar 기본값이 들어오는 경로.
    ///   - calendarColor: 캘린더 색상 id (`blue`, `pink`, ...).
    func completeProfile(
        nickname: String,
        birthDate: String?,
        profileImageUrl: String?,
        calendarColor: String
    ) async throws {
        let uid = try requireUserID()
        let patch = ProfilePatch(
            nickname: nickname,
            birthDate: birthDate,
            calendarColor: calendarColor,
            profileImageUrl: .set(profileImageUrl),
            profileCompletedAt: Date().formatted(.iso8601)
        )
        try await client.from("users").update(patch).eq("id", value: uid).execute()
    }

    /// 온보딩 이후 프로필 수정. `profile_completed_at` 은 건드리지 않는다.
    ///
    /// - Parameters:
    ///   - nickname: 새 닉네임.
    ///   - birthDate: 새 생년월일 (`yyyy-MM-dd`). nil 이면 컬럼을 NULL 로 둔다.
    ///   - calendarColor: 새 캘린더 색상 id.
    ///   - profileImageUrl: 새 프로필 사진 URL. nil 이면 컬럼을 건드리지 않는다 (기존 사진 유지).
    func updateProfile(
        nickname: String,
        birthDate: String?,
        calendarColor: String,
        profileImageUrl: String? = nil
    ) async throws {
        let uid = try requireUserID()
        let patch = ProfilePatch(
            nickname: nickname,
            birthDate: birthDate,
            calendarColor: calendarColor,
            profileImageUrl: profileImageUrl.map { .set($0) } ?? .keep,
            profileCompletedAt: nil
        )
        try await client.from("users").update(patch).eq("id", value: uid).execute()
    }

    /// 에브리타임 시간표 공유 identifier 저장 (#306). nil 이면 NULL 로 되돌려 시간표 노출을 취소한다.
    /// DB CHECK 제약 (`^[A-Za-z0-9]{4,32}$`) 을 어기면 Postgrest 오류가 난다 — 형식 검증은 화면에서 먼저 한다.
    ///
    /// - Parameter identifier: 저장할 identifier. nil 이면 해제.
    func updateEverytimeIdentifier(_ identifier: String?) async throws {
        let uid = try requireUserID()
        try await client.from("users")
            .update(NullableColumn(key: "everytime_identifier", value: identifier))
            .eq("id", value: uid)
            .execute()
    }

    /// Outlook 재택 연동 여부를 서버에 표시 (#420). 표시용 플래그라 **오류를 삼키고** 성공 여부만 돌려준다.
    /// 세션이 없으면 아무것도 하지 않고 false.
    ///
    /// - Parameter connected: true 면 지금 시각으로 채우고 (sync 성공 시), false 면 NULL 로 되돌린다 (연동 해제 시).
    /// - Returns: 서버 반영 성공 여부.
    @discardableResult
    func setOutlookConnected(_ connected: Bool) async -> Bool {
        guard let uid = client.auth.currentUser?.id else { return false }
        do {
            try await client.from("users")
                .update(NullableColumn(key: "outlook_connected_at", value: connected ? Date().formatted(.iso8601) : nil))
                .eq("id", value: uid)
                .execute()
            return true
        } catch {
            print("[Outlook] outlook_connected_at 갱신 실패 (connected=\(connected)): \(error)")
            return false
        }
    }

    // MARK: - 내부

    /// id 로 프로필 한 건 조회.
    ///
    /// - Parameter id: 유저 id.
    /// - Returns: 프로필. 없거나 RLS 로 안 보이면 nil.
    private func profile(id: UUID) async throws -> UserProfile? {
        let rows: [UserProfile] = try await client.from("users")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// 로그인 유저 id. 세션이 없으면 오류.
    ///
    /// - Returns: 현재 유저 id.
    private func requireUserID() throws -> UUID {
        guard let uid = client.auth.currentUser?.id else { throw AuthError.sessionMissing }
        return uid
    }
}

/// `couple_members` 에서 필요한 두 컬럼.
private struct CoupleMemberRef: Decodable {
    let coupleID: UUID
    let userID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
        case userID = "user_id"
    }
}

/// 수정하지 않을 컬럼은 키를 빼고, nil 을 넣을 컬럼은 명시적으로 NULL 을 보내기 위한 구분.
private enum PatchValue<Value: Encodable & Sendable>: Sendable {
    /// 컬럼을 건드리지 않는다 (JSON 키 생략).
    case keep
    /// 이 값으로 덮어쓴다. nil 이면 NULL.
    case set(Value?)
}

/// 프로필 update body. 합성 `Encodable` 은 nil 을 키 생략으로 처리해 NULL 로 되돌릴 수 없으므로 직접 인코딩한다.
private struct ProfilePatch: Encodable, Sendable {
    let nickname: String
    let birthDate: String?
    let calendarColor: String
    let profileImageUrl: PatchValue<String>
    /// nil 이면 키 생략 (수정 안 함).
    let profileCompletedAt: String?

    enum CodingKeys: String, CodingKey {
        case nickname
        case birthDate = "birth_date"
        case calendarColor = "calendar_color"
        case profileImageUrl = "profile_image_url"
        case profileCompletedAt = "profile_completed_at"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(nickname, forKey: .nickname)
        try container.encode(birthDate, forKey: .birthDate)  // nil → NULL
        try container.encode(calendarColor, forKey: .calendarColor)
        if case let .set(url) = profileImageUrl { try container.encode(url, forKey: .profileImageUrl) }
        try container.encodeIfPresent(profileCompletedAt, forKey: .profileCompletedAt)
    }
}

/// 컬럼 하나만 갱신하는 body. nil 이면 NULL 을 보낸다.
private struct NullableColumn: Encodable, Sendable {
    let key: String
    let value: String?

    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Key.self)
        try container.encode(value, forKey: Key(stringValue: key))
    }
}

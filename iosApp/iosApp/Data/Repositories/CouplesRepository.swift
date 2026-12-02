import Foundation
import Supabase

/// 커플 조회 · 디데이 anchor 저장. Kotlin `CouplesRepository.kt` 의 일부 이식.
///
/// NOTE(#451): 커플 데이터 계층은 #449 소유다. #451 은 디데이에 필요한 조회 · anchor 저장만 최소 이식했다 —
/// RPC (`create_my_couple` · `join_couple_by_invite` · `unlink_couple` · `set_couple_us_calendar_color`) 는 #449 몫.
/// 병합 시 #449 쪽 파일과 합친다.
struct CouplesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 내 couple id. **생성하지 않는다.** 커플 미소속 · 세션 없음이면 nil.
    ///
    /// - Returns: couple id.
    func myCoupleID() async throws -> UUID? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        let rows: [MemberRow] = try await client.from("couple_members")
            .select("couple_id")
            .eq("user_id", value: uid)
            .execute()
            .value
        return rows.first?.coupleID
    }

    /// id 로 couple row 조회. RLS 로 내가 속한 커플만 보인다.
    ///
    /// - Parameter id: couple id.
    /// - Returns: couple. 없으면 nil.
    func couple(id: UUID) async throws -> Couple? {
        let rows: [Couple] = try await client.from("couples")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// 내가 속한 커플 row. 커플 미소속 · 세션 없음이면 nil.
    ///
    /// - Returns: couple.
    func myCouple() async throws -> Couple? {
        guard let id = try await myCoupleID() else { return nil }
        return try await couple(id: id)
    }

    /// 디데이 anchor 저장 (#329). 커플 공유값 `couples.dday_anchor_date` 를 갱신한다. 커플 미소속이면 아무것도 안 한다.
    ///
    /// - Parameter date: `yyyy-MM-dd`. nil 이면 NULL 로 되돌려 다음 진입 시 empty state.
    func updateDdayAnchor(_ date: String?) async throws {
        guard let coupleID = try await myCoupleID() else { return }
        try await client.from("couples")
            .update(AnchorPatch(date: date))
            .eq("id", value: coupleID)
            .execute()
    }
}

/// `couple_members` 의 couple_id.
private struct MemberRow: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

/// anchor update body. nil 이면 NULL 을 보내려고 직접 인코딩한다.
private struct AnchorPatch: Encodable, Sendable {
    let date: String?

    enum CodingKeys: String, CodingKey {
        case date = "dday_anchor_date"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(date, forKey: .date)
    }
}

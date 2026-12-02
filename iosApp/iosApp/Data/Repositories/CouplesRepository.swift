import Foundation
import Supabase

/// 커플 조회 · 생성 · 합류 · 해제. Kotlin `CouplesRepository.kt` 이식.
///
/// RLS 로는 초대코드 lookup · 원자적 join 이 불가능해 `create_my_couple()` · `join_couple_by_invite(text)` ·
/// `unlink_couple()` · `set_couple_us_calendar_color(text)` RPC 로 위임한다.
struct CouplesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 현재 유저의 커플을 조회한다. 없으면 새 커플을 만들고 자신을 첫 멤버로 넣는다.
    /// 재진입 시 같은 커플이 반환되어 idempotent.
    ///
    /// - Returns: 내 커플 id · 초대코드.
    func createOrGetMyCouple() async throws -> MyCoupleRef {
        let rows: [MyCoupleRef] = try await client.rpc("create_my_couple").execute().value
        guard let first = rows.first else {
            throw CouplesRepositoryError.emptyResponse(function: "create_my_couple")
        }
        return first
    }

    /// id 로 couple row 조회. RLS 로 내가 속한 커플만 반환된다.
    ///
    /// - Parameter id: 커플 id.
    /// - Returns: 커플. 없거나 RLS 로 안 보이면 nil.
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
    /// - Returns: 내 커플.
    func myCouple() async throws -> Couple? {
        guard let id = try await myCoupleID() else { return nil }
        return try await couple(id: id)
    }

    /// 현재 유저의 couple_id 만 조회한다. **생성하지 않는다** — "커플이 있는지" 판단용.
    ///
    /// - Returns: 내 커플 id. 없거나 세션이 없으면 nil.
    func myCoupleID() async throws -> UUID? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        let rows: [CoupleIDRow] = try await client.from("couple_members")
            .select("couple_id")
            .eq("user_id", value: uid)
            .limit(1)
            .execute()
            .value
        return rows.first?.coupleID
    }

    /// 초대코드로 상대방 커플에 합류한다. 기존 소속 커플에서는 자동으로 나온다.
    /// 서버가 코드를 정규화 (upper + trim) 하므로 입력값을 그대로 넘겨도 된다.
    ///
    /// - Parameter code: 상대방 초대코드.
    /// - Returns: 합류한 커플 id.
    func join(inviteCode code: String) async throws -> UUID {
        try await client.rpc("join_couple_by_invite", params: ["p_code": code]).execute().value
    }

    /// 커플 연결 해제. 현재 커플에서 나와 새 solo 커플로 옮긴다.
    /// 내가 만든 일정은 새 커플로 함께 옮겨지고, 파트너 일정은 옛 커플에 남는다.
    ///
    /// - Returns: 새 solo 커플 id.
    @discardableResult
    func unlink() async throws -> UUID {
        try await client.rpc("unlink_couple").execute().value
    }

    /// 디데이 앵커 날짜 저장 (#329). 커플 단위 공유값 `couples.dday_anchor_date` 를 갱신한다.
    /// 커플 미소속이면 아무것도 하지 않는다.
    ///
    /// - Parameter date: 앵커 날짜 (`yyyy-MM-dd`). nil 이면 NULL 로 리셋.
    func updateDdayAnchor(_ date: String?) async throws {
        guard let coupleID = try await myCoupleID() else { return }
        try await client.from("couples")
            .update(DdayAnchorPatch(ddayAnchorDate: date))
            .eq("id", value: coupleID)
            .execute()
    }

    /// 공동 (Us) 캘린더 색 저장 (#392). 서버가 호출자의 커플을 찾아 `couples.us_calendar_color` 를 갱신하고,
    /// 예전 앱 호환을 위해 두 멤버의 `users.us_calendar_color` 도 맞춘다. 형식 오류 · 커플 미소속이면 서버 오류.
    ///
    /// - Parameter calendarColor: 캘린더 색 id (프리셋 `blue`, `pink`, ... · 커스텀 `#RRGGBB`).
    func updateUsCalendarColor(_ calendarColor: String) async throws {
        try await client.rpc("set_couple_us_calendar_color", params: ["p_color": calendarColor]).execute()
    }

    /// 공동 (Us) 캘린더 색 id 결정 (#392). 커플 공유값 → 내 per-user 값 (#245, 전환기 호환) 순.
    ///
    /// - Parameters:
    ///   - coupleColor: `couples.us_calendar_color`.
    ///   - myColor: 내 `users.us_calendar_color`.
    /// - Returns: 색 id. 둘 다 nil 이면 nil (호출부가 보라색으로 fallback).
    static func resolveUsCalendarColorID(coupleColor: String?, myColor: String?) -> String? {
        coupleColor ?? myColor
    }
}

/// ``CouplesRepository`` 고유 오류.
enum CouplesRepositoryError: Error {
    /// RPC 가 row 를 하나도 돌려주지 않았다.
    case emptyResponse(function: String)
}

/// `couple_members` 의 `couple_id` 한 컬럼.
private struct CoupleIDRow: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

/// `dday_anchor_date` update body. nil 이면 NULL 을 보낸다.
private struct DdayAnchorPatch: Encodable, Sendable {
    let ddayAnchorDate: String?

    enum CodingKeys: String, CodingKey {
        case ddayAnchorDate = "dday_anchor_date"
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ddayAnchorDate, forKey: .ddayAnchorDate)  // nil → NULL
    }
}

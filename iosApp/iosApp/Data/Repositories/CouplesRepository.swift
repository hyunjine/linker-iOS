import Foundation
import Supabase

/// `public.couples` 조회. Kotlin `CouplesRepository.kt` 이식.
///
/// 지금은 위젯 payload (#456) 가 쓰는 조회만 있다. 커플 생성 · 합류 · 해제 · 디데이 저장은 #449 · #451 이 채운다.
struct CouplesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 현재 유저의 couple_id 만 조회. **생성하지 않는다**. 커플이 없거나 세션이 없으면 nil.
    ///
    /// - Returns: 내 couple_id.
    func myCoupleIDOrNil() async throws -> UUID? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        let rows: [CoupleIDRow] = try await client.from("couple_members")
            .select("couple_id")
            .eq("user_id", value: uid)
            .execute()
            .value
        return rows.first?.coupleID
    }

    /// id 로 couple row 조회. RLS 로 내가 속한 커플만 보인다.
    ///
    /// - Parameter id: couples.id.
    /// - Returns: 커플. 없으면 nil.
    func couple(id: UUID) async throws -> Couple? {
        let rows: [Couple] = try await client.from("couples")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// 내가 속한 커플의 full row. 커플 미소속 · 세션 없음이면 nil.
    ///
    /// - Returns: 내 커플.
    func myCoupleOrNil() async throws -> Couple? {
        guard let id = try await myCoupleIDOrNil() else { return nil }
        return try await couple(id: id)
    }
}

/// 공동 (Us) 캘린더 색 id 결정 (#392). 커플 공유값 → 내 per-user 값 (#245, 전환기 호환) 순.
/// 둘 다 nil 이면 nil — 호출부가 `LinkerColor.calendarPurple` 로 fallback. Kotlin `resolveUsCalendarColorId` 이식.
///
/// - Parameters:
///   - coupleColor: `couples.us_calendar_color`.
///   - myColor: 내 `users.us_calendar_color`.
/// - Returns: 색 id.
func resolveUsCalendarColorID(coupleColor: String?, myColor: String?) -> String? {
    coupleColor ?? myColor
}

/// `couple_members` 에서 couple_id 만.
private struct CoupleIDRow: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

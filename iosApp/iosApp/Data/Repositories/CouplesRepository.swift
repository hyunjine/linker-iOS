import Foundation
import Supabase

// NOTE(#450): 커플 데이터는 #449 소유. 메인 캘린더의 공동(Us) 색 (#392) 조회에 필요한 조회 메서드만
// Kotlin `CouplesRepository.kt` 에서 먼저 옮긴다. #449 머지 시 그쪽 구현 (RPC · 연결 해제 등) 으로 합친다.

/// `public.couples` row. [linkedAt] 이 있으면 두 명 연결 완료.
struct Couple: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let inviteCode: String
    let linkedAt: String?
    /// 디데이 시작 날짜 (#329).
    let ddayAnchorDate: String?
    /// 커플 공유 공동(Us) 캘린더 색 (#392). nil 이면 내 `users.us_calendar_color` 로 fallback.
    let usCalendarColor: String?

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
        case linkedAt = "linked_at"
        case ddayAnchorDate = "dday_anchor_date"
        case usCalendarColor = "us_calendar_color"
    }
}

/// 커플 조회. RLS 로 내가 속한 커플만 보인다.
struct CouplesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 내가 속한 커플 row. 커플 미소속 · 세션 없음이면 nil.
    ///
    /// - Returns: 내 커플.
    func myCouple() async throws -> Couple? {
        guard let id = try await SchedulesRepository(client: client).myCoupleID() else { return nil }
        let rows: [Couple] = try await client.from("couples").select().eq("id", value: id).limit(1).execute().value
        return rows.first
    }

    /// 공동(Us) 캘린더 색 id 결정 (#392). 커플 공유값 → 내 프로필 값 순.
    ///
    /// - Parameters:
    ///   - coupleColor: `couples.us_calendar_color`.
    ///   - myColor: `users.us_calendar_color`.
    /// - Returns: 색 id. 둘 다 없으면 nil.
    static func resolveUsCalendarColorID(coupleColor: String?, myColor: String?) -> String? {
        coupleColor ?? myColor
    }
}

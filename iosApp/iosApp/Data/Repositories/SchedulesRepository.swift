import Foundation
import Supabase

/// `public.schedules` 조회 · 수정. Kotlin `SchedulesRepository.kt` 이식.
/// RLS `schedules_all_in_my_couple` 로 내 커플 스케줄만 접근할 수 있다.
///
/// NOTE (#455): 이 파일은 #450 (Schedules) 담당이다. #455 시점 `develop/v2.0.0` 에 없어 Outlook 미러에 필요한
/// 최소한 (클라이언트 · ``myCoupleId()``) 만 둔다. Outlook 미러 전용 메서드는 `SchedulesRepository+OutlookMirror.swift`.
/// #450 이 들어오면 이 파일은 #450 것으로 대체하고, `client` 를 확장 파일에서 볼 수 있게 (`private` 아님) 유지한다.
struct SchedulesRepository: Sendable {

    /// Supabase 클라이언트. 확장 파일 (`+OutlookMirror`) 이 쓰므로 `private` 이 아니다.
    let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 현재 유저의 couple_id. 세션이 없거나 아직 커플이 아니면 nil.
    /// 캐시하지 않는다 — 커플 이동 · 파트너 참여가 바로 반영되도록 매번 조회 (Kotlin `CouplesRepository.myCoupleIdOrNull`).
    ///
    /// - Returns: 내 couple_id.
    func myCoupleId() async throws -> UUID? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        let rows: [CoupleIdRow] = try await client.from("couple_members")
            .select("couple_id")
            .eq("user_id", value: uid)
            .limit(1)
            .execute()
            .value
        return rows.first?.coupleID
    }
}

/// `couple_members.couple_id` 한 컬럼.
private struct CoupleIdRow: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

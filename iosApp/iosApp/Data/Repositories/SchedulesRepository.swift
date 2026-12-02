import Foundation
import Supabase

/// `public.schedules` 조회 · 수정. Kotlin `SchedulesRepository.kt` 이식.
///
/// RLS `schedules_all_in_my_couple` 로 내 커플 스케줄만 접근된다. couple_id 는 매 호출마다 새로 조회한다
/// (커플 이동 · 파트너 참여가 바로 반영되도록 캐시하지 않는다).
///
/// 지금은 위젯 payload · 푸시 탭 이동 (#456) 이 쓰는 조회만 있다. 일정 CRUD · 검색은 #450, 할 일은 #452 가 채운다.
struct SchedulesRepository: Sendable {

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// 현재 유저의 couple_id. 세션이 없거나 아직 커플이 없으면 nil. Kotlin `CouplesRepository.myCoupleIdOrNull` 대응.
    ///
    /// - Returns: 내 couple_id.
    func myCoupleID() async throws -> UUID? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        let rows: [CoupleMemberRow] = try await client.from("couple_members")
            .select("couple_id")
            .eq("user_id", value: uid)
            .execute()
            .value
        return rows.first?.coupleID
    }

    /// `[from, to]` 범위와 겹치는 스케줄 (`start_date <= to AND end_date >= from`). 반만 겹치는 것도 포함.
    ///
    /// - Parameters:
    ///   - from: 범위 시작 (`yyyy-MM-dd`).
    ///   - to: 범위 끝 (`yyyy-MM-dd`, 포함).
    /// - Returns: 스케줄 rows. 커플이 없으면 빈 배열.
    func listInRange(from: String, to: String) async throws -> [Schedule] {
        guard let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("schedules")
            .select()
            .eq("couple_id", value: coupleID)
            .lte("start_date", value: to)
            .gte("end_date", value: from)
            .execute()
            .value
    }

    /// 미완료 할 일 (`type='task' AND is_done=false AND start_date <= upTo`). 위젯 · 할 일 "남은 일" 탭 공용 기준.
    /// 반복 할 일은 미래 인스턴스가 미리 만들어져 있어 상한이 없으면 목록이 넘친다. 오래된 (밀린) 것부터 정렬.
    ///
    /// - Parameter upTo: 포함할 마지막 날짜 (`yyyy-MM-dd`, 보통 오늘).
    /// - Returns: 할 일 rows. 커플이 없으면 빈 배열.
    func listOpenTasks(upTo: String) async throws -> [Schedule] {
        guard let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("schedules")
            .select()
            .eq("couple_id", value: coupleID)
            .eq("type", value: "task")
            .eq("is_done", value: false)
            .lte("start_date", value: upTo)
            .order("start_date", ascending: true)
            .execute()
            .value
    }

    /// id 로 스케줄 한 건. 없거나 RLS 로 안 보이면 (삭제 · 다른 커플) nil.
    ///
    /// - Parameter id: schedules.id.
    /// - Returns: 스케줄 row.
    func schedule(id: UUID) async throws -> Schedule? {
        let rows: [Schedule] = try await client.from("schedules")
            .select()
            .eq("id", value: id)
            .limit(1)
            .execute()
            .value
        return rows.first
    }
}

/// `couple_members` 에서 couple_id 만.
private struct CoupleMemberRow: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

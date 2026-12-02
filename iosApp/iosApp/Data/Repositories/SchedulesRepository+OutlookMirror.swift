import Foundation
import Supabase

/// Outlook 재택 미러 (`source = 'outlook'`) 전용 `schedules` 조작 (#242 · #455).
/// Kotlin `OutlookSyncService` 가 직접 부르던 Postgrest 호출을 Schedules Repository 로 모은 것.
extension SchedulesRepository {

    /// 미러 upsert. 서버 unique 제약 `(created_by, external_id)` 를 conflict target 으로 쓴다 — 바꾸면
    /// 예전 앱이 42P10 으로 깨지므로 앱 · DB 를 같이 바꿔야 한다.
    ///
    /// - Parameter mirrors: upsert 할 미러. 비면 아무것도 하지 않는다.
    func upsertOutlookMirrors(_ mirrors: [OutlookMirrorSchedule]) async throws {
        guard !mirrors.isEmpty else { return }
        try await client.from("schedules")
            .upsert(mirrors, onConflict: "created_by,external_id", returning: .minimal)
            .execute()
    }

    /// [from] ~ [to] 와 겹치는 내 Outlook 미러의 (id, external_id).
    ///
    /// - Parameters:
    ///   - createdBy: 내 유저 id.
    ///   - from: 시작일 `yyyy-MM-dd` (포함).
    ///   - to: 종료일 `yyyy-MM-dd` (포함).
    /// - Returns: 미러 목록.
    func outlookMirrorRefs(createdBy: UUID, from: String, to: String) async throws -> [OutlookMirrorRef] {
        try await client.from("schedules")
            .select("id, external_id")
            .eq("created_by", value: createdBy)
            .eq("source", value: "outlook")
            .lte("start_date", value: to)
            .gte("end_date", value: from)
            .execute()
            .value
    }

    /// 스케줄 여러 건 삭제.
    ///
    /// - Parameter ids: 지울 schedule id. 비면 아무것도 하지 않는다.
    func deleteSchedules(ids: [UUID]) async throws {
        guard !ids.isEmpty else { return }
        try await client.from("schedules")
            .delete()
            .in("id", values: ids)
            .execute()
    }

    /// 내 Outlook 미러 전부 삭제 (연동 해제). 파트너 화면에서도 사라진다.
    ///
    /// - Parameter createdBy: 내 유저 id.
    func deleteAllOutlookMirrors(createdBy: UUID) async throws {
        try await client.from("schedules")
            .delete()
            .eq("created_by", value: createdBy)
            .eq("source", value: "outlook")
            .execute()
    }
}

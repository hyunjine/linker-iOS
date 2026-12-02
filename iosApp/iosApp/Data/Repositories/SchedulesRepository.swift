import Foundation
import Supabase

/// `public.schedules` 접근. Kotlin `SchedulesRepository.kt` 의 일부 이식.
///
/// NOTE(#451): 일정 데이터 계층은 #450 소유다. #451 은 디데이 milestone 캘린더 반영
/// (``replaceDdayMilestones(_:)``) 만 최소 이식했다 — 병합 시 #450 쪽 파일에 이 메서드를 옮긴다.
struct SchedulesRepository: Sendable {

    private let client: SupabaseClient
    private let couples: CouplesRepository

    /// - Parameters:
    ///   - client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    ///   - couples: 내 couple id 조회에 쓸 Repository.
    init(client: SupabaseClient = SupabaseProvider.client, couples: CouplesRepository? = nil) {
        self.client = client
        self.couples = couples ?? CouplesRepository(client: client)
    }

    /// 디데이 milestone 을 공동 캘린더 종일 일정으로 전체 교체한다 (#329).
    ///
    /// - 커플 단위 (`owner_kind='us'`) 종일 일정 (`type='schedule'`, `all_day=true`).
    /// - `source='dday_milestone'`, `external_id=라벨` 로 태그해 다음 교체 때 이전 milestone 을 정확히 지운다.
    /// - 서버 트리거가 `dday_milestone` insert 알림을 건너뛴다 (30개 알림 폭탄 방지).
    /// - 커플 · 세션이 없으면 아무것도 안 한다.
    ///
    /// - Parameter milestones: (라벨, 날짜 `yyyy-MM-dd`) 목록. 비어 있으면 삭제만 한다.
    func replaceDdayMilestones(_ milestones: [(label: String, date: String)]) async throws {
        guard let coupleID = try await couples.myCoupleID(), let uid = client.auth.currentUser?.id else { return }

        try await client.from("schedules")
            .delete()
            .eq("couple_id", value: coupleID)
            .eq("source", value: "dday_milestone")
            .execute()

        guard !milestones.isEmpty else { return }
        let payloads = milestones.map {
            MilestoneInsert(coupleID: coupleID, createdBy: uid, title: $0.label, date: $0.date)
        }
        try await client.from("schedules").insert(payloads).execute()
    }
}

/// milestone 한 건 INSERT body (Kotlin `InsertPayload` 의 milestone 조합). 기본값 컬럼도 Kotlin 과 같게 명시한다.
private struct MilestoneInsert: Encodable, Sendable {
    let coupleID: UUID
    let createdBy: UUID
    let title: String
    let date: String

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
        case createdBy = "created_by"
        case type
        case ownerKind = "owner_kind"
        case title
        case startDate = "start_date"
        case endDate = "end_date"
        case allDay = "all_day"
        case isPrivate = "is_private"
        case reminderMinutesBefore = "reminder_minutes_before"
        case reminderTime = "reminder_time"
        case source
        case externalID = "external_id"
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(coupleID, forKey: .coupleID)
        try c.encode(createdBy, forKey: .createdBy)
        try c.encode("schedule", forKey: .type)
        try c.encode("us", forKey: .ownerKind)
        try c.encode(title, forKey: .title)
        try c.encode(date, forKey: .startDate)
        try c.encode(date, forKey: .endDate)
        try c.encode(true, forKey: .allDay)
        try c.encode(false, forKey: .isPrivate)
        try c.encode(5, forKey: .reminderMinutesBefore)
        try c.encode("09:00:00", forKey: .reminderTime)
        try c.encode("dday_milestone", forKey: .source)
        try c.encode(title, forKey: .externalID)
    }
}

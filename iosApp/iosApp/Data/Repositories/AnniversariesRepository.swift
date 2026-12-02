import Foundation
import Supabase

// NOTE(#450): 기념일 데이터는 #451 소유. 메인 캘린더 chip · 검색이 필요해 Kotlin `AnniversariesRepository.kt` 를
// 그대로 옮겨 먼저 만든다. #451 머지 시 그쪽 구현으로 합친다.

/// `public.couple_anniversaries` row.
struct Anniversary: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let coupleID: UUID
    let title: String
    /// 기준 날짜 (`yyyy-MM-dd`).
    let date: String
    /// 매년 반복 여부.
    let repeatYearly: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case coupleID = "couple_id"
        case title
        case date
        case repeatYearly = "repeat_yearly"
    }
}

/// `public.couple_anniversaries` CRUD. RLS `anniversaries_all_in_my_couple` 로 내 커플 기념일만 접근된다.
struct AnniversariesRepository: Sendable {

    private let client: SupabaseClient
    private let schedules: SchedulesRepository

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
        self.schedules = SchedulesRepository(client: client)
    }

    /// 내 커플의 기념일 (날짜 오름차순). 커플이 없으면 빈 배열.
    ///
    /// - Returns: 기념일 목록.
    func list() async throws -> [Anniversary] {
        guard let coupleID = try await schedules.myCoupleID() else { return [] }
        return try await client.from("couple_anniversaries")
            .select()
            .eq("couple_id", value: coupleID)
            .order("date", ascending: true)
            .execute()
            .value
    }

    /// 제목 부분일치 (대소문자 무시) 검색.
    ///
    /// - Parameter query: 검색어. 공백뿐이면 빈 결과.
    /// - Returns: 날짜 오름차순.
    func search(_ query: String) async throws -> [Anniversary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let coupleID = try await schedules.myCoupleID() else { return [] }
        return try await client.from("couple_anniversaries")
            .select()
            .eq("couple_id", value: coupleID)
            .ilike("title", pattern: "%\(trimmed)%")
            .order("date", ascending: true)
            .execute()
            .value
    }

    /// 기념일 추가.
    ///
    /// - Parameters:
    ///   - title: 제목.
    ///   - date: 기준 날짜.
    ///   - repeatYearly: 매년 반복 여부.
    /// - Returns: 새 row id.
    @discardableResult
    func create(title: String, date: CalendarDate, repeatYearly: Bool = true) async throws -> UUID {
        guard let coupleID = try await schedules.myCoupleID() else { throw SchedulesError.noCouple }
        let inserted: Anniversary = try await client.from("couple_anniversaries")
            .insert(AnniversaryInsert(coupleID: coupleID, title: title, date: date.iso, repeatYearly: repeatYearly))
            .select()
            .single()
            .execute()
            .value
        return inserted.id
    }

    /// 기념일 삭제.
    ///
    /// - Parameter id: couple_anniversaries.id.
    func delete(id: UUID) async throws {
        try await client.from("couple_anniversaries").delete().eq("id", value: id).execute()
    }
}

/// INSERT body (id 는 서버 기본값).
private struct AnniversaryInsert: Encodable, Sendable {
    let coupleID: UUID
    let title: String
    let date: String
    let repeatYearly: Bool

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
        case title
        case date
        case repeatYearly = "repeat_yearly"
    }
}

import Foundation
import Supabase

/// `public.couple_anniversaries` CRUD. Kotlin `AnniversariesRepository.kt` 이식 (+ ``update(id:title:date:repeatYearly:)``).
///
/// RLS `anniversaries_all_in_my_couple` 로 내 커플 기념일만 보이고 고칠 수 있다.
struct AnniversariesRepository: Sendable {

    /// 제목 최대 길이 (DB `VARCHAR(60)`).
    static let titleMaxLength = 60

    private let client: SupabaseClient
    private let couples: CouplesRepository

    /// - Parameters:
    ///   - client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    ///   - couples: 내 couple id 조회에 쓸 Repository.
    init(client: SupabaseClient = SupabaseProvider.client, couples: CouplesRepository? = nil) {
        self.client = client
        self.couples = couples ?? CouplesRepository(client: client)
    }

    /// 내 커플의 기념일 목록 (date 오름차순). 커플이 없으면 빈 배열.
    ///
    /// - Returns: 기념일 목록.
    func list() async throws -> [Anniversary] {
        guard let coupleID = try await couples.myCoupleID() else { return [] }
        return try await client.from("couple_anniversaries")
            .select()
            .eq("couple_id", value: coupleID)
            .order("date", ascending: true)
            .execute()
            .value
    }

    /// 제목 부분일치 (대소문자 무시) 검색. 공백뿐인 질의는 빈 결과.
    ///
    /// - Parameter query: 검색어.
    /// - Returns: 일치하는 기념일 (date 오름차순).
    func search(_ query: String) async throws -> [Anniversary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let coupleID = try await couples.myCoupleID() else { return [] }
        return try await client.from("couple_anniversaries")
            .select()
            .eq("couple_id", value: coupleID)
            .ilike("title", pattern: "%\(trimmed)%")
            .order("date", ascending: true)
            .execute()
            .value
    }

    /// 기념일 추가. id 는 서버 `gen_random_uuid()` 가 채운다.
    ///
    /// - Parameters:
    ///   - title: 제목.
    ///   - date: 날짜 (`yyyy-MM-dd`).
    ///   - repeatYearly: 매년 반복 여부.
    /// - Returns: 새 row id.
    @discardableResult
    func create(title: String, date: String, repeatYearly: Bool = true) async throws -> UUID {
        guard let coupleID = try await couples.myCoupleID() else { throw AnniversaryError.noCouple }
        let inserted: Anniversary = try await client.from("couple_anniversaries")
            .insert(InsertPayload(coupleID: coupleID, title: title, date: date, repeatYearly: repeatYearly))
            .select()
            .single()
            .execute()
            .value
        return inserted.id
    }

    /// 기념일 수정. Kotlin 에는 없던 기능 (#451) — 같은 RLS 로 내 커플 row 만 갱신된다.
    ///
    /// - Parameters:
    ///   - id: 수정할 row id.
    ///   - title: 새 제목.
    ///   - date: 새 날짜 (`yyyy-MM-dd`).
    ///   - repeatYearly: 새 매년 반복 여부.
    func update(id: UUID, title: String, date: String, repeatYearly: Bool) async throws {
        try await client.from("couple_anniversaries")
            .update(UpdatePayload(title: title, date: date, repeatYearly: repeatYearly))
            .eq("id", value: id)
            .execute()
    }

    /// 기념일 삭제.
    ///
    /// - Parameter id: 삭제할 row id.
    func delete(id: UUID) async throws {
        try await client.from("couple_anniversaries")
            .delete()
            .eq("id", value: id)
            .execute()
    }
}

/// 기념일 저장 오류.
enum AnniversaryError: LocalizedError {
    /// 커플에 속하지 않은 유저가 저장을 시도했다.
    case noCouple

    var errorDescription: String? {
        switch self {
        case .noCouple: "커플에 속하지 않은 유저가 기념일 저장 시도"
        }
    }
}

/// INSERT body. id 를 빼야 서버 default 가 발동한다 (Kotlin `InsertPayload` 와 같은 이유).
private struct InsertPayload: Encodable, Sendable {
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

/// UPDATE body. couple_id 는 바꾸지 않는다.
private struct UpdatePayload: Encodable, Sendable {
    let title: String
    let date: String
    let repeatYearly: Bool

    enum CodingKeys: String, CodingKey {
        case title
        case date
        case repeatYearly = "repeat_yearly"
    }
}

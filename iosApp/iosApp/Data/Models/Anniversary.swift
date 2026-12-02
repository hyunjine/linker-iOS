import Foundation

/// `public.couple_anniversaries` row (Kotlin `AnniversariesRepository.Row`).
struct Anniversary: Codable, Identifiable, Hashable, Sendable {
    /// row id.
    let id: UUID
    /// 소속 커플 id.
    let coupleID: UUID
    /// 제목. DB `VARCHAR(60)`.
    var title: String
    /// 날짜 (`yyyy-MM-dd`).
    var date: String
    /// 매년 반복 여부. DB 기본값 true.
    var repeatYearly: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case coupleID = "couple_id"
        case title
        case date
        case repeatYearly = "repeat_yearly"
    }
}

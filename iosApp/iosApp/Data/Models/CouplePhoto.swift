import Foundation

/// `public.couple_photos` row. 사진 메타만 담고 파일은 private `couple-photos` 버킷에 있다.
///
/// 날짜 · 시각 컬럼은 DB 문자열 그대로 둔다 — `taken_on` 은 `yyyy-MM-dd`, `created_at` 은 ISO 8601 (timestamptz).
struct CouplePhoto: Codable, Identifiable, Hashable, Sendable {
    /// 사진 id. Storage 경로에 들어가므로 업로드 시 클라이언트가 먼저 만든다.
    let id: UUID

    /// 소유 커플 id.
    let coupleID: UUID

    /// 올린 사람 (`public.users.id`).
    let uploadedBy: UUID

    /// 사진을 붙인 날짜 (`yyyy-MM-dd`).
    let takenOn: String

    /// 원본 Storage 경로 (`{coupleId}/{photoId}.jpg`).
    let storagePath: String

    /// 썸네일 Storage 경로 (`{coupleId}/{photoId}_thumb.jpg`).
    let thumbPath: String

    /// 올린 시각 (timestamptz 문자열).
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case coupleID = "couple_id"
        case uploadedBy = "uploaded_by"
        case takenOn = "taken_on"
        case storagePath = "storage_path"
        case thumbPath = "thumb_path"
        case createdAt = "created_at"
    }
}

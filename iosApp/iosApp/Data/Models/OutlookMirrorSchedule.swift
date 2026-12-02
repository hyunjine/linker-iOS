import Foundation

/// Outlook 재택 미러 `schedules` upsert body (#242). `source = 'outlook'`, `external_id` = Graph event id.
///
/// 컬럼을 모두 명시한다 — 하나라도 빠지면 `type NOT NULL` 위반 · `source` 가 기본값 `internal` 로 저장되는 문제가
/// 있었다 (Kotlin `OutlookMirrorInsert` 주석 참고). `start_time` · `end_time` 은 `HH:mm:ss`.
struct OutlookMirrorSchedule: Encodable, Equatable, Sendable {
    let coupleId: UUID
    let createdBy: UUID
    /// 항상 `schedule`.
    let type: String
    /// 항상 `me`.
    let ownerKind: String
    /// 항상 ``RemoteWorkSubject/mirrorTitle``.
    let title: String
    /// `yyyy-MM-dd`.
    let startDate: String
    /// `yyyy-MM-dd` (시작일과 같음).
    let endDate: String
    let allDay: Bool
    /// `HH:mm:ss`.
    let startTime: String?
    /// `HH:mm:ss`.
    let endTime: String?
    let isPrivate: Bool
    /// 항상 `outlook`.
    let source: String
    /// Graph event id.
    let externalId: String

    enum CodingKeys: String, CodingKey {
        case coupleId = "couple_id"
        case createdBy = "created_by"
        case type
        case ownerKind = "owner_kind"
        case title
        case startDate = "start_date"
        case endDate = "end_date"
        case allDay = "all_day"
        case startTime = "start_time"
        case endTime = "end_time"
        case isPrivate = "is_private"
        case source
        case externalId = "external_id"
    }

    /// nil 시각도 키를 빼지 않고 NULL 로 보낸다 (Kotlin 직렬화와 같은 body).
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(coupleId, forKey: .coupleId)
        try c.encode(createdBy, forKey: .createdBy)
        try c.encode(type, forKey: .type)
        try c.encode(ownerKind, forKey: .ownerKind)
        try c.encode(title, forKey: .title)
        try c.encode(startDate, forKey: .startDate)
        try c.encode(endDate, forKey: .endDate)
        try c.encode(allDay, forKey: .allDay)
        try c.encode(startTime, forKey: .startTime)
        try c.encode(endTime, forKey: .endTime)
        try c.encode(isPrivate, forKey: .isPrivate)
        try c.encode(source, forKey: .source)
        try c.encode(externalId, forKey: .externalId)
    }
}

/// 기존 Outlook 미러의 (id, external_id) — stale 판정용.
struct OutlookMirrorRef: Decodable, Equatable, Sendable {
    let id: UUID
    let externalId: String?

    enum CodingKeys: String, CodingKey {
        case id
        case externalId = "external_id"
    }
}

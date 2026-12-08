import Foundation

/// `public.notifications` row (#303 알림 내역). 푸시를 보내는 edge function 이 수신자 단위로 기록하고,
/// 앱은 RLS `notifications_select_own` 으로 본인 row 만 읽는다.
///
/// `Foundation.Notification` 과 이름이 겹치지 않도록 `NotificationRecord` 로 둔다.
struct NotificationRecord: Codable, Identifiable, Hashable, Sendable {
    /// notifications.id.
    let id: UUID

    /// 종류 원문 — `partner` · `reminder` · `announcement` · `update`. 모르는 값은 화면에서 건너뛴다.
    let kind: String

    /// 표시 제목.
    let title: String

    /// 표시 본문.
    let body: String

    /// 받은 시각 (timestamptz ISO 8601, 예: `2026-09-23T01:37:33.655+00:00`).
    let createdAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case kind
        case title
        case body
        case createdAt = "created_at"
    }
}

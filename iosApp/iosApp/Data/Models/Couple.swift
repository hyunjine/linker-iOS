import Foundation

/// `public.couples` row (Kotlin `CouplesRepository.CoupleFull`).
///
/// NOTE(#451): #449 가 커플 데이터 계층의 주인이다. #451 이 디데이 anchor 를 읽고 쓰려고 최소 이식했다 —
/// 병합 시 #449 쪽 정의와 합친다.
struct Couple: Codable, Identifiable, Hashable, Sendable {
    /// couple id.
    let id: UUID
    /// 초대 코드.
    let inviteCode: String
    /// 두 명 매칭 완료 시각 (timestamptz). nil 이면 아직 혼자.
    var linkedAt: String?
    /// 디데이 시작 날짜 (`yyyy-MM-dd`, #329). nil 이면 미설정.
    var ddayAnchorDate: String?
    /// 공동 (Us) 캘린더 색 (#392).
    var usCalendarColor: String?

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
        case linkedAt = "linked_at"
        case ddayAnchorDate = "dday_anchor_date"
        case usCalendarColor = "us_calendar_color"
    }
}

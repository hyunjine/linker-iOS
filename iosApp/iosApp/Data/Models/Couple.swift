import Foundation

/// `public.couples` row. Kotlin `CouplesRepository.CoupleFull` 이식.
///
/// [linkedAt] 이 있으면 두 명 매칭 완료. 날짜 · 시각 컬럼은 DB 문자열 그대로 둔다.
struct Couple: Codable, Identifiable, Hashable, Sendable {
    /// couples.id.
    let id: UUID
    /// 초대 코드.
    let inviteCode: String
    /// 파트너가 합류한 시각 (timestamptz). nil 이면 아직 혼자.
    let linkedAt: String?
    /// 디데이 시작 날짜 (`yyyy-MM-dd`, #329). nil 이면 아직 설정 안 됨.
    let ddayAnchorDate: String?
    /// 커플 공유 공동 (Us) 캘린더 색 (#392). nil 이면 내 `users.us_calendar_color` 로 fallback ([resolveUsCalendarColorID]).
    let usCalendarColor: String?

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
        case linkedAt = "linked_at"
        case ddayAnchorDate = "dday_anchor_date"
        case usCalendarColor = "us_calendar_color"
    }
}

import Foundation

/// `public.couples` row. RLS `couples_all_in_my_couple` 로 내가 속한 커플만 보인다.
/// Kotlin `CouplesRepository.CoupleFull` 이식.
///
/// 날짜 · 시각 컬럼은 DB 문자열 그대로 둔다 — `linked_at` 은 ISO 8601 (timestamptz), `dday_anchor_date` 는 `yyyy-MM-dd`.
struct Couple: Codable, Identifiable, Hashable, Sendable {
    /// 커플 id.
    let id: UUID

    /// 초대코드 (6자, 대문자 · 숫자).
    let inviteCode: String

    /// 파트너가 합류한 시각. nil 이면 아직 혼자 있는 solo 커플 (`join_couple_by_invite` 가 채운다).
    var linkedAt: String?

    /// 디데이 시작 날짜 (#329, `yyyy-MM-dd`). nil 이면 아직 설정 안 됨.
    var ddayAnchorDate: String?

    /// 커플 공유 공동 (Us) 캘린더 색 (#392). nil 이면 커플 단위로 저장된 적 없음 →
    /// ``CouplesRepository/resolveUsCalendarColorID(coupleColor:myColor:)`` 로 내 `users.us_calendar_color` 에 fallback.
    var usCalendarColor: String?

    /// 파트너와 연결됐는지 (`linked_at` 이 채워짐).
    var isLinked: Bool { linkedAt != nil }

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
        case linkedAt = "linked_at"
        case ddayAnchorDate = "dday_anchor_date"
        case usCalendarColor = "us_calendar_color"
    }
}

/// `create_my_couple()` RPC 응답 row (`TABLE(id UUID, invite_code TEXT)`). Kotlin `CouplesRepository.MyCouple` 이식.
struct MyCoupleRef: Codable, Hashable, Sendable {
    /// 커플 id.
    let id: UUID

    /// 초대코드.
    let inviteCode: String

    enum CodingKeys: String, CodingKey {
        case id
        case inviteCode = "invite_code"
    }
}

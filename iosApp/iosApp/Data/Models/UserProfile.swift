import Foundation

/// `public.users` row. `handle_new_auth_user` 트리거로 로그인 직후 껍데기가 자동 생성되므로 프로필 설정 전 유저도
/// row 는 있다 — 다만 nickname · birth_date 등은 NULL. [profileCompletedAt] 이 nil 이면 아직 온보딩 미완료.
///
/// 컬럼 이름은 `CodingKeys` 로 명시한다 (snake_case 자동 변환에 기대지 않는다).
/// 날짜 · 시각 컬럼은 DB 문자열 그대로 둔다 — `birth_date` 는 `yyyy-MM-dd`, `*_at` 은 ISO 8601 (timestamptz).
struct UserProfile: Codable, Identifiable, Hashable, Sendable {
    /// `auth.users.id` 와 같은 유저 id.
    let id: UUID

    /// 표시 닉네임. 프로필 설정 전이면 nil.
    var nickname: String?

    /// 생년월일 (`yyyy-MM-dd`).
    var birthDate: String?

    /// 프로필 사진 URL.
    var profileImageUrl: String?

    /// 캘린더 색상 id (`blue`, `pink`, ...). DB 기본값 `blue`.
    var calendarColor: String

    /// 공동 (Us) 캘린더 색상 (#245). #392 부터는 `couples.us_calendar_color` 가 원본이고 이 값은 예전 앱 호환용 fallback.
    var usCalendarColor: String?

    /// 온보딩 프로필 설정 완료 시각 (timestamptz 문자열).
    var profileCompletedAt: String?

    /// 에브리타임 시간표 공유 identifier (#306).
    var everytimeIdentifier: String?

    /// 온보딩 프로필 설정을 마쳤는지.
    var isCompleted: Bool { profileCompletedAt != nil }

    enum CodingKeys: String, CodingKey {
        case id
        case nickname
        case birthDate = "birth_date"
        case profileImageUrl = "profile_image_url"
        case calendarColor = "calendar_color"
        case usCalendarColor = "us_calendar_color"
        case profileCompletedAt = "profile_completed_at"
        case everytimeIdentifier = "everytime_identifier"
    }
}

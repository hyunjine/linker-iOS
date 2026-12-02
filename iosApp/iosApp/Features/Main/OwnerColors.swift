import SwiftUI

/// 일정 chip · 소유자 pill 의 소유자별 색. 내 · 파트너 프로필의 `calendar_color` 와 커플 공동 색에서 파생한다.
/// 프로필 로드 전에는 ``default``. Kotlin `OwnerColors.kt` 이식.
struct OwnerColors: Equatable, Sendable {
    let me: Color
    let partner: Color
    let us: Color

    /// 소유자 문자열 → 색.
    ///
    /// - Parameter ownerKind: 보는 사람 관점 `me` · `partner` · 그 외 (`us`).
    /// - Returns: 색.
    func color(for ownerKind: String) -> Color {
        switch ownerKind {
        case "me": me
        case "partner": partner
        default: us
        }
    }

    /// 소유자 태그 → 색.
    ///
    /// - Parameter owner: 소유자 태그.
    /// - Returns: 색.
    func color(for owner: DayOwner) -> Color {
        color(for: owner.rawValue)
    }

    /// 프로필 로드 전 기본 팔레트 (나 파랑 · 상대 분홍 · 공동 보라).
    static let `default` = OwnerColors(
        me: LinkerColor.calendarColor(for: "blue"),
        partner: LinkerColor.calendarColor(for: "pink"),
        us: LinkerColor.calendarPurple
    )
}

import Foundation

/// 메인 드로워 표시 옵션 (일정 · 달력 정보 5개 토글).
struct DrawerDisplayState: Hashable, Sendable {
    var showMyCalendar = true
    var showPartnerCalendar = true
    /// 공동 (Us) 일정 · 할 일. 내 · 상대방과 독립적으로 켜고 끈다.
    var showSharedCalendar = true
    var showHolidays = true
    var showSolarTerms = true
}

/// 드로워 표시 옵션을 기기에 저장한다 (UserDefaults). Kotlin `DrawerDisplayLocal.kt` 이식.
///
/// 서버 저장은 화면 이탈 시 in-flight 요청이 취소돼 유실되던 문제가 있어 (#167) 로컬 저장을 쓴다.
/// 다른 기기로 로그인하면 옵션이 따라오지 않는 건 감수 (#151). 키는 1.x 앱과 같아 업데이트 후에도 유지된다.
enum DrawerDisplayLocal {
    private static let kMy = "drawer.showMyCalendar"
    private static let kPartner = "drawer.showPartnerCalendar"
    private static let kShared = "drawer.showSharedCalendar"
    private static let kHolidays = "drawer.showHolidays"
    private static let kSolar = "drawer.showSolarTerms"

    /// 저장된 옵션. 저장 전이면 모두 켜짐.
    ///
    /// - Parameter defaults: 저장소.
    /// - Returns: 표시 옵션.
    static func load(_ defaults: UserDefaults = .standard) -> DrawerDisplayState {
        func bool(_ key: String) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
        return DrawerDisplayState(
            showMyCalendar: bool(kMy),
            showPartnerCalendar: bool(kPartner),
            showSharedCalendar: bool(kShared),
            showHolidays: bool(kHolidays),
            showSolarTerms: bool(kSolar)
        )
    }

    /// 옵션 저장.
    ///
    /// - Parameters:
    ///   - state: 저장할 옵션.
    ///   - defaults: 저장소.
    static func save(_ state: DrawerDisplayState, _ defaults: UserDefaults = .standard) {
        defaults.set(state.showMyCalendar, forKey: kMy)
        defaults.set(state.showPartnerCalendar, forKey: kPartner)
        defaults.set(state.showSharedCalendar, forKey: kShared)
        defaults.set(state.showHolidays, forKey: kHolidays)
        defaults.set(state.showSolarTerms, forKey: kSolar)
    }
}

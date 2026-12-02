import Foundation

/// 빌드 시점에 주입되는 앱 설정값.
///
/// 값의 흐름: `iosApp/Configuration/Config.xcconfig` (· gitignore 된 `Local.xcconfig` override)
/// → build setting → `Info.plist` 치환 (`LinkerSupabaseURL` 등) → 여기서 `Bundle.main` 으로 읽는다.
/// 소스에 값을 직접 쓰지 않는다. 새 설정값도 같은 경로 (xcconfig 키 → Info.plist 키 → 이 타입) 로 추가한다.
enum AppConfig {

    /// Supabase 프로젝트 URL (`https://<ref>.supabase.co`). xcconfig `SUPABASE_HOST`.
    static let supabaseURL: URL = {
        let raw = string(forInfoKey: "LinkerSupabaseURL")
        guard let url = URL(string: raw), url.host() != nil else {
            fatalError("[AppConfig] LinkerSupabaseURL 이 올바른 URL 이 아니다 — Config.xcconfig 의 SUPABASE_HOST 확인")
        }
        return url
    }()

    /// Supabase publishable key (`sb_publishable_...`). 클라이언트 공개용 — RLS 로 보호된다.
    /// xcconfig `SUPABASE_PUBLISHABLE_KEY`.
    static let supabasePublishableKey: String = string(forInfoKey: "LinkerSupabasePublishableKey")

    /// data.go.kr 특일정보 API 서비스 키. **URL 인코딩된 원본** (`%2F` 등) 이라 쿼리에 다시 인코딩하지 않고 넣는다.
    /// xcconfig `HOLIDAY_API_KEY`.
    static let holidayApiKey: String = string(forInfoKey: "LinkerHolidayApiKey")

    /// 앱 마케팅 버전 (`CFBundleShortVersionString`, xcconfig `MARKETING_VERSION`).
    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    /// Info.plist 문자열 값을 읽는다. 비었거나 치환되지 않았으면 (`$(` 가 남음) 설정 누락이라 즉시 중단.
    ///
    /// - Parameter key: Info.plist 키.
    /// - Returns: 치환이 끝난 문자열 값.
    private static func string(forInfoKey key: String) -> String {
        let value = (Bundle.main.object(forInfoDictionaryKey: key) as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !value.isEmpty, !value.contains("$(") else {
            fatalError("[AppConfig] Info.plist \(key) 가 비어 있다 — Config.xcconfig 확인")
        }
        return value
    }
}

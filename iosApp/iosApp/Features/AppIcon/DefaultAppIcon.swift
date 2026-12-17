import Foundation

/// 「기본 아이콘으로 되돌리기」 (#597 · #604) 가 올리는 기본 앱 아이콘.
///
/// 앱은 라이트 아이콘 한 장만 쓴다 — AppIcon (라이트 · 다크 · 틴트) · AppLogo 5경로가 모두 같은 이미지다.
/// 그래서 되돌리기는 이 PNG 를 일반 업로드와 똑같이 올린다. 서버가 바이트를 그대로 blob 으로 만드니, 이미 기본
/// 아이콘이면 git blob 이 같아 409 `icon_unchanged` 가 온다.
///
/// 파일은 에셋 카탈로그가 아닌 **번들 리소스 원본** (`Resources/DefaultAppIcon.png`) 이다. 에셋 카탈로그는 PNG 를
/// 다시 압축해 바이트가 달라진다. 디자인을 바꿀 땐 `scripts/set-default-icon.sh` 로 5경로와 이 파일을 함께 바꾼다.
enum DefaultAppIcon {

    /// 번들 리소스 이름 (확장자 제외).
    static let resourceName = "DefaultAppIcon"

    /// 번들 리소스 확장자.
    static let resourceExtension = "png"

    /// 번들 안 기본 아이콘 PNG 의 바이트를 그대로 읽는다 (변환 · 재인코딩 없음).
    ///
    /// - Parameter bundle: 리소스를 찾을 번들. 기본은 앱 번들.
    /// - Returns: PNG 바이트. 번들에 파일이 없거나 읽지 못하면 nil.
    static func pngData(in bundle: Bundle = .main) -> Data? {
        guard let url = bundle.url(forResource: resourceName, withExtension: resourceExtension) else { return nil }
        return try? Data(contentsOf: url)
    }
}

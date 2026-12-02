import Foundation
import Supabase
import UIKit

/// 프로필 화면 공용 변환 (Kotlin `ProfileRoutes.kt` · `App.kt` helpers 이식).
enum ProfileFormatting {

    /// 생년월일 기본값 (프로필 설정 진입 · 파싱 실패 시) — 2000-01-01.
    static var defaultBirthDate: Date { date(year: 2000, month: 1, day: 1) }

    /// 생년월일 선택 하한 — 1900-01-01.
    static var minBirthDate: Date { date(year: 1900, month: 1, day: 1) }

    /// 날짜 계산에 쓰는 달력 (그레고리력 · 기기 시간대).
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    /// DB `yyyy-MM-dd` → 그 날 0시 (기기 시간대). 형식이 틀리면 nil.
    ///
    /// - Parameter iso: `yyyy-MM-dd` 문자열.
    /// - Returns: 날짜.
    static func date(fromISO iso: String?) -> Date? {
        guard let parts = iso?.split(separator: "-").compactMap({ Int($0) }), parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    /// 날짜 → DB `yyyy-MM-dd`.
    ///
    /// - Parameter date: 날짜.
    /// - Returns: `yyyy-MM-dd` 문자열.
    static func isoString(from date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    /// 날짜 → 프로필 화면 표시 `yyyy. MM. dd.`.
    ///
    /// - Parameter date: 날짜.
    /// - Returns: 표시 문자열.
    static func displayString(from date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d. %02d. %02d.", c.year ?? 2000, c.month ?? 1, c.day ?? 1)
    }

    /// DB `yyyy-MM-dd` → 파트너 카드 · 드로어 핸들 표시 `yyyy.MM.dd`. 형식이 틀리면 빈 문자열.
    ///
    /// - Parameter iso: `yyyy-MM-dd` 문자열.
    /// - Returns: 표시 문자열.
    static func handleString(fromISO iso: String?) -> String {
        guard let iso, iso.count >= 10 else { return "" }
        let chars = Array(iso)
        return "\(String(chars[0..<4])).\(String(chars[5..<7])).\(String(chars[8..<10]))"
    }

    /// 프로필 사진 URL 문자열 → https URL. Kakao CDN 등이 `http://` 로 내려주면 ATS 가 막으므로 https 로 바꾼다.
    ///
    /// - Parameter raw: DB · metadata 의 URL 문자열.
    /// - Returns: 표시용 URL. 비었거나 잘못되면 nil.
    static func secureImageURL(_ raw: String?) -> URL? {
        guard let raw, !raw.isEmpty else { return nil }
        let secured = raw.hasPrefix("http://") ? "https://" + raw.dropFirst("http://".count) : raw
        return URL(string: secured)
    }

    /// 지정 연 · 월 · 일의 0시.
    private static func date(year: Int, month: Int, day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? .now
    }
}

/// 소셜 provider 가 채운 `user_metadata` 에서 뽑은 프로필 설정 초기값. Kotlin `ProfileDefaults` 이식.
struct ProfileDefaults: Equatable, Sendable {
    /// 닉네임 초기값 (`full_name` → `name` 순). 없으면 빈 문자열.
    let nickname: String
    /// 기본 아바타 URL (`avatar_url`, Google 프로필 사진 등). 원본 문자열 그대로 (저장도 이 값).
    let avatarURL: String?

    /// - Parameter user: 현재 로그인 유저. nil 이면 빈 값.
    init(user: User?) {
        let meta = user?.userMetadata ?? [:]
        nickname = meta["full_name"]?.stringValue ?? meta["name"]?.stringValue ?? ""
        avatarURL = meta["avatar_url"]?.stringValue
    }
}

/// 아바타 업로드용 JPEG 인코딩. Kotlin `encodeAvatarJpeg` 이식 (#139) — 긴 변 512px · 품질 85.
enum AvatarImageEncoder {

    /// 아바타는 44 ~ 100pt 로만 렌더해서 긴 변 512px 이면 충분하다.
    static let maxDimension: CGFloat = 512

    /// JPEG 품질. 알파가 필요 없고 파일 크기가 관건이라 0.85 고정.
    static let quality: CGFloat = 0.85

    /// 긴 변을 [maxDimension] 이하로 줄여 JPEG 로 인코딩한다. 이미 작으면 크기는 그대로.
    ///
    /// - Parameter image: 원본 이미지.
    /// - Returns: JPEG 데이터. 인코딩 실패 시 nil.
    static func jpeg(from image: UIImage) -> Data? {
        let size = image.size
        let longest = max(size.width, size.height)
        let scale = longest > maxDimension ? maxDimension / longest : 1
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}

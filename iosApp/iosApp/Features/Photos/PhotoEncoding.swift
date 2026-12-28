import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// 사진첩 인코딩 규격 (Kotlin `PhotoSpec` · `ImageEncode.kt`). 버킷 정책 (`image/jpeg` 만 · 5MB) 과 맞춰 둔다.
enum PhotoSpec {
    /// 원본 긴 변 최대 px.
    static let originalMaxDimension = 2048
    /// 썸네일 긴 변 최대 px (사진첩 3열 그리드).
    static let thumbMaxDimension = 400
    /// JPEG 품질. 알파가 필요 없고 파일 크기가 관건이라 85 로 고정.
    static let jpegQuality: CGFloat = 0.85
}

/// 고른 사진을 업로드 규격으로 인코딩한 결과.
struct PreparedPhoto: Sendable {
    /// 원본 JPEG (긴 변 ≤ 2048px).
    let original: Data
    /// 썸네일 JPEG (긴 변 ≤ 400px).
    let thumbnail: Data
    /// 원본 EXIF 의 촬영 시각 (#539). 메타데이터가 없으면 (스크린샷 · 편집본 등) nil.
    let takenAt: PhotoTakenAt?
    /// 원본 EXIF 의 촬영 위치 (#613). 없으면 nil.
    let coordinate: PhotoCoordinate?

    /// 날짜 확인 시트 미리보기용 이미지 (한 장 고를 때).
    var previewImage: UIImage? { UIImage(data: original) }
    /// 날짜 확인 시트 썸네일 줄용 이미지 (여러 장 고를 때).
    var thumbnailImage: UIImage? { UIImage(data: thumbnail) }
}

/// 사진첩 업로드용 JPEG 인코더 (Kotlin `encodePhotoJpeg` · `encodePhotoThumbJpeg`).
enum PhotoEncoder {
    /// 사진 라이브러리에서 받은 원본 바이트 (HEIC · JPEG · PNG …) 를 원본 · 썸네일 JPEG 로 인코딩하고, 원본 EXIF 의
    /// 촬영 시각 · 위치를 함께 읽는다 (업로드 JPEG 에는 메타데이터를 옮기지 않는다).
    ///
    /// ImageIO 썸네일 API 로 디코딩과 다운스케일을 한 번에 해 큰 원본을 통째로 메모리에 펼치지 않는다.
    /// `kCGImageSourceCreateThumbnailWithTransform` 으로 EXIF `Orientation` 을 픽셀에 베이크한다 — 세로로 찍은
    /// 사진이 눕지 않게 (Kotlin `normalizedOrientationBytes` 와 같은 목적). 이미 작은 사진은 키우지 않는다.
    ///
    /// - Parameter data: 원본 이미지 바이트.
    /// - Returns: 인코딩 결과. 디코딩 · 인코딩에 실패하면 nil.
    static func prepare(_ data: Data) -> PreparedPhoto? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let original = jpeg(from: source, maxDimension: PhotoSpec.originalMaxDimension),
              let thumbnail = jpeg(from: source, maxDimension: PhotoSpec.thumbMaxDimension)
        else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        return PreparedPhoto(
            original: original,
            thumbnail: thumbnail,
            takenAt: PhotoExif.takenAt(from: properties),
            coordinate: PhotoExif.coordinate(from: properties)
        )
    }

    /// 「우리 사진」 위젯 (#339, #561) 용으로 작게 다시 인코딩한다 — 긴 변 ``WidgetPhotoPool/maxPixelSize`` ·
    /// 품질 ``WidgetPhotoPool/jpegQuality``. 위젯 extension 메모리 한도 (~30MB) 안에서 디코딩되도록 줄인다.
    ///
    /// - Parameter data: 사진첩 원본 JPEG 바이트.
    /// - Returns: 위젯용 JPEG. 실패하면 nil.
    static func widgetJPEG(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return jpeg(from: source, maxDimension: WidgetPhotoPool.maxPixelSize, quality: WidgetPhotoPool.jpegQuality)
    }

    /// 긴 변을 `maxDimension` 이하로 맞추고 (방향 적용) JPEG 로 인코딩한다.
    ///
    /// - Parameters:
    ///   - source: 디코딩할 이미지 소스.
    ///   - maxDimension: 긴 변 최대 px.
    ///   - quality: JPEG 품질 (0~1).
    /// - Returns: JPEG 바이트. 실패하면 nil.
    private static func jpeg(from source: CGImageSource, maxDimension: Int, quality: CGFloat = PhotoSpec.jpegQuality) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        // 메타데이터 (EXIF · GPS) 는 옮기지 않는다 — 방향은 이미 픽셀에 반영됐다.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

/// 원본 메타데이터에서 촬영 시각 (#539) · 위치 (#613) 읽기.
enum PhotoExif {
    /// EXIF `DateTimeOriginal` → `DateTimeDigitized` → TIFF `DateTime` 순으로 찾는다.
    ///
    /// EXIF 시각은 시간대 없는 "찍은 곳의 벽시계" 값이다. 짝이 되는 오프셋 태그 (`OffsetTimeOriginal` 등) 가 있으면 그것으로,
    /// 없으면 기기 시간대로 해석한다. 어느 쪽이든 ``PhotoTakenAt/day`` 는 EXIF 에 적힌 날짜 그대로다.
    ///
    /// - Parameters:
    ///   - properties: `CGImageSourceCopyPropertiesAtIndex` 결과.
    ///   - timeZone: 오프셋 태그가 없을 때의 해석 시간대. 기본은 기기 시간대.
    /// - Returns: 촬영 시각. 없거나 형식이 깨졌으면 nil.
    static func takenAt(from properties: [CFString: Any]?, timeZone: TimeZone = .current) -> PhotoTakenAt? {
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties?[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let candidates: [(time: Any?, offset: Any?)] = [
            (exif?[kCGImagePropertyExifDateTimeOriginal], exif?[kCGImagePropertyExifOffsetTimeOriginal]),
            (exif?[kCGImagePropertyExifDateTimeDigitized], exif?[kCGImagePropertyExifOffsetTimeDigitized]),
            (tiff?[kCGImagePropertyTIFFDateTime], exif?[kCGImagePropertyExifOffsetTime]),
        ]
        for candidate in candidates {
            guard let raw = candidate.time as? String, let local = parse(raw, timeZone: timeZone) else { continue }
            let offset = (candidate.offset as? String).flatMap(parseOffset) ?? timeZone.secondsFromGMT(for: local) / 60
            guard let zone = TimeZone(secondsFromGMT: offset * 60), let date = parse(raw, timeZone: zone) else { continue }
            return PhotoTakenAt(date: date, utcOffsetMinutes: offset)
        }
        return nil
    }

    /// EXIF GPS 위도 · 경도 (#613). ImageIO 는 부호 없는 값과 N/S · E/W 를 따로 준다.
    ///
    /// - Parameter properties: `CGImageSourceCopyPropertiesAtIndex` 결과.
    /// - Returns: 촬영 위치. 없거나 범위를 벗어나면 nil.
    static func coordinate(from properties: [CFString: Any]?) -> PhotoCoordinate? {
        guard let gps = properties?[kCGImagePropertyGPSDictionary] as? [CFString: Any],
              let latitude = gps[kCGImagePropertyGPSLatitude] as? Double,
              let longitude = gps[kCGImagePropertyGPSLongitude] as? Double
        else { return nil }
        let south = (gps[kCGImagePropertyGPSLatitudeRef] as? String)?.uppercased() == "S"
        let west = (gps[kCGImagePropertyGPSLongitudeRef] as? String)?.uppercased() == "W"
        return PhotoCoordinate(
            latitude: south ? -abs(latitude) : latitude,
            longitude: west ? -abs(longitude) : longitude
        )
    }

    /// EXIF 날짜 문자열 (`yyyy:MM:dd HH:mm:ss`) 파싱. `0000:00:00 00:00:00` 같은 빈 값은 nil.
    ///
    /// - Parameters:
    ///   - raw: EXIF 날짜 문자열.
    ///   - timeZone: 해석 시간대.
    /// - Returns: 시각. 형식이 다르면 nil.
    static func parse(_ raw: String, timeZone: TimeZone) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// EXIF 오프셋 문자열 (`+09:00` · `-04:00` · `Z`) → 분.
    ///
    /// - Parameter raw: 오프셋 문자열.
    /// - Returns: UTC 오프셋 (분). 형식이 다르거나 ±14시간을 넘으면 nil.
    static func parseOffset(_ raw: String) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "Z" { return 0 }
        guard let match = text.wholeMatch(of: /([+-])(\d{2}):(\d{2})/),
              let hours = Int(match.2), let minutes = Int(match.3), minutes < 60
        else { return nil }
        let total = hours * 60 + minutes
        guard total <= 14 * 60 else { return nil }
        return match.1 == "-" ? -total : total
    }
}

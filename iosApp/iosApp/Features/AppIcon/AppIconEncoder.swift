import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// 앱 아이콘 업로드 규격 (#588). Edge Function `upload-app-icon` 의 검사 (`icon.ts`) 와 맞춰 둔다.
enum AppIconSpec {
    /// 한 변 px. iOS 앱 아이콘 원본 규격.
    static let size = 1024
    /// 업로드 최대 바이트 (5MB).
    static let maxUploadBytes = 5 * 1024 * 1024
    /// 디코딩할 때 긴 변 최대 px. 큰 원본을 통째로 펼치지 않으려고 줄여서 읽는다 (크롭 뒤 1024 이상 남도록 넉넉히).
    static let decodeMaxDimension = 4096
}

/// 고른 사진을 앱 아이콘 업로드 규격 PNG 로 바꾼다 (#588).
///
/// 서버가 받는 PNG 는 1024×1024 · 8bit RGB (color type 2, 알파 없음) 뿐이라, 업로드 전에 여기서 맞춘다.
///   1. ImageIO 로 디코딩 (EXIF 방향 반영, 긴 변 ``AppIconSpec/decodeMaxDimension`` 이하)
///   2. 가운데 기준 정사각 크롭
///   3. 흰 배경을 깐 불투명 (`noneSkipLast`) 8bit sRGB 컨텍스트에 1024×1024 로 그림 — 투명한 부분은 흰색
///   4. PNG 인코딩 (알파 채널 없이 RGB 로 기록된다)
enum AppIconEncoder {

    /// 원본 이미지 바이트 (HEIC · JPEG · PNG …) → 업로드용 PNG.
    ///
    /// - Parameter data: 사진 라이브러리에서 받은 원본 바이트.
    /// - Returns: 1024×1024 불투명 PNG. 디코딩 · 인코딩에 실패하면 nil.
    static func prepare(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: AppIconSpec.decodeMaxDimension,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return png(from: image)
    }

    /// 디코딩된 이미지 → 가운데 정사각 크롭 → 1024 불투명 PNG.
    ///
    /// - Parameter image: 방향이 이미 반영된 이미지.
    /// - Returns: 업로드용 PNG. 실패하면 nil.
    static func png(from image: CGImage) -> Data? {
        let crop = centerSquare(width: image.width, height: image.height)
        guard let cropped = image.cropping(to: crop), let opaque = renderOpaque(cropped) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, opaque, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// 가운데를 기준으로 한 가장 큰 정사각형.
    ///
    /// - Parameters:
    ///   - width: 원본 가로 px.
    ///   - height: 원본 세로 px.
    /// - Returns: 크롭 영역 (px).
    static func centerSquare(width: Int, height: Int) -> CGRect {
        let side = min(width, height)
        return CGRect(x: (width - side) / 2, y: (height - side) / 2, width: side, height: side)
    }

    /// 흰 배경 위에 1024×1024 로 그린 불투명 이미지. 알파 채널이 없는 8bit sRGB 비트맵이다.
    ///
    /// - Parameter image: 정사각으로 자른 이미지.
    /// - Returns: 불투명 이미지. 컨텍스트를 못 만들면 nil.
    private static func renderOpaque(_ image: CGImage) -> CGImage? {
        let side = AppIconSpec.size
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: side,
                  height: side,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: space,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              )
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        // 투명한 원본은 흰색으로 채운다 (iOS 는 투명 아이콘을 검게 칠하거나 거부한다).
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        return context.makeImage()
    }
}

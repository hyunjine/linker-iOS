import CoreGraphics
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Linker

/// 앱 아이콘 업로드 변환 (#588) — 서버 (`upload-app-icon/icon.ts`) 검사를 통과하는 PNG 인지.
struct AppIconEncoderTests {

    /// 가로 · 세로 · 알파를 지정한 PNG 원본. 왼쪽 절반 빨강, 오른쪽 절반 파랑 (투명 원본이면 반투명).
    ///
    /// - Parameters:
    ///   - width: 가로 px.
    ///   - height: 세로 px.
    ///   - transparent: true 면 알파 채널이 있고 전체가 반투명.
    private func sourcePNG(width: Int, height: Int, transparent: Bool = false) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !transparent
        let image = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            if transparent {
                UIColor.red.withAlphaComponent(0.3).setFill()
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            } else {
                UIColor.red.setFill()
                context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
                UIColor.blue.setFill()
                context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
            }
        }
        return image.pngData()!
    }

    /// PNG IHDR 값 · 청크 타입 목록.
    private struct PNGHeader {
        let width: UInt32
        let height: UInt32
        let bitDepth: UInt8
        let colorType: UInt8
        let chunks: [String]
    }

    /// 서버와 같은 방식으로 PNG 헤더 · 청크를 읽는다.
    ///
    /// - Parameter data: PNG 바이트.
    /// - Returns: 헤더. PNG 가 아니면 nil.
    private func parsePNG(_ data: Data) -> PNGHeader? {
        let bytes = [UInt8](data)
        guard bytes.count > 33, bytes[0..<8] == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] else { return nil }
        func u32(_ i: Int) -> UInt32 {
            UInt32(bytes[i]) << 24 | UInt32(bytes[i + 1]) << 16 | UInt32(bytes[i + 2]) << 8 | UInt32(bytes[i + 3])
        }
        var chunks: [String] = []
        var offset = 8
        while offset + 12 <= bytes.count {
            let length = Int(u32(offset))
            chunks.append(String(bytes: bytes[(offset + 4)..<(offset + 8)], encoding: .ascii) ?? "?")
            offset += 12 + length
        }
        return PNGHeader(width: u32(16), height: u32(20), bitDepth: bytes[24], colorType: bytes[25], chunks: chunks)
    }

    /// 변환 결과 PNG 의 한 픽셀 색 (RGBA 8bit).
    private func pixel(_ data: Data, x: Int, y: Int) -> [UInt8] {
        let source = CGImageSourceCreateWithData(data as CFData, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        var buffer = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &buffer, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return buffer
    }

    @Test func outputsOpaque1024RGBPNG() throws {
        let png = try #require(AppIconEncoder.prepare(sourcePNG(width: 300, height: 300)))
        let header = try #require(parsePNG(png))
        #expect(header.width == 1024)
        #expect(header.height == 1024)
        #expect(header.bitDepth == 8)
        #expect(header.colorType == 2) // RGB, 알파 채널 없음
        #expect(!header.chunks.contains("tRNS"))
        #expect(header.chunks.last == "IEND")
        #expect(png.count <= AppIconSpec.maxUploadBytes)
    }

    @Test func cropsLandscapeToCenterSquare() throws {
        // 가로 400 · 세로 200: 가운데 200×200 (x 100~300) 만 남아 왼쪽 반 빨강 · 오른쪽 반 파랑.
        let png = try #require(AppIconEncoder.prepare(sourcePNG(width: 400, height: 200)))
        let header = try #require(parsePNG(png))
        #expect(header.width == 1024 && header.height == 1024)
        let left = pixel(png, x: 100, y: 512)
        let right = pixel(png, x: 924, y: 512)
        #expect(left[0] > 200 && left[2] < 60)
        #expect(right[2] > 200 && right[0] < 60)
    }

    @Test func flattensTransparencyOntoWhite() throws {
        let png = try #require(AppIconEncoder.prepare(sourcePNG(width: 64, height: 64, transparent: true)))
        let header = try #require(parsePNG(png))
        #expect(header.colorType == 2)
        let color = pixel(png, x: 512, y: 512)
        // 흰 배경 위 30% 빨강 → 연한 분홍 (R 높음, G · B 도 밝음), 알파 255.
        #expect(color[3] == 255)
        #expect(color[0] > 240 && color[1] > 150 && color[2] > 150)
    }

    @Test func centerSquareMath() {
        #expect(AppIconEncoder.centerSquare(width: 400, height: 200) == CGRect(x: 100, y: 0, width: 200, height: 200))
        #expect(AppIconEncoder.centerSquare(width: 300, height: 900) == CGRect(x: 0, y: 300, width: 300, height: 300))
        #expect(AppIconEncoder.centerSquare(width: 512, height: 512) == CGRect(x: 0, y: 0, width: 512, height: 512))
    }

    @Test func rejectsNonImageData() {
        #expect(AppIconEncoder.prepare(Data("not an image".utf8)) == nil)
    }

    @Test func serverErrorBodyBecomesMessage() {
        let body = Data(#"{"error":"cooldown","message":"아이콘은 30분에 한 번만 바꿀 수 있어요."}"#.utf8)
        let error = AppIconRepository.uploadError(status: 429, body: body)
        #expect(error.code == "cooldown")
        #expect(error.message == "아이콘은 30분에 한 번만 바꿀 수 있어요.")

        let gateway = AppIconRepository.uploadError(status: 404, body: Data(#"{"code":"NOT_FOUND","message":"Requested function was not found"}"#.utf8))
        #expect(gateway.code == nil)
        #expect(gateway.message.contains("서버에 준비되지 않았어요"))
    }
}

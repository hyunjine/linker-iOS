import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Linker

/// 사진 여러 장 추가 (#539) — EXIF 촬영일 · 사진별 날짜 · 문구.
struct PhotoBatchTests {

    private let seoul = TimeZone(identifier: "Asia/Seoul")!

    /// EXIF 를 붙인 단색 JPEG.
    private func jpeg(exifDate: String?, offset: String? = nil, gps: [CFString: Any]? = nil) -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        }
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)!
        var properties: [CFString: Any] = [:]
        if let exifDate {
            var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: exifDate]
            exif[kCGImagePropertyExifOffsetTimeOriginal] = offset
            properties[kCGImagePropertyExifDictionary] = exif
        }
        properties[kCGImagePropertyGPSDictionary] = gps
        CGImageDestinationAddImage(destination, image.cgImage!, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    /// 시트에 올라온 사진. `exifDate` 가 nil 이면 찍은 날짜가 없는 사진.
    private func photo(_ exifDate: String? = nil, located: Bool = false) -> PendingPhoto {
        PendingPhoto(photo: PreparedPhoto(
            original: Data(),
            thumbnail: Data(),
            takenAt: exifDate.flatMap { takenAt($0) },
            coordinate: located ? PhotoCoordinate(latitude: 37.5, longitude: 127) : nil
        ))
    }

    private func takenAt(_ exifDate: String, offset: String? = nil) -> PhotoTakenAt? {
        var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: exifDate]
        exif[kCGImagePropertyExifOffsetTimeOriginal] = offset
        return PhotoExif.takenAt(from: [kCGImagePropertyExifDictionary: exif], timeZone: seoul)
    }

    // MARK: - EXIF

    @Test func parsesExifDateAsWallClock() {
        let date = PhotoExif.parse("2026:10:03 23:40:00", timeZone: seoul)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = seoul
        let parts = date.map { calendar.dateComponents([.year, .month, .day, .hour], from: $0) }
        #expect(parts?.year == 2026)
        #expect(parts?.month == 10)
        #expect(parts?.day == 3)
        #expect(parts?.hour == 23)
    }

    @Test func rejectsEmptyOrBrokenExifDate() {
        #expect(PhotoExif.parse("0000:00:00 00:00:00", timeZone: seoul) == nil)
        #expect(PhotoExif.parse("2026-10-03", timeZone: seoul) == nil)
        #expect(PhotoExif.parse("", timeZone: seoul) == nil)
    }

    @Test func fallsBackToTiffDateTime() {
        let properties: [CFString: Any] = [
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFDateTime: "2025:01:02 03:04:05"],
        ]
        #expect(PhotoExif.takenAt(from: properties, timeZone: seoul) != nil)
        #expect(PhotoExif.takenAt(from: [:], timeZone: seoul) == nil)
        #expect(PhotoExif.takenAt(from: nil, timeZone: seoul) == nil)
    }

    @Test func encoderReadsExifTakenDate() throws {
        let withExif = try #require(PhotoEncoder.prepare(jpeg(exifDate: "2026:11:21 09:05:00")))
        #expect(withExif.takenAt?.day == "2026-11-21")
        let withoutExif = try #require(PhotoEncoder.prepare(jpeg(exifDate: nil)))
        #expect(withoutExif.takenAt == nil)
    }

    @Test func usesExifOffsetAndKeepsWallClock() throws {
        let taken = try #require(takenAt("2026:10:24 21:10:00", offset: "-04:00"))
        #expect(taken.utcOffsetMinutes == -240)
        #expect(taken.date.ISO8601Format() == "2026-10-25T01:10:00Z")
        // 기기 시간대 (서울) 로는 다음 날이지만 촬영지 날짜 · 시각을 유지한다.
        #expect(taken.day == "2026-10-24")
        #expect(taken.time == "오후 9:10")
    }

    @Test func fallsBackToDeviceTimeZoneWithoutValidOffset() throws {
        for offset in [nil, "   :  ", "+99:00"] {
            let taken = try #require(takenAt("2026:11:03 15:24:10", offset: offset))
            #expect(taken.utcOffsetMinutes == 540)
            #expect(taken.date.ISO8601Format() == "2026-11-03T06:24:10Z")
        }
    }

    @Test func parsesOffsets() {
        #expect(PhotoExif.parseOffset("+09:00") == 540)
        #expect(PhotoExif.parseOffset("-03:30") == -210)
        #expect(PhotoExif.parseOffset("Z") == 0)
        #expect(PhotoExif.parseOffset("+14:00") == 840)
        #expect(PhotoExif.parseOffset("+14:30") == nil)
        #expect(PhotoExif.parseOffset("0900") == nil)
    }

    @Test func takenTimeLabels() throws {
        #expect(takenAt("2026:11:03 00:05:00")?.time == "오전 12:05")
        #expect(takenAt("2026:11:03 12:00:00")?.time == "오후 12:00")
        #expect(takenAt("2026:11:03 15:24:10")?.time == "오후 3:24")
    }

    // MARK: - 위치 (#613)

    @Test func readsGpsWithHemisphere() {
        let gps: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 33.8568, kCGImagePropertyGPSLatitudeRef: "S",
            kCGImagePropertyGPSLongitude: 151.2153, kCGImagePropertyGPSLongitudeRef: "E",
        ]
        #expect(PhotoExif.coordinate(from: [kCGImagePropertyGPSDictionary: gps]) == PhotoCoordinate(latitude: -33.8568, longitude: 151.2153))
    }

    @Test func rejectsMissingOrInvalidGps() {
        #expect(PhotoExif.coordinate(from: nil) == nil)
        #expect(PhotoExif.coordinate(from: [kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 37.5]]) == nil)
        #expect(PhotoCoordinate(latitude: 0, longitude: 0) == nil)
        #expect(PhotoCoordinate(latitude: 91, longitude: 0) == nil)
        #expect(PhotoCoordinate(latitude: .nan, longitude: 10) == nil)
        #expect(PhotoCoordinate(latitude: 0, longitude: 10) != nil)
    }

    /// 위치 · 시각은 읽되, 서버에 올리는 JPEG 에는 GPS · 촬영 시각이 남지 않는다.
    @Test func encoderReadsLocationButStripsMetadata() throws {
        let gps: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 40.758, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 73.9855, kCGImagePropertyGPSLongitudeRef: "W",
        ]
        let prepared = try #require(PhotoEncoder.prepare(jpeg(exifDate: "2026:10:24 21:10:00", offset: "-04:00", gps: gps)))
        let coordinate = try #require(prepared.coordinate)
        #expect(abs(coordinate.latitude - 40.758) < 0.0001)
        #expect(abs(coordinate.longitude + 73.9855) < 0.0001)
        #expect(prepared.takenAt?.utcOffsetMinutes == -240)
        for data in [prepared.original, prepared.thumbnail] {
            let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            #expect(properties?[kCGImagePropertyGPSDictionary] == nil)
            #expect(PhotoExif.takenAt(from: properties) == nil)
        }
    }

    // MARK: - 날짜

    @Test func pickedDateAppliesOnlyToUndatedPhotos() {
        let picked = PhotoExif.parse("2026:12:28 14:20:00", timeZone: .current)!
        #expect(PhotoBatch.takenOn(photo("2026:10:03 23:59:00").photo, undatedDate: picked) == "2026-10-03")
        #expect(PhotoBatch.takenOn(photo().photo, undatedDate: picked) == "2026-12-28")
        #expect(PhotoBatch.undatedCount([photo("2026:10:03 14:20:00"), photo(), photo()]) == 2)
    }

    @Test func sheetNotes() {
        let dated = "2026:11:03 15:24:10"
        #expect(PhotoBatch.notes(for: [photo(dated, located: true)])
            == ["사진에 저장된 찍은 날짜로 올라가요.", "위치가 함께 저장되어 지도에 표시돼요."])
        #expect(PhotoBatch.notes(for: [photo()]) == ["찍은 날짜가 없는 사진이에요. 날짜를 골라 주세요."])
        #expect(PhotoBatch.notes(for: [photo(dated, located: true), photo()])
            == ["나머지 사진은 찍은 날짜로 올라가요.", "위치가 있는 사진은 지도에 표시돼요."])
        #expect(PhotoBatch.notes(for: [photo(dated), photo(dated)]) == ["사진마다 찍은 날짜로 올라가요."])
        #expect(PhotoBatch.notes(for: [photo(), photo()]) == ["찍은 날짜가 없는 사진이에요. 날짜를 골라 주세요."])
    }

    // MARK: - 문구

    @Test func failureMessages() {
        #expect(PhotoBatch.failureMessage(attempted: 1, failed: 1) == "사진을 올리지 못했어요. 다시 시도해 주세요.")
        #expect(PhotoBatch.failureMessage(attempted: 5, failed: 2) == "5장 중 2장을 올리지 못했어요.")
        #expect(PhotoBatch.failureMessage(attempted: 3, failed: 3) == "사진 3장을 모두 올리지 못했어요.")
    }

    @Test func buttonTitles() {
        #expect(PhotoBatch.buttonTitle(count: 1, progress: nil, failed: false) == "사진첩에 올리기")
        #expect(PhotoBatch.buttonTitle(count: 4, progress: nil, failed: false) == "사진 4장 올리기")
        #expect(PhotoBatch.buttonTitle(count: 1, progress: PhotoUploadProgress(done: 0, total: 1), failed: false) == "올리는 중…")
        #expect(PhotoBatch.buttonTitle(count: 4, progress: PhotoUploadProgress(done: 1, total: 4), failed: false) == "올리는 중… 2/4")
        #expect(PhotoBatch.buttonTitle(count: 1, progress: nil, failed: true) == "다시 시도")
        #expect(PhotoBatch.buttonTitle(count: 2, progress: nil, failed: true) == "실패한 2장 다시 시도")
    }

    @Test func progressLabelNeverExceedsTotal() {
        #expect(PhotoUploadProgress(done: 0, total: 3).label == "1/3")
        #expect(PhotoUploadProgress(done: 3, total: 3).label == "3/3")
    }
}

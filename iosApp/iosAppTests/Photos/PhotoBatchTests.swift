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
    private func jpeg(exifDate: String?) -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        }
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)!
        var properties: [CFString: Any] = [:]
        if let exifDate {
            properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: exifDate]
        }
        CGImageDestinationAddImage(destination, image.cgImage!, properties as CFDictionary)
        CGImageDestinationFinalize(destination)
        return output as Data
    }

    private func photo(takenAt: Date? = nil) -> PendingPhoto {
        PendingPhoto(photo: PreparedPhoto(original: Data(), thumbnail: Data(), takenAt: takenAt))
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
        #expect(PhotoExif.takenDate(from: properties, timeZone: seoul) != nil)
        #expect(PhotoExif.takenDate(from: [:], timeZone: seoul) == nil)
        #expect(PhotoExif.takenDate(from: nil, timeZone: seoul) == nil)
    }

    @Test func encoderReadsExifTakenDate() throws {
        let withExif = try #require(PhotoEncoder.prepare(jpeg(exifDate: "2026:11:21 09:05:00")))
        #expect(withExif.takenAt.map(PhotoDate.iso) == "2026-11-21")
        let withoutExif = try #require(PhotoEncoder.prepare(jpeg(exifDate: nil)))
        #expect(withoutExif.takenAt == nil)
    }

    // MARK: - 날짜

    @Test func defaultDateIsExifDayOrToday() {
        let today = PhotoDate.today
        let taken = PhotoExif.parse("2026:10:03 14:20:00", timeZone: .current)!
        #expect(PhotoDate.iso(photo(takenAt: taken).defaultDate(today: today)) == "2026-10-03")
        #expect(photo().defaultDate(today: today) == today)
    }

    @Test func takenOnUsesIndividualDatesUnlessShared() {
        let today = PhotoExif.parse("2026:12:08 00:00:00", timeZone: .current)!
        let exif = photo(takenAt: PhotoExif.parse("2026:10:03 14:20:00", timeZone: .current))
        let noExif = photo()
        let edited = photo()
        let editedDate = PhotoExif.parse("2026:01:01 00:00:00", timeZone: .current)!

        let individual = PhotoBatch.takenOn(
            for: [exif, noExif, edited],
            individual: [edited.id: editedDate],
            shared: nil,
            today: today
        )
        #expect(individual[exif.id] == "2026-10-03")
        #expect(individual[noExif.id] == "2026-12-08")
        #expect(individual[edited.id] == "2026-01-01")

        let shared = PhotoBatch.takenOn(for: [exif, noExif], individual: [:], shared: editedDate, today: today)
        #expect(shared[exif.id] == "2026-01-01")
        #expect(shared[noExif.id] == "2026-01-01")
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

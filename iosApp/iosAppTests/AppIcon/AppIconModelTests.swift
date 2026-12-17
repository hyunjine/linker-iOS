import Foundation
import Testing
import UIKit
@testable import Linker

/// 앱 아이콘 변경 화면 모델 — 사진 / 기본 아이콘 (#597 · #604) 선택 전환과 업로드.
@MainActor
struct AppIconModelTests {

    /// 올린 PNG 를 기록하고 정해 둔 결과를 돌려주는 가짜 Repository.
    private final class FakeRepository: AppIconUploading, @unchecked Sendable {
        /// ``upload(png:)`` 로 받은 바이트 (호출 순서대로).
        private(set) var uploads: [Data] = []
        /// 돌려줄 실패. nil 이면 성공.
        var error: Error?

        func upload(png: Data) async throws -> AppIconRepository.UploadResult {
            uploads.append(png)
            if let error { throw error }
            return AppIconRepository.UploadResult(pullRequestNumber: 10, pullRequestUrl: "https://example.com/10")
        }
    }

    /// 변환 가능한 작은 불투명 PNG 원본.
    private func samplePhoto() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        }.pngData()!
    }

    /// 앱 번들에 들어간 기본 아이콘 PNG.
    private func bundledDefault() throws -> Data {
        try #require(DefaultAppIcon.pngData())
    }

    @Test func initiallyNothingSelected() {
        let model = AppIconModel(repository: FakeRepository())
        #expect(model.selection == nil)
        #expect(!model.canUpload)
        #expect(model.canSelectDefault)
    }

    /// 번들의 기본 아이콘은 저장소 원본 (`Resources/DefaultAppIcon.png`) 과 바이트가 같아야 한다 —
    /// 빌드가 PNG 를 다시 압축하면 서버에서 다른 blob 이 돼 「이미 기본 아이콘」 을 알아보지 못한다.
    @Test func bundledDefaultMatchesSourceFile() throws {
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // AppIcon
            .deletingLastPathComponent() // iosAppTests
            .deletingLastPathComponent() // iosApp
            .appending(path: "iosApp/Resources/DefaultAppIcon.png")
        let sourceBytes = try Data(contentsOf: source)
        #expect(try bundledDefault() == sourceBytes)
    }

    /// 기본 아이콘도 서버 규격 (1024×1024 · 8bit RGB, 알파 없음) 을 지킨다.
    @Test func bundledDefaultMeetsUploadSpec() throws {
        let png = try bundledDefault()
        #expect(png.count <= AppIconSpec.maxUploadBytes)
        #expect(png.prefix(8) == Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]))
        let width = png[16..<20].reduce(0) { $0 << 8 | Int($1) }
        let height = png[20..<24].reduce(0) { $0 << 8 | Int($1) }
        #expect(width == AppIconSpec.size && height == AppIconSpec.size)
        #expect(png[24] == 8) // bit depth
        #expect(png[25] == 2) // color type RGB
    }

    @Test func selectDefaultPreparesBundledBytes() throws {
        let model = AppIconModel(repository: FakeRepository())
        model.selectDefault()
        #expect(model.selection == .defaultIcon)
        #expect(model.phase == .ready)
        #expect(model.preparedPNG == (try bundledDefault()))
        #expect(model.previewImage != nil)
        #expect(model.canUpload)
    }

    @Test func missingDefaultShowsError() {
        let model = AppIconModel(repository: FakeRepository(), loadDefaultPNG: { nil })
        model.selectDefault()
        #expect(model.selection == nil)
        #expect(!model.canUpload)
        #expect(model.errorMessage != nil)
    }

    @Test func switchesBetweenPhotoAndDefault() async throws {
        let model = AppIconModel(repository: FakeRepository())
        await model.select(samplePhoto())
        #expect(model.selection == .photo)
        let photoPNG = try #require(model.preparedPNG)
        #expect(model.canUpload)

        model.selectDefault()
        #expect(model.selection == .defaultIcon)
        #expect(model.preparedPNG == (try bundledDefault()))
        #expect(model.canUpload)

        await model.select(samplePhoto())
        #expect(model.selection == .photo)
        #expect(model.preparedPNG == photoPNG)
        #expect(model.canUpload)
    }

    @Test func failedPhotoClearsSelection() async {
        let model = AppIconModel(repository: FakeRepository())
        model.selectDefault()
        await model.select(Data("not an image".utf8))
        #expect(model.selection == nil)
        #expect(!model.canUpload)
        #expect(model.errorMessage != nil)
    }

    /// 기본 모드는 번들 PNG 를 ``AppIconEncoder`` 없이 바이트 그대로 일반 업로드로 올린다.
    @Test func uploadDefaultSendsBundledBytesUnmodified() async throws {
        let repository = FakeRepository()
        let model = AppIconModel(repository: repository)
        model.selectDefault()
        await model.upload()
        #expect(repository.uploads == [try bundledDefault()])
        #expect(model.phase == .uploaded(pullRequestNumber: 10))
    }

    @Test func uploadPhotoSendsEncodedPNG() async throws {
        let repository = FakeRepository()
        let model = AppIconModel(repository: repository)
        await model.select(samplePhoto())
        let prepared = try #require(model.preparedPNG)
        await model.upload()
        #expect(repository.uploads == [prepared])
        #expect(model.phase == .uploaded(pullRequestNumber: 10))
    }

    @Test func defaultUnchangedShowsAlreadyDefault() async {
        let repository = FakeRepository()
        repository.error = AppIconRepository.UploadError(
            status: 409, code: "icon_unchanged", message: "지금 아이콘과 같은 이미지예요."
        )
        let model = AppIconModel(repository: repository)
        model.selectDefault()
        await model.upload()
        #expect(model.errorMessage == "이미 기본 아이콘이에요.")
        #expect(model.phase == .ready)
        #expect(model.selection == .defaultIcon)
        #expect(model.canUpload)
    }

    @Test func photoUnchangedKeepsServerMessage() async {
        let repository = FakeRepository()
        repository.error = AppIconRepository.UploadError(
            status: 409, code: "icon_unchanged", message: "지금 아이콘과 같은 이미지예요."
        )
        let model = AppIconModel(repository: repository)
        await model.select(samplePhoto())
        await model.upload()
        #expect(model.errorMessage == "지금 아이콘과 같은 이미지예요.")
    }

    @Test func defaultOtherErrorKeepsServerMessage() async {
        let repository = FakeRepository()
        repository.error = AppIconRepository.UploadError(status: 429, code: "cooldown", message: "30분 뒤에 다시 시도해 주세요.")
        let model = AppIconModel(repository: repository)
        model.selectDefault()
        await model.upload()
        #expect(model.errorMessage == "30분 뒤에 다시 시도해 주세요.")
    }
}

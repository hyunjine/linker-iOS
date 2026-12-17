import Foundation
import Testing
import UIKit
@testable import Linker

/// 앱 아이콘 변경 화면 모델 — 사진 / 기본 아이콘 (#597) 선택 전환과 업로드 분기.
@MainActor
struct AppIconModelTests {

    /// 호출을 기록하고 정해 둔 결과를 돌려주는 가짜 Repository.
    private final class FakeRepository: AppIconUploading, @unchecked Sendable {
        /// 호출 기록 (`upload` · `restoreDefault`).
        private(set) var calls: [String] = []
        /// 돌려줄 실패. nil 이면 성공.
        var error: Error?

        func upload(png: Data) async throws -> AppIconRepository.UploadResult {
            calls.append("upload")
            if let error { throw error }
            return AppIconRepository.UploadResult(pullRequestNumber: 10, pullRequestUrl: "https://example.com/10")
        }

        func restoreDefault() async throws -> AppIconRepository.UploadResult {
            calls.append("restoreDefault")
            if let error { throw error }
            return AppIconRepository.UploadResult(pullRequestNumber: 20, pullRequestUrl: "https://example.com/20")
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

    @Test func initiallyNothingSelected() {
        let model = AppIconModel(repository: FakeRepository())
        #expect(model.selection == nil)
        #expect(!model.canUpload)
        #expect(model.canSelectDefault)
    }

    @Test func selectDefaultEnablesUpload() {
        let model = AppIconModel(repository: FakeRepository())
        model.selectDefault()
        #expect(model.selection == .defaultIcon)
        #expect(model.phase == .ready)
        #expect(model.previewImage == nil)
        #expect(model.preparedPNG == nil)
        #expect(model.canUpload)
    }

    @Test func switchesBetweenPhotoAndDefault() async {
        let model = AppIconModel(repository: FakeRepository())
        await model.select(samplePhoto())
        #expect(model.selection == .photo)
        #expect(model.previewImage != nil)
        #expect(model.canUpload)

        model.selectDefault()
        #expect(model.selection == .defaultIcon)
        #expect(model.previewImage == nil)
        #expect(model.canUpload)

        await model.select(samplePhoto())
        #expect(model.selection == .photo)
        #expect(model.preparedPNG != nil)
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

    @Test func uploadDefaultCallsRestore() async {
        let repository = FakeRepository()
        let model = AppIconModel(repository: repository)
        model.selectDefault()
        await model.upload()
        #expect(repository.calls == ["restoreDefault"])
        #expect(model.phase == .uploaded(pullRequestNumber: 20))
    }

    @Test func uploadPhotoCallsUpload() async {
        let repository = FakeRepository()
        let model = AppIconModel(repository: repository)
        await model.select(samplePhoto())
        await model.upload()
        #expect(repository.calls == ["upload"])
        #expect(model.phase == .uploaded(pullRequestNumber: 10))
    }

    @Test func restoreFailureShowsServerMessage() async {
        let repository = FakeRepository()
        repository.error = AppIconRepository.UploadError(status: 409, code: "icon_unchanged", message: "이미 기본 아이콘이에요.")
        let model = AppIconModel(repository: repository)
        model.selectDefault()
        await model.upload()
        #expect(model.errorMessage == "이미 기본 아이콘이에요.")
        #expect(model.phase == .ready)
        #expect(model.selection == .defaultIcon)
        #expect(model.canUpload)
    }

    @Test func restoreDefaultQueryIsModeDefault() {
        #expect(AppIconRepository.restoreDefaultQuery == [URLQueryItem(name: "mode", value: "default")])
    }
}

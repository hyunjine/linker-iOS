import Foundation
import Observation
import UIKit

/// 앱 아이콘 변경 화면 (#588) 상태.
///
/// 사진 선택 → ``AppIconEncoder`` 로 1024 불투명 PNG 변환 (미리보기) → 확인 알림 → ``AppIconRepository`` 업로드.
@MainActor
@Observable
final class AppIconModel {

    /// 화면 단계.
    enum Phase: Equatable {
        /// 아직 사진을 고르지 않음.
        case empty
        /// 고른 사진을 변환 중.
        case preparing
        /// 변환 끝 — 미리보기 · 업로드 가능.
        case ready
        /// 업로드 중.
        case uploading
        /// 업로드 · 머지 완료. PR 번호.
        case uploaded(pullRequestNumber: Int)
    }

    /// 현재 단계.
    private(set) var phase: Phase = .empty

    /// 변환된 업로드용 PNG. 고르지 않았거나 변환 실패면 nil.
    private(set) var preparedPNG: Data?

    /// 미리보기 이미지 (``preparedPNG`` 를 그대로 디코딩).
    private(set) var previewImage: UIImage?

    /// 화면에 보여 줄 실패 안내 (변환 실패 · 서버 오류 메시지). 없으면 nil.
    private(set) var errorMessage: String?

    /// 업로드 버튼 활성 여부.
    var canUpload: Bool { phase == .ready && preparedPNG != nil }

    @ObservationIgnored private let repository: AppIconRepository

    /// - Parameter repository: 업로드 Repository.
    nonisolated init(repository: AppIconRepository = AppIconRepository()) {
        self.repository = repository
    }

    /// 사진 라이브러리에서 고른 원본을 업로드 규격으로 변환한다. 변환은 메인 스레드 밖에서 한다.
    ///
    /// - Parameter data: 원본 이미지 바이트. nil 이면 사진을 읽지 못한 경우.
    func select(_ data: Data?) async {
        guard phase != .uploading else { return }
        errorMessage = nil
        guard let data else {
            errorMessage = "사진을 불러오지 못했어요. 다른 사진을 골라 주세요."
            return
        }
        phase = .preparing
        let png = await Task.detached(priority: .userInitiated) { AppIconEncoder.prepare(data) }.value
        guard let png, png.count <= AppIconSpec.maxUploadBytes, let image = UIImage(data: png) else {
            preparedPNG = nil
            previewImage = nil
            phase = .empty
            errorMessage = "이 사진은 아이콘으로 바꿀 수 없어요. 다른 사진을 골라 주세요."
            return
        }
        preparedPNG = png
        previewImage = image
        phase = .ready
    }

    /// 변환한 PNG 를 올린다. 실패하면 서버 메시지를 ``errorMessage`` 에 두고 다시 시도할 수 있게 ``Phase/ready`` 로 돌린다.
    func upload() async {
        guard canUpload, let png = preparedPNG else { return }
        errorMessage = nil
        phase = .uploading
        do {
            let result = try await repository.upload(png: png)
            phase = .uploaded(pullRequestNumber: result.pullRequestNumber)
        } catch is CancellationError {
            phase = .ready
        } catch let error as AppIconRepository.UploadError {
            print("[AppIcon] 업로드 실패 status=\(error.status) code=\(error.code ?? "-")")
            errorMessage = error.message
            phase = .ready
        } catch {
            print("[AppIcon] 업로드 실패: \(error)")
            errorMessage = "업로드하지 못했어요. 네트워크를 확인하고 다시 시도해 주세요."
            phase = .ready
        }
    }
}

#if DEBUG
extension AppIconModel {
    /// 프리뷰 · DEBUG 확인용 — 상태를 지정해 만든다.
    ///
    /// - Parameters:
    ///   - phase: 단계.
    ///   - image: 미리보기 이미지.
    ///   - errorMessage: 실패 안내.
    /// - Returns: 상태가 채워진 모델.
    static func preview(phase: Phase, image: UIImage? = nil, errorMessage: String? = nil) -> AppIconModel {
        let model = AppIconModel()
        model.phase = phase
        model.previewImage = image
        model.preparedPNG = image?.pngData()
        model.errorMessage = errorMessage
        return model
    }
}
#endif

import SwiftUI
import UIKit

/// 사진첩 이미지 캐시 (메모리 + 디스크). Kotlin `PhotoImage` 의 Coil `memoryCacheKey(path)` · `diskCacheKey(path)` 대응.
///
/// signed URL 은 발급할 때마다 토큰이 달라 URL 을 키로 쓰면 같은 사진을 계속 다시 내려받는다. 그래서 키를
/// **Storage 경로** 로 고정한다. 사진은 수정 정책이 없어 (지우고 다시 올리면 새 id · 새 경로) 경로가 같으면
/// 내용도 같으므로 만료 없이 둬도 안전하다. 디스크 사본은 시스템 Caches 폴더라 공간이 부족하면 OS 가 비운다.
final class PhotoImageCache: @unchecked Sendable {

    /// 앱 공유 캐시.
    static let shared = PhotoImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private let directory: URL
    private let session: URLSession

    private init() {
        memory.countLimit = 300
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        directory = caches.appendingPathComponent("couple-photos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let configuration = URLSessionConfiguration.default
        // 디스크 캐시는 직접 관리하므로 (경로 키) URL 단위 캐시는 끈다.
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    /// 메모리에 이미 있는 이미지. 화면이 처음 그릴 때 깜빡임 없이 바로 쓰기 위한 동기 조회.
    ///
    /// - Parameter path: Storage 경로.
    /// - Returns: 캐시된 이미지. 없으면 nil.
    func memoryImage(for path: String) -> UIImage? {
        memory.object(forKey: path as NSString)
    }

    /// 경로의 이미지를 메모리 → 디스크 → 네트워크 순으로 찾는다.
    ///
    /// - Parameters:
    ///   - path: Storage 경로 (캐시 키).
    ///   - url: signed URL. 캐시에 없을 때만 쓴다. nil 이면 캐시만 본다.
    /// - Returns: 이미지. 어디에도 없거나 내려받기에 실패하면 nil.
    func image(for path: String, url: URL?) async -> UIImage? {
        if let hit = memoryImage(for: path) { return hit }
        let file = fileURL(for: path)
        if let data = try? Data(contentsOf: file), let image = await decode(data) {
            memory.setObject(image, forKey: path as NSString)
            return image
        }
        guard let url else { return nil }
        do {
            let (data, response) = try await session.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let image = await decode(data) else { return nil }
            memory.setObject(image, forKey: path as NSString)
            try? data.write(to: file, options: .atomic)
            return image
        } catch {
            if !(error is CancellationError) { print("[Photo] 이미지 내려받기 실패 (\(path)): \(error)") }
            return nil
        }
    }

    /// 경로를 파일 이름으로 바꾼다 (`/` → `_`). 경로는 `{uuid}/{uuid}[_thumb].jpg` 라 충돌하지 않는다.
    private func fileURL(for path: String) -> URL {
        directory.appendingPathComponent(path.replacingOccurrences(of: "/", with: "_"))
    }

    /// 백그라운드에서 디코딩까지 마친 이미지 (스크롤 중 메인 스레드 디코딩 방지).
    private func decode(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let image = UIImage(data: data) else { return nil }
            return await image.byPreparingForDisplay() ?? image
        }.value
    }
}

/// 사진 한 장을 그린다 (Kotlin `PhotoImage`). URL 이 아직 없거나 로딩 중이면 회색 자리만 보여준다.
///
/// 사진첩 그리드 · 전체 보기에서 쓰고, 날짜 상세 시트 (#450) 의 가로 목록도 같은 뷰를 쓰면 캐시를 공유한다.
struct PhotoImage: View {
    /// Storage 경로 (캐시 키).
    let path: String
    /// signed URL. nil 이면 캐시에 있는 것만 보여준다.
    let url: URL?
    /// `.fill` 이면 프레임을 꽉 채워 자르고, `.fit` 이면 비율을 유지해 들어가게 한다.
    var contentMode: ContentMode = .fill
    /// 이미지가 없을 때 대신 보여줄 경로 (예: 원본 로딩 중 썸네일).
    var fallbackPath: String?

    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let shown = image ?? fallbackPath.flatMap(PhotoImageCache.shared.memoryImage(for:)) {
                if contentMode == .fill {
                    Color.clear.overlay {
                        Image(uiImage: shown).resizable().scaledToFill()
                    }
                    .clipped()
                } else {
                    Image(uiImage: shown).resizable().scaledToFit()
                }
            } else {
                LinkerColor.avatarPlaceholderBg
            }
        }
        .task(id: TaskKey(path: path, url: url)) {
            if let hit = PhotoImageCache.shared.memoryImage(for: path) {
                image = hit
                return
            }
            image = nil
            if let loaded = await PhotoImageCache.shared.image(for: path, url: url) {
                image = loaded
            }
        }
    }

    private struct TaskKey: Equatable {
        let path: String
        let url: URL?
    }
}

import Foundation
import Observation

/// 사진 전체 보기 상태 (Kotlin `PhotoViewerViewModel`).
///
/// route 로는 id 만 받고 row 를 다시 조회한다 (route 에는 다시 조회할 키만 넘긴다).
/// 좌우 스와이프로 넘겨 볼 수 있게 커플 사진 전체 (사진첩과 같은 순서) 를 함께 불러오고, 원본 signed URL 은
/// 보고 있는 사진과 양옆만 발급한다.
@MainActor
@Observable
final class PhotoViewerModel {

    /// 화면 상태.
    enum State {
        case loading
        /// 사진을 찾을 수 없음 (이미 지워졌거나 다른 커플 사진).
        case notFound
        /// 넘겨 볼 사진 목록.
        case loaded([PhotoItem])
    }

    /// 화면 상태.
    private(set) var state: State = .loading
    /// 지금 보고 있는 사진 id. 넘기면 이전 사진의 삭제 실패 안내를 지운다.
    var selection: UUID {
        didSet { if oldValue != selection { deleteFailed = false } }
    }
    /// 삭제 진행 중.
    private(set) var deleting = false
    /// 마지막 삭제가 실패했는지.
    private(set) var deleteFailed = false

    @ObservationIgnored private let photos: CouplePhotosRepository
    @ObservationIgnored private let users: UsersRepository

    /// - Parameters:
    ///   - photoID: 처음 보여줄 사진 id.
    ///   - photos: 사진 Repository.
    ///   - users: 파트너 닉네임 조회용 Repository.
    init(photoID: UUID, photos: CouplePhotosRepository = CouplePhotosRepository(), users: UsersRepository = UsersRepository()) {
        selection = photoID
        self.photos = photos
        self.users = users
    }

    /// 지금 보고 있는 사진.
    var current: PhotoItem? {
        guard case let .loaded(items) = state else { return nil }
        return items.first { $0.id == selection }
    }

    /// 진입한 사진을 조회하고, 넘겨 볼 목록을 채운다.
    func load() async {
        let row: CouplePhoto?
        do {
            row = try await photos.find(id: selection)
        } catch {
            if Task.isCancelled { return }
            print("[Photo] find 실패: \(error)")
            row = nil
        }
        guard let row else {
            state = .notFound
            return
        }
        async let nickname = try? users.partnerProfile()?.nickname
        var rows = (try? await photos.list()) ?? []
        if !rows.contains(where: { $0.id == row.id }) { rows = [row] }
        let me = photos.currentUserID
        let partner = await nickname
        state = .loaded(rows.map { PhotoItem(row: $0, myUserID: me, partnerNickname: partner) })
        await signAroundSelection()
    }

    /// 보고 있는 사진과 양옆의 원본 · 썸네일 signed URL 중 아직 없는 것을 발급한다. 넘길 때마다 화면이 부른다.
    func signAroundSelection() async {
        guard case var .loaded(items) = state, let index = items.firstIndex(where: { $0.id == selection }) else { return }
        let range = max(0, index - 1)...min(items.count - 1, index + 1)
        let missing = range.filter { items[$0].originalURL == nil }
        guard !missing.isEmpty else { return }
        let paths = missing.flatMap { [items[$0].originalPath, items[$0].thumbPath] }
        let urls: [String: URL]
        do {
            urls = try await photos.signedURLs(paths: paths)
        } catch {
            print("[Photo] signed URL 발급 실패: \(error)")
            return
        }
        // 발급하는 사이 목록이 바뀌었을 수 있어 최신 상태에 덮어쓴다.
        guard case let .loaded(latest) = state else { return }
        items = latest
        for i in items.indices {
            if let original = urls[items[i].originalPath] { items[i].originalURL = original }
            if let thumb = urls[items[i].thumbPath] { items[i].thumbURL = thumb }
        }
        state = .loaded(items)
    }

    /// 보고 있는 사진 삭제 (DB row + 원본 · 썸네일 파일). 성공하면 `onDeleted` 로 화면을 닫는다.
    /// 실패하면 ``deleteFailed`` 를 세워 다시 시도하게 한다. 내가 올린 사진이 아니면 아무것도 하지 않는다.
    ///
    /// - Parameter onDeleted: 삭제 완료 (또는 이미 지워짐) 후 호출.
    func deleteCurrent(onDeleted: @escaping () -> Void) async {
        guard let photo = current, photo.deletable, !deleting else { return }
        deleting = true
        deleteFailed = false
        defer { deleting = false }
        do {
            guard let row = try await photos.find(id: photo.id) else {
                // 이미 지워진 사진 — 화면만 닫으면 된다.
                onDeleted()
                return
            }
            try await photos.delete(row)
            print("[Photo] 삭제 성공: \(photo.id)")
            WidgetPhotoSync.requestRefresh()  // 지운 사진을 위젯 풀에서 뺀다 (#339)
            onDeleted()
        } catch {
            print("[Photo] 삭제 실패: \(error)")
            deleteFailed = true
        }
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인 전용 — 상태를 직접 채운다.
    ///
    /// - Parameter state: 화면 상태.
    func debugSet(state: State) {
        self.state = state
    }
    #endif
}

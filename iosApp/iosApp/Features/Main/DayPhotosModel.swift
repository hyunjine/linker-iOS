import Foundation
import Observation

/// 날짜 상세 시트 사진 섹션 상태 (Kotlin `MainViewModel.loadDayDetail` 의 사진 부분 · `uploadPhoto`).
///
/// 그날 (`taken_on`) 커플 사진을 읽고, 시트에서 고른 사진을 날짜 확인 시트를 거쳐 올린다. 데이터 경로는 사진첩
/// (``PhotosModel``) 과 같은 ``CouplePhotosRepository`` 라 여기서 올린 사진은 사진첩에도 그대로 보인다.
/// 다시 읽는 시점은 띄우는 쪽이 정한다 — 시트 진입 · ``MainModel/photoRevision`` (실시간) 변경 · 내 업로드 성공.
@MainActor
@Observable
final class DayPhotosModel {

    /// 그날 사진 (나중에 올린 것 먼저). 썸네일 signed URL 까지 채운 상태.
    private(set) var photos: [PhotoItem] = []
    /// 최초 조회를 마쳤는지. 그 전에는 섹션 개수를 확정하지 않는다.
    private(set) var loaded = false
    /// 업로드 진행 중.
    private(set) var uploading = false
    /// 마지막 업로드가 실패했는지 (날짜 확인 시트에서 같은 버튼으로 다시 시도).
    private(set) var failed = false
    /// 고른 사진 (날짜 확인 시트 표시 중). nil 이면 시트가 닫혀 있다.
    var pending: PreparedPhoto?
    /// 사진을 고른 뒤 인코딩 중 (시트를 띄우기 전).
    private(set) var preparing = false

    /// 상세를 볼 날짜 (`yyyy-MM-dd`).
    @ObservationIgnored private let date: String
    @ObservationIgnored private let repository: CouplePhotosRepository
    @ObservationIgnored private let users: UsersRepository

    /// - Parameters:
    ///   - date: 상세를 볼 날짜 (`yyyy-MM-dd`).
    ///   - repository: 사진 Repository.
    ///   - users: 파트너 닉네임 조회용 Repository.
    init(
        date: String,
        repository: CouplePhotosRepository = CouplePhotosRepository(),
        users: UsersRepository = UsersRepository()
    ) {
        self.date = date
        self.repository = repository
        self.users = users
    }

    /// 그날 사진을 다시 읽는다. 조회 실패는 1.x 와 같이 빈 목록으로 보여준다 (로그만 남김).
    func reload() async {
        async let nickname = try? users.partnerProfile()?.nickname
        let rows: [CouplePhoto]
        do {
            rows = try await repository.list(on: date)
        } catch {
            if Task.isCancelled { return }
            print("[Photo] list(on: \(date)) 실패: \(error)")
            rows = []
        }
        let items = await withThumbURLs(rows, partnerNickname: await nickname)
        guard !Task.isCancelled else { return }
        photos = items
        loaded = true
    }

    /// 사진 라이브러리에서 고른 원본 바이트를 업로드 규격으로 인코딩하고 날짜 확인 시트를 띄운다.
    ///
    /// - Parameter data: 원본 이미지 바이트. nil 이면 (취소 · 로드 실패) 아무것도 하지 않는다.
    func picked(_ data: Data?) async {
        guard let data else { return }
        preparing = true
        defer { preparing = false }
        let prepared = await Task.detached(priority: .userInitiated) { PhotoEncoder.prepare(data) }.value
        guard let prepared else {
            print("[Photo] 고른 사진 인코딩 실패")
            return
        }
        failed = false
        pending = prepared
    }

    /// 날짜 확인 시트의 올리기. 성공하면 시트를 닫고 그날 사진을 다시 읽는다. 실패하면 시트를 열어 둔 채
    /// ``failed`` 를 세운다.
    ///
    /// - Parameter takenOn: 사진을 붙일 날짜 (기본은 이 시트의 날짜, 사용자가 바꿀 수 있다).
    func confirmUpload(takenOn: Date) async {
        guard let photo = pending, !uploading else { return }
        uploading = true
        failed = false
        do {
            let id = try await repository.upload(
                original: photo.original,
                thumbnail: photo.thumbnail,
                takenOn: PhotoDate.iso(takenOn)
            )
            print("[Photo] 날짜 상세 업로드 성공: \(id)")
            uploading = false
            pending = nil
            await reload()
        } catch {
            print("[Photo] 날짜 상세 업로드 실패: \(error)")
            uploading = false
            failed = true
        }
    }

    /// 날짜 확인 시트가 닫혔을 때 (취소 · 드래그). 고른 사진을 버리고 실패 상태를 지운다.
    func cancelPending() {
        pending = nil
        failed = false
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인 전용 — 상태를 직접 채운다.
    ///
    /// - Parameters:
    ///   - photos: 그날 사진.
    ///   - uploading: 업로드 진행 중.
    func debugSet(photos: [PhotoItem], uploading: Bool = false) {
        self.photos = photos
        self.uploading = uploading
        loaded = true
    }
    #endif

    // MARK: - 내부

    /// row → ``PhotoItem``. 썸네일 signed URL 을 한 번의 요청으로 모두 발급받아 채운다.
    ///
    /// - Parameters:
    ///   - rows: `couple_photos` row 목록.
    ///   - partnerNickname: 파트너 닉네임 (올린 사람 라벨).
    /// - Returns: 화면용 사진 목록.
    private func withThumbURLs(_ rows: [CouplePhoto], partnerNickname: String?) async -> [PhotoItem] {
        guard !rows.isEmpty else { return [] }
        let urls: [String: URL]
        do {
            urls = try await repository.signedURLs(paths: rows.map(\.thumbPath))
        } catch {
            print("[Photo] 썸네일 signed URL 발급 실패: \(error)")
            urls = [:]
        }
        let me = repository.currentUserID
        return rows.map {
            PhotoItem(row: $0, myUserID: me, partnerNickname: partnerNickname, thumbURL: urls[$0.thumbPath])
        }
    }
}

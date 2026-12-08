import Foundation
import Observation

/// 사진첩 화면 상태 (Kotlin `PhotosViewModel`). 목록 로드 · 업로드 · 실패 재시도.
///
/// 삭제는 전체 보기 화면 (``PhotoViewerModel``) 이 맡고, 여기서는 realtime 으로 받은 변경 · 화면 복귀 때 다시 불러와
/// 그리드에 반영한다.
@MainActor
@Observable
final class PhotosModel {

    /// 목록 상태.
    enum State {
        /// 최초 로딩 (로딩 스피너).
        case loading
        /// 커플 미연결 — 업로드 대신 연결 안내.
        case noCouple
        /// 월별 섹션 (비어 있으면 빈 상태 안내).
        case loaded([PhotoMonthSection])
    }

    /// 목록 상태.
    private(set) var state: State = .loading
    /// 업로드 진행 중.
    private(set) var uploading = false
    /// 마지막 업로드가 실패했는지.
    private(set) var failed = false
    /// 고른 사진 (날짜 확인 시트 표시 중). nil 이면 시트가 닫혀 있다.
    var pending: PreparedPhoto?
    /// 사진을 고른 뒤 인코딩 중 (시트를 띄우기 전).
    private(set) var preparing = false

    @ObservationIgnored private let photos: CouplePhotosRepository
    @ObservationIgnored private let users: UsersRepository
    /// 업로드가 실패한 사진 · 날짜. "다시 시도" 가 이 값으로 재업로드한다.
    @ObservationIgnored private var pendingRetry: (photo: PreparedPhoto, takenOn: String)?
    /// 최초 로드를 마쳤는지. 이후 재조회는 로딩 스피너 없이 조용히 바꾼다.
    @ObservationIgnored private var loadedOnce = false
    /// 겹친 조회 중 가장 나중에 시작한 것만 반영한다 — 늦게 끝난 옛 조회가 지워진 사진을 되살리지 않게 (#540).
    @ObservationIgnored private var reloadGate = LatestRequestGate()

    /// - Parameters:
    ///   - photos: 사진 Repository.
    ///   - users: 파트너 닉네임 조회용 Repository.
    init(photos: CouplePhotosRepository = CouplePhotosRepository(), users: UsersRepository = UsersRepository()) {
        self.photos = photos
        self.users = users
    }

    /// 목록을 다시 불러온다. 최초 로드만 로딩 스피너 최소 노출 시간을 지킨다.
    /// 조회 실패는 Kotlin 과 같이 빈 목록으로 보여준다 (로그만 남김).
    ///
    /// realtime 이벤트 · 포그라운드 복귀 · 업로드 완료가 겹쳐 여러 번 불려도 마지막에 시작한 조회 결과만 반영한다.
    func reload() async {
        let ticket = reloadGate.begin()
        let next: State?
        if loadedOnce {
            next = await fetch()
        } else {
            next = await withMinLoadingDuration { await fetch() }
        }
        guard let next, reloadGate.isLatest(ticket) else { return }
        loadedOnce = true
        state = next
    }

    /// 내 커플의 `couple_photos` 변경 (파트너 업로드 · 삭제, 끊겼다가 재구독) 을 구독해 그리드를 갱신한다.
    /// 화면의 `.task` 에서 부르면 화면이 사라질 때 끝난다.
    func observeRealtime() async {
        await photos.observeChanges { [weak self] in
            guard let self else { return }
            Task { await self.reload() }
            WidgetPhotoSync.requestRefresh()  // 파트너가 올리거나 지운 사진을 위젯 풀에 반영 (#339)
        }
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

    /// 확인 시트의 "사진첩에 올리기". 성공하면 시트를 닫고 목록을 다시 불러온다. 실패하면 시트를 열어 둔 채
    /// ``failed`` 를 세워 같은 자리에서 다시 시도하게 한다.
    ///
    /// - Parameter date: 사진을 붙일 날짜.
    func confirmUpload(date: Date) async {
        guard let pending else { return }
        await upload(pending, takenOn: PhotoDate.iso(date))
    }

    /// 실패한 업로드 재시도 (상단 배너). 보관된 사진이 없으면 아무것도 하지 않는다.
    func retryUpload() async {
        guard let retry = pendingRetry else { return }
        await upload(retry.photo, takenOn: retry.takenOn)
    }

    /// 실패 배너 닫기 · 확인 시트 취소. 보관한 사진도 버린다.
    func dismissFailure() {
        pendingRetry = nil
        failed = false
    }

    /// 확인 시트가 닫혔을 때 (취소 · 드래그). 고른 사진을 버리고 실패 상태를 지운다.
    func cancelPending() {
        pending = nil
        dismissFailure()
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인 전용 — 상태를 직접 채운다.
    ///
    /// - Parameters:
    ///   - state: 목록 상태.
    ///   - uploading: 업로드 진행 중.
    ///   - failed: 업로드 실패.
    func debugSet(state: State, uploading: Bool, failed: Bool) {
        self.state = state
        self.uploading = uploading
        self.failed = failed
        loadedOnce = true
    }
    #endif

    // MARK: - 내부

    private func upload(_ photo: PreparedPhoto, takenOn: String) async {
        guard !uploading else { return }
        pendingRetry = (photo, takenOn)
        uploading = true
        failed = false
        do {
            let id = try await photos.upload(original: photo.original, thumbnail: photo.thumbnail, takenOn: takenOn)
            print("[Photo] 업로드 성공: \(id)")
            pendingRetry = nil
            uploading = false
            pending = nil
            WidgetPhotoSync.requestRefresh()  // 위젯 사진 풀에 새 사진이 들어갈 수 있게 (#339)
            await reload()
        } catch {
            print("[Photo] 업로드 실패: \(error)")
            uploading = false
            failed = true
        }
    }

    /// 커플 여부 · 목록 · 썸네일 URL 을 한 번에 조회한다. 취소되면 nil.
    private func fetch() async -> State? {
        let coupleID: UUID?
        do {
            coupleID = try await photos.myCoupleID()
        } catch is CancellationError {
            return nil
        } catch {
            print("[Photo] 커플 조회 실패: \(error)")
            coupleID = nil
        }
        guard coupleID != nil else { return .noCouple }

        async let nickname = try? users.partnerProfile()?.nickname
        let rows: [CouplePhoto]
        do {
            rows = try await photos.list()
        } catch {
            if Task.isCancelled { return nil }
            print("[Photo] list 실패: \(error)")
            rows = []
        }
        let items = await withThumbURLs(rows, partnerNickname: await nickname)
        if Task.isCancelled { return nil }
        return .loaded(items.monthSections())
    }

    /// row → ``PhotoItem``. 썸네일 signed URL 을 한 번의 요청으로 모두 발급받아 채운다 (원본은 전체 보기에서만).
    private func withThumbURLs(_ rows: [CouplePhoto], partnerNickname: String?) async -> [PhotoItem] {
        guard !rows.isEmpty else { return [] }
        let urls: [String: URL]
        do {
            urls = try await photos.signedURLs(paths: rows.map(\.thumbPath))
        } catch {
            print("[Photo] 썸네일 signed URL 발급 실패: \(error)")
            urls = [:]
        }
        let me = photos.currentUserID
        return rows.map {
            PhotoItem(row: $0, myUserID: me, partnerNickname: partnerNickname, thumbURL: urls[$0.thumbPath])
        }
    }
}

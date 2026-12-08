import Foundation
import Observation
import PhotosUI
import SwiftUI

/// 사진첩 화면 상태 (Kotlin `PhotosViewModel`). 목록 로드 · 여러 장 업로드 (#539) · 실패분 재시도.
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
    /// 마지막 업로드에서 실패한 사진이 있는지. 실패한 사진은 ``pending`` 에 남는다.
    private(set) var failed = false
    /// 날짜 확인 시트에 올라온 사진 (고른 순서). 비어 있으면 시트가 닫혀 있다.
    /// 업로드가 끝나면 성공한 사진은 빠지고 실패한 사진만 남는다 (#539).
    private(set) var pending: [PendingPhoto] = []
    /// 업로드 진행 상황 (n/N). 업로드 중이 아니면 nil.
    private(set) var progress: PhotoUploadProgress?
    /// 직전 업로드에서 올리려던 장수. 실패 안내 ("5장 중 2장…") 에 쓴다.
    private(set) var lastAttempted = 0
    /// 사진을 고른 뒤 불러와 인코딩 중 (시트를 띄우기 전).
    private(set) var preparing = false

    @ObservationIgnored private let photos: CouplePhotosRepository
    @ObservationIgnored private let users: UsersRepository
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

    /// 사진 라이브러리에서 고른 사진들을 불러와 업로드 규격으로 인코딩하고 날짜 확인 시트를 띄운다 (#539).
    ///
    /// 고른 순서를 지킨다. 불러오기 · 인코딩에 실패한 사진은 건너뛴다 (로그만). 메모리를 아끼려 한 장씩 처리한다 —
    /// 원본을 다 펼쳐 두지 않고 인코딩 결과 (긴 변 2048px JPEG) 만 들고 있는다.
    ///
    /// - Parameter items: 피커가 돌려준 항목 (고른 순서). 비어 있으면 (취소) 아무것도 하지 않는다.
    func picked(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !preparing else { return }
        preparing = true
        defer { preparing = false }
        var prepared: [PendingPhoto] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                print("[Photo] 고른 사진 불러오기 실패")
                continue
            }
            guard let photo = await Task.detached(priority: .userInitiated, operation: { PhotoEncoder.prepare(data) }).value
            else {
                print("[Photo] 고른 사진 인코딩 실패")
                continue
            }
            prepared.append(PendingPhoto(photo: photo))
        }
        guard !prepared.isEmpty else { return }
        failed = false
        lastAttempted = 0
        pending = prepared
    }

    /// 확인 시트의 올리기 · 다시 시도. 시트에 남은 사진을 고른 순서대로 **한 장씩** 올린다.
    ///
    /// 한 장씩 올리는 이유: 업로드 순서 = `created_at` 순서라 같은 날짜 사진이 고른 순서대로 정렬되고, 실패한 사진만
    /// 골라 다시 시도하기 쉽다. 한 장 업로드는 보통 수 초라 연속 업로드 간격이 20초 안에 들어가 파트너 푸시
    /// (`send-photo-push` 의 묶음 창) 가 한 번으로 모인다.
    ///
    /// 끝나면 성공한 사진은 시트에서 빼고, 모두 성공하면 시트를 닫는다. 실패한 사진이 있으면 시트에 남겨 ``failed`` 를
    /// 세운다 — 같은 버튼으로 실패분만 다시 시도하거나 "건너뛰기" (``cancelPending()``) 로 버린다.
    ///
    /// - Parameter takenOn: 시트 id → 올릴 날짜 (`yyyy-MM-dd`). 없는 사진은 EXIF 촬영일 → 오늘.
    func confirmUpload(takenOn: [UUID: String]) async {
        guard !uploading, !pending.isEmpty else { return }
        let batch = pending
        uploading = true
        failed = false
        lastAttempted = batch.count
        progress = PhotoUploadProgress(done: 0, total: batch.count)
        var remaining: [PendingPhoto] = []
        for var item in batch {
            let date = takenOn[item.id] ?? PhotoDate.iso(item.defaultDate(today: PhotoDate.today))
            do {
                let id = try await photos.upload(original: item.photo.original, thumbnail: item.photo.thumbnail, takenOn: date)
                print("[Photo] 업로드 성공: \(id)")
            } catch {
                print("[Photo] 업로드 실패: \(error)")
                item.failed = true
                remaining.append(item)
            }
            progress?.done += 1
        }
        progress = nil
        uploading = false
        failed = !remaining.isEmpty
        pending = remaining
        if remaining.count < batch.count {
            // 한 장이라도 올라갔으면 위젯 사진 풀에 새 사진이 들어갈 수 있게 (#339). 배치 끝에 한 번만.
            WidgetPhotoSync.requestRefresh()
            await reload()
        }
    }

    /// 확인 시트가 닫혔을 때 (취소 · 드래그 · 건너뛰기). 남은 사진을 버리고 실패 상태를 지운다.
    func cancelPending() {
        guard !uploading else { return }
        pending = []
        failed = false
        lastAttempted = 0
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인 전용 — 상태를 직접 채운다.
    ///
    /// - Parameters:
    ///   - state: 목록 상태.
    ///   - uploading: 업로드 진행 중.
    ///   - failed: 업로드 실패.
    ///   - pending: 확인 시트에 올릴 사진.
    ///   - progress: 업로드 진행 상황.
    ///   - lastAttempted: 직전에 올리려던 장수.
    func debugSet(
        state: State,
        uploading: Bool,
        failed: Bool,
        pending: [PendingPhoto] = [],
        progress: PhotoUploadProgress? = nil,
        lastAttempted: Int = 0
    ) {
        self.state = state
        self.uploading = uploading
        self.failed = failed
        self.pending = pending
        self.progress = progress
        self.lastAttempted = lastAttempted
        loadedOnce = true
    }
    #endif

    // MARK: - 내부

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

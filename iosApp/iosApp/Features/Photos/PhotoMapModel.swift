import Foundation
import Observation

/// 사진 지도 상태 (#613). 커플 사진을 불러와 위치 있는 사진과 없는 사진으로 나눈다.
@MainActor
@Observable
final class PhotoMapModel {

    /// 화면 상태.
    enum State {
        /// 최초 로딩.
        case loading
        /// 최초 조회 실패. "사진 없음" 으로 오해하지 않게 빈 상태와 나눈다.
        case failed
        /// 조회 완료.
        ///
        /// - Parameters:
        ///   - located: 위치 있는 사진 (최신순). 비어 있으면 빈 상태 화면.
        ///   - unlocatedCount: 위치 없는 사진 장수.
        case loaded(located: [PhotoItem], unlocatedCount: Int)
    }

    /// 화면 상태.
    private(set) var state: State = .loading

    @ObservationIgnored private let photos: CouplePhotosRepository
    @ObservationIgnored private let users: UsersRepository
    /// 겹친 조회 중 가장 나중에 시작한 것만 반영한다 (#540).
    @ObservationIgnored private var reloadGate = LatestRequestGate()

    /// - Parameters:
    ///   - photos: 사진 Repository.
    ///   - users: 파트너 닉네임 조회용 Repository.
    init(photos: CouplePhotosRepository = CouplePhotosRepository(), users: UsersRepository = UsersRepository()) {
        self.photos = photos
        self.users = users
    }

    /// 사진을 다시 불러온다. 이미 지도를 보여주고 있으면 로딩 없이 조용히 바꾸고, 실패하면 보던 지도를 그대로 둔다.
    func reload() async {
        let ticket = reloadGate.begin()
        let next: State?
        if case .loaded = state {
            next = await fetch()
        } else {
            state = .loading
            next = await withMinLoadingDuration { await fetch() }
        }
        guard let next, reloadGate.isLatest(ticket) else { return }
        if case .failed = next, case .loaded = state { return }
        state = next
    }

    /// 내 커플의 `couple_photos` 변경 (업로드 · 삭제) 을 구독해 지도를 갱신한다. 화면의 `.task` 에서 부른다.
    func observeRealtime() async {
        await photos.observeChanges { [weak self] in
            guard let self else { return }
            Task { await self.reload() }
            WidgetPhotoSync.requestRefresh()  // 지도를 보는 동안 사진첩 구독이 쉬므로 위젯 풀도 여기서 맞춘다 (#339)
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

    /// 목록을 조회해 위치 유무로 나눈다. 취소되면 nil.
    private func fetch() async -> State? {
        async let nickname = try? users.partnerProfile()?.nickname
        do {
            let rows = try await photos.list()
            let located = rows.filter { $0.coordinate != nil }
            let items = await photos.photoItems(from: located, partnerNickname: await nickname)
            if Task.isCancelled { return nil }
            return .loaded(located: items, unlocatedCount: rows.count - located.count)
        } catch {
            if Task.isCancelled { return nil }
            print("[Photo] 지도 list 실패: \(error)")
            return .failed
        }
    }
}

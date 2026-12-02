import Foundation
import Observation

/// 커플 연결 화면 상태. 진입할 때마다 파트너 합류 여부를 확인한다. Kotlin `CoupleLinkViewModel.kt` 이식.
///
/// 합류 여부는 `couples.linked_at` 이 채워졌는지로 판정한다. 커플 자체가 없는 유저도 `.notPaired` —
/// 초대코드 화면에 들어가면 `create_my_couple` 이 자동으로 만든다.
@MainActor
@Observable
final class CoupleLinkModel {

    /// 화면 상태.
    enum State {
        /// 첫 조회 중 (로딩 스피너).
        case loading
        /// 파트너 미합류 — 초대코드 만들기 · 코드로 연결 선택지.
        case notPaired
        /// 파트너와 연결됨 ("커플 관리"). [partner] 는 조회 실패 시 nil (카드 생략),
        /// [usColorID] 는 공동 캘린더 색 (nil 이면 보라색).
        case paired(partner: UserProfile?, usColorID: String?)
    }

    /// 공동 색 미설정 시 fallback id. 메인 캘린더의 공동 일정 기본색 (보라) 과 같다.
    static let defaultUsColorID = "purple"

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    /// 공동 색 저장 실패 안내 (#323). nil 이면 숨김. 다음 저장 시도 때 지운다.
    private(set) var saveError: String?

    @ObservationIgnored private let couples: CouplesRepository
    @ObservationIgnored private let users: UsersRepository

    /// - Parameters:
    ///   - couples: 커플 조회 · 색 저장에 쓸 Repository.
    ///   - users: 파트너 · 내 프로필 조회에 쓸 Repository.
    nonisolated init(couples: CouplesRepository = CouplesRepository(), users: UsersRepository = UsersRepository()) {
        self.couples = couples
        self.users = users
    }

    /// 파트너 합류 상태 · 프로필을 다시 조회한다. 화면이 보일 때마다 불러 파트너 프로필 변경을 반영한다.
    /// 첫 조회만 로딩 스피너 최소 시간을 지킨다. 조회 실패는 Kotlin 과 같이 `.notPaired` 로 둔다.
    func refresh() async {
        #if DEBUG
        if isPreview { return }
        #endif
        let firstLoad: Bool
        if case .loading = state { firstLoad = true } else { firstLoad = false }
        let couples = self.couples
        let users = self.users
        do {
            let fetch = { () async throws -> State in
                guard let couple = try await couples.myCouple(), couple.isLinked else { return .notPaired }
                let partner = try await users.partnerProfile()
                let mine = try await users.myProfile()
                let usColor = CouplesRepository.resolveUsCalendarColorID(
                    coupleColor: couple.usCalendarColor,
                    myColor: mine?.usCalendarColor
                )
                return .paired(partner: partner, usColorID: usColor)
            }
            state = firstLoad ? try await withMinLoadingDuration(operation: fetch) : try await fetch()
        } catch is CancellationError {
            return
        } catch {
            print("[Couple] link status 조회 실패: \(error)")
            state = .notPaired
        }
    }

    /// 공동 (Us) 캘린더 색 저장 (#245 · #392). 화면은 바로 새 색으로 바꾸고 (optimistic), 저장에 실패하면
    /// 이전 색으로 되돌리며 [saveError] 를 띄운다.
    ///
    /// - Parameter colorID: 새 색 id (프리셋 id 또는 `#RRGGBB`).
    func updateUsColor(_ colorID: String) async {
        guard case let .paired(partner, previous) = state else { return }
        state = .paired(partner: partner, usColorID: colorID)
        saveError = nil
        do {
            try await couples.updateUsCalendarColor(colorID)
            NotificationCenter.default.post(name: .linkerCoupleDidChange, object: nil)
        } catch {
            print("[Couple] us 색 저장 실패: \(error)")
            if case let .paired(currentPartner, _) = state {
                state = .paired(partner: currentPartner, usColorID: previous)
            }
            saveError = "색상 저장에 실패했어요. 잠시 후 다시 시도해주세요."
        }
    }

    #if DEBUG
    /// 미리보기 · 화면 확인용 — 상태를 바로 지정한다.
    ///
    /// - Parameter state: 지정할 상태.
    func setPreviewState(_ state: State) {
        self.state = state
        isPreview = true
    }

    /// 미리보기 상태면 조회를 건너뛴다.
    @ObservationIgnored private var isPreview = false
    #endif
}

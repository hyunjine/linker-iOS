import Foundation
import Observation

/// 내 초대코드 화면 상태. 진입 시 내 커플을 만들거나 (없으면) 조회한다. Kotlin `CoupleInviteCodeViewModel.kt` 이식.
@MainActor
@Observable
final class CoupleInviteCodeModel {

    /// 화면 상태.
    enum State: Equatable {
        /// 조회 중. Kotlin 과 같이 조회 실패 시에도 이 상태로 남는다 (코드 자리에 "…").
        case loading
        /// 파트너 미합류 — 초대코드 표시 · 복사 · 공유.
        case solo(code: String)
        /// 이미 파트너와 연결됨 — 코드 대신 안내.
        case paired
    }

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    @ObservationIgnored private let couples: CouplesRepository

    /// - Parameter couples: 커플 생성 · 조회에 쓸 Repository.
    nonisolated init(couples: CouplesRepository = CouplesRepository()) {
        self.couples = couples
    }

    /// 내 커플을 만들거나 조회해 상태를 정한다. 합류 여부는 `couples.linked_at` 으로 판정. 이미 확정됐으면 다시 부르지 않는다.
    func load() async {
        guard state == .loading else { return }
        #if DEBUG
        if isPreview { return }
        #endif
        do {
            let mine = try await couples.createOrGetMyCouple()
            let couple = try await couples.couple(id: mine.id)
            let linked = couple?.isLinked ?? false
            let code = couple?.inviteCode ?? mine.inviteCode
            print("[Couple] couple id=\(mine.id) linked=\(linked)")
            state = linked ? .paired : .solo(code: code)
        } catch is CancellationError {
            return
        } catch {
            print("[Couple] createOrGetMyCouple 실패: \(error)")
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

import Foundation
import Observation

/// 화면 이동 상태의 단일 출처. 최상위 단계 · 스택 · 시트 · 드로어를 갖는다.
/// 앱에 하나만 두고 SwiftUI environment 로 주입한다 (`@Environment(AppRouter.self)`).
///
/// 화면은 이동을 직접 하지 않고 이 타입의 메서드만 부른다 — 예: `router.push(.search)`, `router.present(.dayDetail(date:))`.
@MainActor
@Observable
final class AppRouter {

    /// 현재 최상위 단계.
    private(set) var phase: RootPhase = .authGate

    /// 현재 단계의 NavigationStack 경로. 뒤로 버튼 · 스와이프도 이 값을 바꾸므로, 줄어들 때마다
    /// 잠시 내려 둔 시트 (``pushOverSheet(_:)``) 를 다시 띄울지 확인한다.
    var path: [AppRoute] = [] {
        didSet { restoreSuspendedSheetIfNeeded() }
    }

    /// 떠 있는 시트. nil 이면 없음.
    var sheet: AppSheet?

    /// 화면을 쌓느라 잠시 내려 둔 시트와, 그때의 스택 깊이 (#563). 스택이 그 깊이로 돌아오면 다시 띄운다.
    private(set) var suspendedSheet: SuspendedSheet?

    /// 메인 드로어 열림 여부.
    var isDrawerOpen = false

    /// 이번 로그인에서 부트스트랩 라우팅을 마쳤는지 (#424). 토큰 갱신 등으로 로그인 상태가 다시 흘러와도
    /// 보던 화면을 갈아엎지 않도록 1회만 라우팅한다. 로그아웃 시 false 로 되돌린다.
    var bootstrapped = false

    /// 최상위 단계를 바꾼다. 스택 · 시트 · 드로어는 모두 닫힌다.
    ///
    /// - Parameter phase: 이동할 단계.
    func enter(_ phase: RootPhase) {
        suspendedSheet = nil
        path.removeAll()
        sheet = nil
        isDrawerOpen = false
        self.phase = phase
    }

    /// 온보딩을 마쳤을 때 등 — 쌓인 스택을 버리고 메인 단계로 간다.
    func goHome() {
        enter(.main)
    }

    /// 로그아웃 처리. 부트스트랩 플래그를 되돌리고 로그인 게이트로 간다.
    func resetToAuthGate() {
        bootstrapped = false
        if phase != .authGate { enter(.authGate) }
    }

    /// 현재 단계 스택에 화면을 쌓는다. 드로어가 열려 있으면 닫는다.
    ///
    /// - Parameter route: 쌓을 화면.
    func push(_ route: AppRoute) {
        isDrawerOpen = false
        path.append(route)
    }

    /// 떠 있는 시트를 잠시 내리고 화면을 쌓는다 (#563). 쌓은 화면에서 돌아오면 (저장 · 뒤로 · 스와이프 · 삭제)
    /// 같은 시트를 다시 띄운다. 시트가 없으면 ``push(_:)`` 와 같다.
    ///
    /// - Parameter route: 쌓을 화면.
    func pushOverSheet(_ route: AppRoute) {
        if let sheet {
            suspendedSheet = SuspendedSheet(sheet: sheet, depth: path.count)
            self.sheet = nil
        }
        push(route)
    }

    /// 스택 맨 위 화면을 닫는다. 비어 있으면 아무것도 하지 않는다.
    func pop() {
        _ = path.popLast()
    }

    /// 스택을 모두 닫고 단계 루트로 돌아간다.
    func popToRoot() {
        path.removeAll()
    }

    /// 시트를 띄운다.
    ///
    /// - Parameter sheet: 띄울 시트.
    func present(_ sheet: AppSheet) {
        suspendedSheet = nil
        isDrawerOpen = false
        self.sheet = sheet
    }

    /// 떠 있는 시트를 닫는다.
    /// 잠시 내려 둔 시트가 있으면 그것도 버린다 — 돌아와도 다시 띄우지 않는다.
    func dismissSheet() {
        suspendedSheet = nil
        sheet = nil
    }

    /// 스택이 시트를 내려 둔 깊이까지 돌아왔으면 그 시트를 다시 띄운다.
    private func restoreSuspendedSheetIfNeeded() {
        guard let suspendedSheet, path.count <= suspendedSheet.depth else { return }
        self.suspendedSheet = nil
        sheet = suspendedSheet.sheet
    }

    /// 메인 드로어를 연다.
    func openDrawer() {
        isDrawerOpen = true
    }

    /// 메인 드로어를 닫는다.
    func closeDrawer() {
        isDrawerOpen = false
    }
}

/// ``AppRouter/pushOverSheet(_:)`` 가 잠시 내려 둔 시트.
struct SuspendedSheet: Equatable, Sendable {
    /// 다시 띄울 시트.
    let sheet: AppSheet
    /// 시트를 내릴 때의 스택 깊이. 스택이 이 깊이 이하로 줄면 다시 띄운다.
    let depth: Int
}

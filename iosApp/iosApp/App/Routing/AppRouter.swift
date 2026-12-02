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

    /// 현재 단계의 NavigationStack 경로.
    var path: [AppRoute] = []

    /// 떠 있는 시트. nil 이면 없음.
    var sheet: AppSheet?

    /// 메인 드로어 열림 여부.
    var isDrawerOpen = false

    /// 이번 로그인에서 부트스트랩 라우팅을 마쳤는지 (#424). 토큰 갱신 등으로 로그인 상태가 다시 흘러와도
    /// 보던 화면을 갈아엎지 않도록 1회만 라우팅한다. 로그아웃 시 false 로 되돌린다.
    var bootstrapped = false

    /// 최상위 단계를 바꾼다. 스택 · 시트 · 드로어는 모두 닫힌다.
    ///
    /// - Parameter phase: 이동할 단계.
    func enter(_ phase: RootPhase) {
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
        isDrawerOpen = false
        self.sheet = sheet
    }

    /// 떠 있는 시트를 닫는다.
    func dismissSheet() {
        sheet = nil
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

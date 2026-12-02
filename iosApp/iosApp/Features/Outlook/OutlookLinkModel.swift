import Foundation
import Observation
import SwiftUI

/// Outlook 재택 연동 (#242) 의 앱 전역 상태 · 동작. Kotlin `App.kt` 의 Outlook 블록 + `OutlookLinkState` 이식.
///
/// 앱에 하나만 두고 environment 로 주입한다 (`LinkerApp`). 더보기의 ``OutlookSettingsSection`` 이 상태를 그리고
/// 연결 · 이름 변경 · 해제를 부르며, ``OutlookAutoSync`` 가 로그인 확정 · 포그라운드 복귀 때 동기화한다.
@MainActor
@Observable
final class OutlookLinkModel {

    /// 연결된 계정 이메일. nil 이면 미연결.
    private(set) var email: String?
    /// 팀 캘린더에 쓰는 내 이름. nil 이면 미설정 (동기화 안 함).
    private(set) var teamName: String?
    /// 로그인 · 동기화 · 해제 진행 중.
    private(set) var busy = false
    /// 마지막 실패 안내 문구. nil 이면 없음.
    private(set) var error: String?
    /// 미러가 바뀌었을 수 있는 시점 (sync 성공 · 해제) 마다 1 씩 오른다. 캘린더 화면 (#450) 이 관찰해 일정을 다시 불러온다
    /// (Kotlin `scheduleRefreshTick`).
    private(set) var mirrorRevision = 0

    @ObservationIgnored private let auth: OutlookAuthClient
    @ObservationIgnored private let sync: OutlookSyncService
    @ObservationIgnored private let users: UsersRepository
    /// 서버에 "Outlook 연동됨" 을 이번 실행에서 이미 표시했는지 (#420). sync 마다 쓰지 않도록.
    @ObservationIgnored private var connectedMarked = false
    /// 마지막 자동 sync 시각. 콜드 스타트 · 포그라운드 복귀 sync 가 겹치지 않게.
    @ObservationIgnored private var lastAutoSync: ContinuousClock.Instant?

    /// 포그라운드 복귀 sync 최소 간격.
    static let resumeSyncInterval: Duration = .seconds(60)

    /// - Parameters:
    ///   - auth: MSAL 클라이언트. nil 이면 ``OutlookAuthClient/shared``.
    ///   - sync: 미러 동기화 서비스. nil 이면 ``OutlookSyncService/shared``.
    ///   - users: `outlook_connected_at` 표시용.
    init(
        auth: OutlookAuthClient? = nil,
        sync: OutlookSyncService? = nil,
        users: UsersRepository = UsersRepository()
    ) {
        self.auth = auth ?? .shared
        self.sync = sync ?? .shared
        self.users = users
        self.teamName = OutlookLocal.teamName
    }

    // MARK: - 자동 동기화

    /// 로그인 확정 시 호출. 저장된 MSAL 계정을 상태에 반영하고, 연결돼 있으면 동기화한다.
    /// MSAL · Graph · 네트워크 오류는 삼킨다 — 앱 진입 흐름을 막지 않도록.
    func handleAuthenticated() async {
        email = await auth.currentAccount()?.email
        guard email != nil else { return }
        lastAutoSync = .now
        await syncNow()
    }

    /// 앱이 다시 앞으로 올 때 호출. 로그인 · 연결 상태이고 마지막 자동 sync 후 1분이 지났으면 동기화한다.
    ///
    /// - Parameter isAuthenticated: 지금 로그인 상태인지.
    func handleBecameActive(isAuthenticated: Bool) {
        let recent = lastAutoSync.map { ContinuousClock.now - $0 < Self.resumeSyncInterval } ?? false
        guard !recent, isAuthenticated, email != nil else { return }
        lastAutoSync = .now
        Task { await syncNow() }
    }

    // MARK: - 더보기 동작

    /// Outlook 로그인 → 이름이 있으면 바로 첫 동기화. 실패 · 취소는 안내 문구로.
    func connect() async {
        busy = true
        error = nil
        switch await auth.login() {
        case let .success(account, _):
            email = account.email
            // 이름이 없으면 더보기가 입력 시트를 띄우고, 저장 시 동기화.
            if teamName != nil, !(await syncNow()) {
                error = "재택 일정을 가져오지 못했어요. 앱을 다시 열면 재시도해요."
            }
        case .cancelled:
            break
        case let .failure(reason):
            print("[Outlook] login 실패: \(reason)")
            error = "Outlook 에 연결하지 못했어요. 회사 계정으로 다시 시도해 주세요."
        }
        busy = false
    }

    /// 팀 캘린더 이름 저장 → 그 이름으로 다시 동기화.
    ///
    /// - Parameter name: 새 이름 (trim 된 값).
    func changeTeamName(_ name: String) async {
        OutlookLocal.teamName = name
        teamName = OutlookLocal.teamName
        busy = true
        error = nil
        if !(await syncNow()) {
            error = "재택 일정을 가져오지 못했어요. TeamAIVN 캘린더가 공유돼 있는지 확인해 주세요."
        }
        busy = false
    }

    /// MSAL 계정 삭제 + 재택 미러 삭제 (파트너 화면에서도 사라짐) + 서버 연동 표시 해제 (주기 push 중단, #420).
    func disconnect() async {
        busy = true
        error = nil
        do {
            try await sync.disconnect()
            OutlookLocal.teamName = nil
            email = nil
            teamName = nil
            busy = false
            mirrorRevision += 1
            connectedMarked = false
            await users.setOutlookConnected(false)  // 실패해도 해제 흐름은 그대로 (로그만)
        } catch {
            print("[Outlook] disconnect 실패: \(error)")
            busy = false
            self.error = "연결을 해제하지 못했어요. 잠시 후 다시 시도해 주세요."
        }
    }

    // MARK: - 내부

    /// 기본 범위 재택 미러 동기화. 오류는 삼키고 로그만. 성공하면 캘린더 재조회 신호 + 서버에 연동 표시
    /// (`outlook_connected_at` → 30분 주기 silent push 대상, #420).
    ///
    /// - Returns: sync 를 실제로 마쳤는지 (no-op · 오류면 false).
    @discardableResult
    private func syncNow() async -> Bool {
        let range = OutlookSyncService.defaultRange()
        let synced: Bool
        do {
            synced = try await sync.syncRange(from: range.from, to: range.to) != nil
        } catch {
            print("[Outlook] sync 실패: \(error)")
            synced = false
        }
        if synced {
            mirrorRevision += 1
            if !connectedMarked {
                connectedMarked = true
                // 표시 실패는 연동 흐름과 무관 — 다음 실행에서 다시 시도.
                Task { if !(await users.setOutlookConnected(true)) { connectedMarked = false } }
            }
        }
        return synced
    }
}

#if DEBUG
extension OutlookLinkModel {
    /// 미리보기 · DEBUG 화면 확인용 상태 주입.
    ///
    /// - Parameters:
    ///   - email: 연결된 이메일.
    ///   - teamName: 팀 캘린더 이름.
    ///   - error: 안내 문구.
    func debugSet(email: String?, teamName: String?, error: String? = nil) {
        self.email = email
        self.teamName = teamName
        self.error = error
    }
}
#endif

/// 로그인 확정 · 포그라운드 복귀 때 ``OutlookLinkModel`` 의 자동 동기화를 거는 modifier. `LinkerApp` 루트에 붙인다.
/// Kotlin `App.kt` 의 `LaunchedEffect(status)` · `LifecycleResumeEffect` 대응.
struct OutlookAutoSync: ViewModifier {
    /// 세션 상태.
    let session: SessionManager
    /// Outlook 연동 상태.
    let outlook: OutlookLinkModel

    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .task(id: session.status.kind) {
                guard session.status.kind == .authenticated else { return }
                await outlook.handleAuthenticated()
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                outlook.handleBecameActive(isAuthenticated: session.status.kind == .authenticated)
            }
    }
}

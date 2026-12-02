import Foundation
import Observation
import Supabase

/// 로그인 세션의 단일 출처. supabase-swift auth 이벤트를 [status] 로 노출하고,
/// 조회 전 세션 확인 ([awaitUsableSession]) · 서버까지 확인하는 세션 검사 ([checkHealth]) ·
/// 포그라운드 복귀 처리 ([handleBecameActive]) 를 제공한다.
///
/// Kotlin `SessionReadiness.kt` · `SessionHealth.kt` · `AuthActions.kt` (clearLocalSession · restartSessionAutoRefresh) 이식.
/// 앱에 하나만 두고 SwiftUI environment 로 주입한다 (`@Environment(SessionManager.self)`).
@MainActor
@Observable
final class SessionManager {

    /// 현재 세션 상태. 앱 시작 직후 `.initializing` → 저장 세션 복원이 끝나면 `.authenticated` / `.notAuthenticated`.
    private(set) var status: SessionStatus = .initializing

    /// 현재 로그인 유저 id. 세션이 없으면 nil.
    var currentUserID: UUID? {
        if case let .authenticated(session) = status { return session.user.id }
        return nil
    }

    @ObservationIgnored private let auth: AuthClient
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    @ObservationIgnored private var statusWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    @ObservationIgnored private var lastResumeCheck: ContinuousClock.Instant?
    @ObservationIgnored private var resumeCheckTask: Task<Void, Never>?

    /// 세션 관리자를 만들고 곧바로 auth 이벤트 구독을 시작한다.
    ///
    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.auth = client.auth
        listenTask = Task { [weak self, auth] in
            for await (event, session) in auth.authStateChanges {
                guard let self else { return }
                self.apply(event: event, session: session)
            }
        }
    }

    deinit {
        listenTask?.cancel()
    }

    // MARK: - 조회 전 세션 확인

    /// 세션이 "로그인됨" 또는 "로그아웃" 으로 확정될 때까지 기다린다 (#367 · #422).
    /// 로그인됨이어도 토큰이 곧 만료되면 먼저 갱신한다 (백그라운드에서 깨어나 자동 갱신이 못 돈 경우).
    /// 데이터 조회 (특히 위젯 · silent push 처럼 화면 밖) 직전에 호출해 "세션 없음" 이 "빈 결과" 로 보이지 않게 거른다.
    ///
    /// - Parameters:
    ///   - timeout: 세션 확정을 기다리는 최대 시간. 넘기면 `.unavailable`.
    ///   - expiryMargin: 이 시간 (초) 안에 만료될 토큰은 조회 전에 갱신.
    ///   - logTag: 로그 prefix (예: "Widget", "Main").
    /// - Returns: 판정 결과.
    func awaitUsableSession(
        timeout: Duration = SessionPolicy.defaultWaitTimeout,
        expiryMargin: TimeInterval,
        logTag: String
    ) async -> SessionReadiness {
        let resolved = await withTimeout(timeout) { [weak self] () async -> SessionStatus in
            await self?.resolvedStatus() ?? .initializing
        }
        switch resolved {
        case .notAuthenticated:
            return .loggedOut
        case let .authenticated(session):
            if SessionPolicy.isSessionFresh(expiresAt: session.expiresAt, margin: expiryMargin) { return .ready }
            if let current = auth.currentSession,
               SessionPolicy.isSessionFresh(expiresAt: current.expiresAt, margin: expiryMargin) {
                return .ready
            }
            do {
                // 같은 refresh token 의 동시 갱신은 supabase-swift 가 하나로 합친다.
                try await auth.refreshSession()
                return .ready
            } catch {
                print("[\(logTag)] 토큰 갱신 실패: \(error)")
                return .unavailable
            }
        case .initializing, nil:
            print("[\(logTag)] 세션 확정 대기 시간 초과")
            return .unavailable
        }
    }

    // MARK: - 세션 검사 (#437)

    /// 세션이 실제로 쓸 수 있는지 서버까지 확인한다. 포그라운드 복귀 · 부트스트랩 폴백에서 사용.
    ///
    /// - 복원 중이면 끝날 때까지 대기. 로그아웃이면 `.gone`.
    /// - 토큰이 만료 전이면 `GET /user` 로 서버가 받아주는지 확인. 거부 (401 · 403 등) 면 시계 오차일 수도 있으니
    ///   바로 로그아웃하지 않고 refresh 로 최종 판정.
    /// - 토큰이 만료 · 만료 임박이거나 위에서 거부되면 refresh. refresh token 이 거부되면 `.gone`.
    ///
    /// 판정만 하고 세션을 지우지 않는다 — `.gone` 처리 ([clearLocalSession]) 는 호출부 몫.
    ///
    /// - Parameters:
    ///   - timeout: 전체 검사 최대 시간. 넘기면 `.unknown`.
    ///   - expiryMargin: 이 시간 (초) 안에 만료될 토큰은 서버 확인 대신 바로 갱신한다.
    ///   - logTag: 로그 prefix (예: "Resume", "Boot").
    /// - Returns: 판정 결과.
    func checkHealth(
        timeout: Duration = SessionPolicy.defaultWaitTimeout,
        expiryMargin: TimeInterval = SessionPolicy.checkExpiryMargin,
        logTag: String
    ) async -> SessionHealth {
        let result = await withTimeout(timeout) { [weak self] () async -> SessionHealth in
            await self?.checkHealthNow(expiryMargin: expiryMargin, logTag: logTag) ?? .unknown
        }
        guard let result else {
            print("[\(logTag)] 세션 검사 시간 초과 — 판단 보류")
            return .unknown
        }
        return result
    }

    /// [checkHealth] 본체 (타임아웃 없음).
    ///
    /// - Parameters:
    ///   - expiryMargin: 이 시간 (초) 안에 만료될 토큰은 서버 확인 대신 바로 갱신한다.
    ///   - logTag: 로그 prefix.
    /// - Returns: 판정 결과.
    private func checkHealthNow(expiryMargin: TimeInterval, logTag: String) async -> SessionHealth {
        let session: Session
        switch await resolvedStatus() {
        case .notAuthenticated: return .gone
        case .initializing: return .unknown  // 취소됨
        case let .authenticated(s): session = s
        }

        if SessionPolicy.isSessionFresh(expiresAt: session.expiresAt, margin: expiryMargin) {
            do {
                _ = try await auth.user(jwt: session.accessToken)
                return .valid
            } catch is CancellationError {
                return .unknown
            } catch {
                let code = SessionPolicy.statusCode(of: error)
                guard SessionPolicy.isSessionRejection(statusCode: code) else {
                    print("[\(logTag)] 세션 확인 실패 (일시 오류로 보고 유지): \(error)")
                    return .unknown
                }
                print("[\(logTag)] 서버가 토큰을 거부 (\(code ?? -1)) — refresh 로 최종 판정")
            }
        } else {
            print("[\(logTag)] 토큰 만료 · 만료 임박 — refresh")
        }

        // 기다리는 동안 다른 곳에서 이미 갱신했으면 (토큰이 바뀌고 만료 전) 그대로 사용.
        guard let current = auth.currentSession else {
            return status == .notAuthenticated ? .gone : .unknown
        }
        if current.accessToken != session.accessToken,
           SessionPolicy.isSessionFresh(expiresAt: current.expiresAt, margin: expiryMargin) {
            return .valid
        }
        do {
            try await auth.refreshSession()
            return .valid
        } catch {
            let health = SessionPolicy.healthOfRefreshFailure(statusCode: SessionPolicy.statusCode(of: error))
            print("[\(logTag)] 토큰 갱신 실패 → \(health): \(error)")
            return health
        }
    }

    // MARK: - 포그라운드 복귀

    /// 앱이 다시 활성화될 때 호출 (scenePhase `.active`). 세션이 확실히 사라졌으면 로컬 세션을 지워
    /// `.notAuthenticated` → 로그인으로 보내고, 유효 · 판단 불가면 보던 화면을 유지하며 자동 갱신을 다시 건다 (#437).
    ///
    /// - Parameter bootstrapped: 이번 로그인에서 부트스트랩 라우팅을 마쳤는지. 아니면 부트스트랩이 세션을 다루므로 건너뛴다.
    func handleBecameActive(bootstrapped: Bool) {
        let since = lastResumeCheck.map { ContinuousClock.now - $0 }
        guard SessionPolicy.shouldCheckOnResume(
            bootstrapped: bootstrapped,
            sinceLastCheck: since,
            minInterval: SessionPolicy.resumeCheckInterval
        ), resumeCheckTask == nil else { return }

        lastResumeCheck = .now
        resumeCheckTask = Task { [weak self] in
            guard let self else { return }
            defer { self.resumeCheckTask = nil }
            print("[Resume] 세션 검사 시작 (status = \(self.status.kind))")
            let health = await self.checkHealth(logTag: "Resume")
            print("[Resume] 세션 검사 결과 = \(health)")
            switch health {
            case .gone:
                if self.status != .notAuthenticated {
                    await self.clearLocalSession(reason: "포그라운드 복귀 — 세션 소멸 (refresh token 거부)")
                }
            case .valid, .unknown:
                self.restartAutoRefresh()
            }
        }
    }

    // MARK: - 세션 조작

    /// 서버에서 이미 무효가 된 세션을 로컬에서만 지운다 (#437). → `.notAuthenticated` → 로그인 화면.
    /// supabase-swift 의 `signOut(scope: .local)` 은 서버 호출 전에 로컬 세션을 먼저 지우므로 오프라인에서도 정리된다.
    ///
    /// - Parameter reason: 로그에 남길 정리 사유.
    func clearLocalSession(reason: String) async {
        print("[Auth] 로컬 세션 정리: \(reason)")
        do {
            try await auth.signOut(scope: .local)
        } catch {
            print("[Auth] 로컬 세션 정리 중 서버 호출 실패 (로컬은 정리됨): \(error)")
        }
    }

    /// 사용자가 직접 로그아웃. 서버 세션까지 무효화한다 (실패해도 로컬 세션은 지워진다).
    func signOut() async {
        do {
            try await auth.signOut()
        } catch {
            print("[Auth] signOut 서버 호출 실패 (로컬은 정리됨): \(error)")
        }
    }

    /// 자동 토큰 갱신을 다시 건다. 세션이 없으면 아무것도 하지 않는다.
    func restartAutoRefresh() {
        guard case .authenticated = status else { return }
        Task { [auth] in await auth.startAutoRefresh() }
    }

    // MARK: - 내부

    /// auth 이벤트 → [status]. 비밀번호 재설정 이벤트는 세션 상태를 바꾸지 않는다.
    ///
    /// - Parameters:
    ///   - event: supabase-swift auth 이벤트.
    ///   - session: 이벤트와 함께 온 세션. 로그아웃이면 nil.
    private func apply(event: AuthChangeEvent, session: Session?) {
        guard event != .passwordRecovery else { return }
        let next: SessionStatus = session.map { .authenticated($0) } ?? .notAuthenticated
        print("[Auth] \(event.rawValue) → \(next.kind)")
        status = next
        let waiters = statusWaiters
        statusWaiters.removeAll()
        waiters.values.forEach { $0.resume() }
    }

    /// `.initializing` 이 끝날 때까지 기다린 뒤 상태를 돌려준다. 취소되면 그 시점 상태 (`.initializing` 일 수 있음).
    ///
    /// - Returns: 확정된 세션 상태.
    private func resolvedStatus() async -> SessionStatus {
        while status == .initializing, !Task.isCancelled {
            await waitForStatusChange()
        }
        return status
    }

    /// 다음 상태 변경까지 대기. 작업이 취소되면 즉시 깨어난다.
    private func waitForStatusChange() async {
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled {
                    continuation.resume()
                } else {
                    statusWaiters[id] = continuation
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.statusWaiters.removeValue(forKey: id)?.resume()
            }
        }
    }
}

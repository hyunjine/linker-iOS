import Foundation

/// 부트스트랩 (스플래시 → 첫 화면) 시점에 확인한 내 프로필 상태 (#424). Kotlin `BootstrapProfile.kt` 이식.
/// "조회 실패" 와 "정말 미완성" 을 구분하려고 [unknown] 을 따로 둔다.
enum BootstrapProfileState: Sendable {
    /// `profile_completed_at` 이 채워진 프로필 확인.
    case completed
    /// row 는 조회됐지만 미완성이거나, 조회 성공인데 row 자체가 없음 — 온보딩 필요가 확정.
    case incomplete
    /// 네트워크 · 서버 오류 · 타임아웃으로 확인 못함. 미완성으로 취급하지 않는다.
    case unknown
}

/// 부트스트랩이 고를 수 있는 첫 화면. [login] 은 세션이 확실히 사라진 경우 (#437) — 라우팅 대신 로컬 세션을 지운다.
enum BootstrapDestination: Sendable {
    case main
    case profileSetup
    case login
}

/// 로그인 확정 직후 첫 화면을 정한다. 순수 판정 함수 + 재시도 조회로 나눠 판정 규칙은 테스트할 수 있게 둔다.
struct AppBootstrapper: Sendable {

    /// 시도 간 대기. 개수 + 1 = 총 시도 횟수 (3회).
    static let profileRetryBackoff: [Duration] = [.milliseconds(500), .milliseconds(1_000)]

    /// 시도 1회 타임아웃. 최악의 경우 3 × 2s + 1.5s ≈ 7.5s 안에 판정이 끝난다.
    static let profileAttemptTimeout: Duration = .seconds(2)

    /// 부트스트랩 폴백 세션 검사 최대 시간. 프로필 재시도 뒤라 짧게 — 넘기면 Main.
    static let sessionCheckTimeout: Duration = .seconds(5)

    private let users: UsersRepository

    /// - Parameter users: 프로필 조회에 쓸 Repository.
    init(users: UsersRepository = UsersRepository()) {
        self.users = users
    }

    /// 로그인 완료 시 진입할 단계를 정한다.
    /// - 프로필 미완성 → 프로필 설정 / 완성 → 메인 (커플 연결은 드로어에서 언제든지).
    /// - 프로필을 끝내 확인 못하면 세션을 검사해, 세션이 확실히 사라졌으면 로컬 세션을 지우고 nil
    ///   (`.notAuthenticated` 흐름이 로그인으로 보냄), 아니면 메인 (오프라인에서 로그인으로 튕기지 않도록).
    ///
    /// - Parameter session: 세션 검사 · 정리에 쓸 세션 관리자.
    /// - Returns: 진입할 단계. nil 이면 라우팅하지 않는다.
    @MainActor
    func decideTarget(session: SessionManager) async -> RootPhase? {
        let state = await fetchProfileState()
        let destination: BootstrapDestination
        if state == .unknown {
            let health = await session.checkHealth(timeout: Self.sessionCheckTimeout, logTag: "Boot")
            print("[Boot] 프로필 확인 실패 — 세션 검사 결과 = \(health)")
            destination = Self.fallback(for: health)
        } else {
            destination = Self.destination(for: state)
        }
        switch destination {
        case .main: return .main
        case .profileSetup: return .profileSetup
        case .login:
            await session.clearLocalSession(reason: "부트스트랩 — 세션 소멸 (refresh token 거부)")
            return nil
        }
    }

    /// 내 프로필 상태를 재시도하며 확정한다. 확정되는 즉시 반환하고, 모든 시도가 실패하면 `.unknown`.
    /// 세션 복원 직후 첫 요청은 토큰 갱신 · 네트워크 준비와 겹쳐 일시적으로 실패할 수 있어 1회 실패로 판단하지 않는다.
    ///
    /// - Returns: 확정된 프로필 상태.
    func fetchProfileState() async -> BootstrapProfileState {
        let attempts = Self.profileRetryBackoff.count + 1
        for attempt in 0..<attempts {
            if attempt > 0 {
                do { try await Task.sleep(for: Self.profileRetryBackoff[attempt - 1]) } catch { return .unknown }
            }
            let users = self.users
            let result = await withTimeout(Self.profileAttemptTimeout) { () async -> Result<UserProfile?, any Error> in
                do { return .success(try await users.myProfile()) } catch { return .failure(error) }
            } ?? .failure(CancellationError())
            let state = Self.profileState(of: result)
            if state != .unknown { return state }
            print("[Boot] myProfile 실패 (\(attempt + 1)/\(attempts))")
        }
        return .unknown
    }

    /// `myProfile()` 1회 결과 → 프로필 상태. 실패는 `.unknown`, 성공 + nil (row 없음) 은 `.incomplete`.
    ///
    /// - Parameter result: 프로필 조회 결과.
    /// - Returns: 프로필 상태.
    static func profileState(of result: Result<UserProfile?, any Error>) -> BootstrapProfileState {
        switch result {
        case let .success(profile): profile?.isCompleted == true ? .completed : .incomplete
        case .failure: .unknown
        }
    }

    /// 프로필 상태 → 첫 화면. 프로필 설정은 미완성이 **확정** 된 경우에만 보낸다. `.unknown` 은 메인
    /// (메인은 자체적으로 로드 · 재시도하고, 스플래시 무한 대기보다 낫다).
    ///
    /// - Parameter state: 확인한 프로필 상태.
    /// - Returns: 첫 화면.
    static func destination(for state: BootstrapProfileState) -> BootstrapDestination {
        switch state {
        case .incomplete: .profileSetup
        case .completed, .unknown: .main
        }
    }

    /// 프로필을 끝내 확인 못했을 때 세션 검사 결과로 첫 화면을 고른다 (#437).
    ///
    /// - Parameter health: 프로필 조회 실패 뒤 확인한 세션 상태.
    /// - Returns: 첫 화면.
    static func fallback(for health: SessionHealth) -> BootstrapDestination {
        switch health {
        case .gone: .login
        case .valid, .unknown: .main
        }
    }
}

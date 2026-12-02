import Foundation
import Observation

/// 로그인 화면 상태. 소셜 로그인 버튼 탭을 처리한다. Kotlin `LoginViewModel.kt` 이식.
///
/// 로그인 성공 뒤 화면 이동은 하지 않는다 — 세션이 `.authenticated` 로 바뀌면 `RootView` 부트스트랩이 다음 단계로 보낸다.
/// 소셜 로그인 실패 · 취소는 Kotlin 과 같이 로그만 남기고 화면에 표시하지 않는다.
@MainActor
@Observable
final class LoginModel {

    /// 진행 중인 로그인. 버튼 연타로 요청이 겹치지 않게 막는다.
    private(set) var inFlight: Provider?

    /// DEBUG 이메일 로그인 실패 사유. 시트에 빨간 글씨로 표시한다.
    private(set) var debugError: String?

    /// 로그인 수단.
    enum Provider: Sendable {
        case apple
        case google
        case email
    }

    @ObservationIgnored private let auth: AuthRepository

    /// - Parameter auth: 로그인 호출에 쓸 Repository.
    init(auth: AuthRepository = AuthRepository()) {
        self.auth = auth
    }

    /// Apple 로그인 버튼 탭.
    func signInWithApple() async {
        await run(.apple) { [auth] in
            switch try await AppleSignInProvider.shared.signIn() {
            case let .success(credential): try await auth.signInWithApple(credential)
            case .cancelled: print("[Auth] Apple 로그인 사용자 취소")
            }
        }
    }

    /// Google 로그인 버튼 탭.
    func signInWithGoogle() async {
        await run(.google) { [auth] in
            switch try await GoogleSignInProvider.signIn() {
            case let .success(credential): try await auth.signInWithGoogle(credential)
            case .cancelled: print("[Auth] Google 로그인 사용자 취소")
            }
        }
    }

    /// DEBUG 전용 — 시트에서 받은 email / password 로 로그인한다.
    ///
    /// - Parameters:
    ///   - email: 이메일. 앞뒤 공백은 지운다.
    ///   - password: 비밀번호.
    /// - Returns: 성공 여부. 실패하면 [debugError] 에 사유가 남는다.
    @discardableResult
    func signInWithEmail(_ email: String, password: String) async -> Bool {
        debugError = nil
        var failure: String?
        await run(.email) { [auth] in
            do {
                try await auth.signInWithEmail(email.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            } catch {
                failure = error.localizedDescription.isEmpty ? "로그인 실패" : error.localizedDescription
                throw error
            }
        }
        debugError = failure
        return failure == nil
    }

    /// DEBUG 시트를 닫을 때 오류 문구를 지운다.
    func clearDebugError() {
        debugError = nil
    }

    /// 로그인 작업을 하나 실행한다. 이미 진행 중이면 무시하고, 실패는 로그만 남긴다.
    ///
    /// - Parameters:
    ///   - provider: 로그인 수단.
    ///   - operation: 실제 로그인.
    private func run(_ provider: Provider, operation: () async throws -> Void) async {
        guard inFlight == nil else { return }
        inFlight = provider
        defer { inFlight = nil }
        print("[Auth] \(provider) 로그인 시작")
        do {
            try await operation()
        } catch {
            print("[Auth] \(provider) 로그인 실패: \(error)")
        }
    }
}

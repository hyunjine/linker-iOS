import Foundation
import Supabase

/// 앱이 보는 세션 상태. supabase-swift 의 auth 이벤트 스트림을 `SessionManager` 가 이 값으로 접는다.
///
/// supabase-kt 의 `RefreshFailure` 에 해당하는 상태는 없다 — supabase-swift 는 일시 오류면 세션을 그대로 둔 채
/// 재시도하고 (`authenticated` 유지), 거부 응답이면 세션을 지워 `notAuthenticated` 로 보낸다.
enum SessionStatus: Equatable, Sendable {
    /// 저장된 세션을 아직 불러오는 중 (앱 시작 직후).
    case initializing

    /// 세션 있음. 토큰이 만료됐을 수도 있다 — 조회 전에는 `SessionManager.awaitUsableSession` 으로 거른다.
    case authenticated(Session)

    /// 로그아웃 확정.
    case notAuthenticated

    /// 연관값을 뺀 종류. SwiftUI `.task(id:)` 키로 쓴다 — 토큰 갱신 (같은 종류 재방출) 에 작업이 재시작되지 않도록.
    var kind: Kind {
        switch self {
        case .initializing: .initializing
        case .authenticated: .authenticated
        case .notAuthenticated: .notAuthenticated
        }
    }

    /// [SessionStatus] 의 종류.
    enum Kind: Hashable, Sendable { case initializing, authenticated, notAuthenticated }
}

/// 조회 직전 세션 상태 판정 결과 (`SessionManager.awaitUsableSession`). Kotlin `SessionReadiness` 이식.
enum SessionReadiness: Sendable {
    /// 유효한 (만료 전) 세션으로 조회 가능.
    case ready

    /// 확실히 로그아웃 — 빈 결과가 진짜 "데이터 없음" 이다.
    case loggedOut

    /// 복원 중 · 갱신 실패 · 대기 시간 초과 — 지금 조회하면 "세션 없음" 이 "데이터 없음" 으로 보인다.
    case unavailable
}

/// 세션 검사 (`SessionManager.checkHealth`) 결과 (#437). Kotlin `SessionHealth` 이식.
/// [SessionReadiness] 와 달리 "갱신 실패" 를 일시 오류와 세션 소멸로 나눈다 — 로그아웃 여부를 정해야 하므로.
enum SessionHealth: Sendable {
    /// 쓸 수 있는 세션 — 서버가 토큰을 받아줬거나 방금 갱신에 성공.
    case valid

    /// 세션이 확실히 사라짐 — 로그아웃 상태 · refresh token 거부 (만료 · 폐기 · 유저 삭제). 로그인으로 보내야 한다.
    case gone

    /// 네트워크 · 서버 오류 · 대기 시간 초과로 지금은 판단 불가. 로그아웃하지 않고 보던 화면 유지 (#424).
    case unknown
}

/// 세션 판정에 쓰는 순수 규칙 모음. 상태를 갖지 않아 단위 테스트 대상이다 (Kotlin `SessionHealthTest` 대응).
enum SessionPolicy {

    /// 세션 확정을 기다리는 기본 최대 시간. silent push 실행 한도 (~30초) 안에 끝나도록.
    static let defaultWaitTimeout: Duration = .seconds(15)

    /// 세션 검사에서 이 시간 안에 만료될 토큰은 서버 확인 대신 바로 갱신.
    static let checkExpiryMargin: TimeInterval = 60

    /// 포그라운드 복귀 세션 검사 최소 간격. 연속 복귀 · 콜드 스타트 직후 중복 검사를 막는다.
    static let resumeCheckInterval: Duration = .seconds(30)

    /// 일시 오류로 보는 4xx — 요청 타임아웃 · rate limit. 세션 자체의 문제가 아니다.
    private static let transientClientErrorCodes: Set<Int> = [408, 429]

    /// 토큰이 [now] + [margin] 이후에 만료되면 그대로 써도 되는 세션.
    ///
    /// - Parameters:
    ///   - expiresAt: access token 만료 시각 (UNIX timestamp, `Session.expiresAt`).
    ///   - now: 현재 시각.
    ///   - margin: 이 시간 (초) 안에 만료될 토큰은 미리 갱신해야 하는 것으로 본다.
    /// - Returns: 그대로 써도 되면 true.
    static func isSessionFresh(expiresAt: TimeInterval, now: Date = Date(), margin: TimeInterval) -> Bool {
        expiresAt > now.timeIntervalSince1970 + margin
    }

    /// Auth 서버 응답 코드가 "이 세션은 더 이상 유효하지 않다" 는 확정 응답인지.
    /// refresh token 거부는 400, 토큰 · 세션 거부는 401 · 403 으로 온다. 5xx · 네트워크 오류 (코드 없음) · 408 · 429 는 일시 오류.
    ///
    /// - Parameter statusCode: HTTP 상태 코드. 응답을 못 받은 (네트워크) 오류면 nil.
    /// - Returns: 세션 거부로 확정이면 true.
    static func isSessionRejection(statusCode: Int?) -> Bool {
        guard let statusCode else { return false }
        return (400...499).contains(statusCode) && !transientClientErrorCodes.contains(statusCode)
    }

    /// refresh 요청 실패 → 세션 상태. 확정 거부만 `.gone`, 나머지는 `.unknown`.
    ///
    /// - Parameter statusCode: 실패한 refresh 요청의 HTTP 상태 코드. 네트워크 오류면 nil.
    /// - Returns: 판정된 세션 상태.
    static func healthOfRefreshFailure(statusCode: Int?) -> SessionHealth {
        isSessionRejection(statusCode: statusCode) ? .gone : .unknown
    }

    /// 포그라운드 복귀 시 세션 검사를 돌릴지. 부트스트랩 전이면 부트스트랩이 세션을 다루므로 건너뛰고,
    /// 직전 검사 후 [minInterval] 안이면 중복 검사를 건너뛴다.
    ///
    /// - Parameters:
    ///   - bootstrapped: 이번 로그인에서 부트스트랩 라우팅을 마쳤는지.
    ///   - sinceLastCheck: 직전 검사 후 지난 시간. 검사한 적 없으면 nil.
    ///   - minInterval: 이 간격 안의 재검사는 생략.
    /// - Returns: 검사해야 하면 true.
    static func shouldCheckOnResume(bootstrapped: Bool, sinceLastCheck: Duration?, minInterval: Duration) -> Bool {
        guard bootstrapped else { return false }
        guard let sinceLastCheck else { return true }
        return sinceLastCheck >= minInterval
    }

    /// 오류에서 HTTP 상태 코드를 꺼낸다. Auth API 오류만 코드가 있고, 네트워크 오류 등은 nil.
    ///
    /// - Parameter error: supabase-swift 호출이 던진 오류.
    /// - Returns: HTTP 상태 코드. 없으면 nil.
    static func statusCode(of error: any Error) -> Int? {
        if case let AuthError.api(_, _, _, response) = error { return response.statusCode }
        if case AuthError.sessionMissing = error { return 401 }
        return nil
    }
}

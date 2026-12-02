import Foundation
import MSAL
import UIKit

/// 저장된 Outlook 계정 정보 (앱 재시작 후 상태 복원용).
struct OutlookAccount: Equatable, Sendable {
    /// MSAL 이 발급한 안정적인 계정 식별자 (Graph `/me/id` 와는 다름).
    let accountId: String
    /// 사용자의 primary email (`preferred_username` claim). 더보기에 표시.
    let email: String
    /// 사용자 이름 (`name` claim). 없을 수도 있다.
    let displayName: String?
}

/// Outlook (Microsoft Entra ID) 로그인 결과.
///
/// Supabase 로 넘기지 **않는다** — 앱 계정 인증이 아니라 회사 Outlook 캘린더에 접근할 권한 위임을 받는 용도.
enum OutlookAuthResult: Sendable {
    /// 로그인 성공.
    ///
    /// - account: 로그인한 계정.
    /// - accessToken: Graph API Bearer 토큰. 만료되면 ``OutlookAuthClient/accessToken()`` 이 자동 갱신.
    case success(account: OutlookAccount, accessToken: String)
    /// 사용자가 로그인 시트를 닫음. 조용히 무시.
    case cancelled
    /// MSAL · 네트워크 · Azure AD 오류. `reason` 은 개발자 로그용.
    case failure(reason: String)
}

/// Outlook 계정 로그인 · 토큰 발급 (MSAL). Kotlin `OutlookAuthClient` + Swift `OutlookAuthProvider` 이식.
///
/// - `MSALPublicClientApplication` 은 최초 접근 시 lazy 생성 후 재사용 (SDK 권장).
/// - refresh_token 은 MSAL 이 Keychain 에 저장해 앱 재시작 후에도 연동이 유지된다. 앱은 refresh 를 직접 하지 않는다.
/// - 필요한 Graph scope: `Calendars.ReadWrite` · `User.Read` (`offline_access` 는 MSAL 이 자동 요청).
///
/// Info.plist 요구사항:
///   - `CFBundleURLTypes` → scheme `msauth.com.hyunjine.linker` (redirect 복귀용)
///   - `LSApplicationQueriesSchemes` → `msauthv2`, `msauthv3` (MSAL init 검증 통과용. broker 는 아래에서 우회)
///
/// `LinkerApp` 의 `onOpenURL` 에서 `MSALPublicClientApplication.handleMSALResponse(_:sourceApplication:)` 를 불러야 한다.
@MainActor
final class OutlookAuthClient {

    /// 앱 공유 인스턴스. MSAL 캐시는 Keychain 하나라 여러 개 둘 이유가 없다.
    static let shared = OutlookAuthClient()

    /// Azure Portal 앱 등록의 Application (client) ID.
    private let clientId = "7e970034-cbcd-4a89-9e40-0a3dc40024db"

    /// 회사 테넌트 전용 authority (#242). 앱 등록이 단일 테넌트라 `common` 이면 AADSTS50194 로 실패.
    /// 개인 Microsoft 계정은 지원하지 않는다.
    private let authorityUrl = "https://login.microsoftonline.com/2203e2d8-9b7e-4547-bc98-1be950010851"

    /// Redirect URI. Azure 에 등록된 값과 정확히 같아야 한다 (MSAL iOS 기본 형식 `msauth.<bundleId>://auth`).
    private let redirectUri = "msauth.com.hyunjine.linker://auth"

    /// Graph API delegated scopes.
    private let scopes = ["Calendars.ReadWrite", "User.Read"]

    /// SDK 인스턴스 lazy 캐시. 초기화 실패 시 nil — 모든 요청이 조기 실패한다.
    private lazy var application: MSALPublicClientApplication? = {
        do {
            let authority = try MSALAADAuthority(url: URL(string: authorityUrl)!)
            let config = MSALPublicClientApplicationConfig(clientId: clientId, redirectUri: redirectUri, authority: authority)
            return try MSALPublicClientApplication(configuration: config)
        } catch {
            print("[OutlookAuth] MSAL 초기화 실패: \(error)")
            return nil
        }
    }()

    // MARK: - 공개 API

    /// 대화형 로그인. 저장된 계정이 있으면 silent 로 먼저 시도하고, 실패하면 Microsoft 로그인 시트
    /// (ASWebAuthenticationSession) 로 계정 선택 + 동의를 받는다.
    ///
    /// - Returns: 로그인 결과.
    func login() async -> OutlookAuthResult {
        guard let application else { return .failure(reason: "MSAL init 실패") }
        guard let presenter = Self.topViewController() else { return .failure(reason: "no presenting view controller") }
        if let existing = await readCurrentAccount(application),
           let silent = await acquireSilent(application, account: existing) {
            return silent
        }
        return await acquireInteractive(application, presenter: presenter)
    }

    /// 앱 저장소에서 계정을 지운다 (SDK 캐시 · refresh_token 포함). 이후 ``currentAccount()`` 는 nil.
    /// Microsoft 서버 세션은 브라우저에 남아 다음 로그인 때 계정 선택이 빨라진다.
    func signOut() async {
        guard let application, let account = await readCurrentAccount(application) else { return }
        let params = MSALSignoutParameters()
        params.signoutFromBrowser = false
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            application.signout(with: account, signoutParameters: params) { _, error in
                if let error { print("[OutlookAuth] signout 실패: \(error)") }
                continuation.resume()
            }
        }
    }

    /// 저장된 계정 (토큰 발급 없이 로컬 캐시만 조회). 없으면 nil — "연동됨" 여부 판단용.
    ///
    /// - Returns: 저장된 계정.
    func currentAccount() async -> OutlookAccount? {
        guard let application else { return nil }
        return await readCurrentAccount(application)?.toOutlookAccount()
    }

    /// 저장된 계정으로 fresh access_token 을 발급한다. 만료됐으면 MSAL 이 refresh_token 으로 갱신.
    /// refresh_token 도 만료됐거나 계정이 없으면 nil → 호출자는 재로그인 유도. UI 를 띄우지 않는다 (백그라운드 안전).
    ///
    /// - Returns: Graph Bearer 토큰.
    func accessToken() async -> String? {
        guard let application, let account = await readCurrentAccount(application) else { return nil }
        if case let .success(_, token) = await acquireSilent(application, account: account) { return token }
        return nil
    }

    // MARK: - 내부

    /// MSAL 캐시의 현재 계정.
    ///
    /// - Parameter application: MSAL 앱.
    /// - Returns: 계정. 없거나 오류면 nil.
    private func readCurrentAccount(_ application: MSALPublicClientApplication) async -> MSALAccount? {
        let parameters = MSALParameters()
        parameters.completionBlockQueue = DispatchQueue.main
        return await withCheckedContinuation { continuation in
            application.getCurrentAccount(with: parameters) { current, _, error in
                if let error { print("[OutlookAuth] getCurrentAccount 실패: \(error)") }
                continuation.resume(returning: current)
            }
        }
    }

    /// UI 없이 토큰 발급.
    ///
    /// - Parameters:
    ///   - application: MSAL 앱.
    ///   - account: 대상 계정.
    /// - Returns: 성공 결과. 대화형 로그인이 필요하거나 실패하면 nil.
    private func acquireSilent(_ application: MSALPublicClientApplication, account: MSALAccount) async -> OutlookAuthResult? {
        let params = MSALSilentTokenParameters(scopes: scopes, account: account)
        params.completionBlockQueue = DispatchQueue.main
        return await withCheckedContinuation { continuation in
            application.acquireTokenSilent(with: params) { result, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.domain == MSALErrorDomain, nsError.code == MSALError.interactionRequired.rawValue {
                        print("[OutlookAuth] silent 실패 (UI 필요)")
                    } else {
                        print("[OutlookAuth] silent 실패: \(error)")
                    }
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: result?.toOutlookResult())
            }
        }
    }

    /// 로그인 시트로 토큰 발급.
    ///
    /// - Parameters:
    ///   - application: MSAL 앱.
    ///   - presenter: 시트를 띄울 뷰 컨트롤러.
    /// - Returns: 로그인 결과.
    private func acquireInteractive(_ application: MSALPublicClientApplication, presenter: UIViewController) async -> OutlookAuthResult {
        let webParams = MSALWebviewParameters(authPresentationViewController: presenter)
        // Microsoft Authenticator (broker) 가 설치돼 있으면 MSAL 기본값이 broker 로 위임하는데, redirect 복귀가
        // 실패하면 completion 이 영영 안 돌아온다. ASWebAuthenticationSession 을 명시해 broker 를 우회한다.
        webParams.webviewType = .authenticationSession
        let params = MSALInteractiveTokenParameters(scopes: scopes, webviewParameters: webParams)
        params.completionBlockQueue = DispatchQueue.main
        return await withCheckedContinuation { continuation in
            application.acquireToken(with: params) { result, error in
                if let error {
                    let nsError = error as NSError
                    if nsError.domain == MSALErrorDomain, nsError.code == MSALError.userCanceled.rawValue {
                        print("[OutlookAuth] cancelled")
                        continuation.resume(returning: .cancelled)
                    } else {
                        print("[OutlookAuth] interactive 실패: \(error)")
                        continuation.resume(returning: .failure(reason: "\(error)"))
                    }
                    return
                }
                guard let result else {
                    continuation.resume(returning: .failure(reason: "result nil"))
                    return
                }
                print("[OutlookAuth] ok — \(result.account.username ?? "unknown")")
                continuation.resume(returning: result.toOutlookResult())
            }
        }
    }

    /// 지금 화면 맨 위 뷰 컨트롤러 (로그인 시트 presenter).
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

// MARK: - MSAL → 앱 모델

private extension MSALAccount {
    func toOutlookAccount() -> OutlookAccount {
        let claims = accountClaims ?? [:]
        let email = (claims["preferred_username"] as? String) ?? (claims["email"] as? String) ?? (username ?? "")
        return OutlookAccount(accountId: identifier ?? "", email: email, displayName: claims["name"] as? String)
    }
}

private extension MSALResult {
    func toOutlookResult() -> OutlookAuthResult {
        .success(account: account.toOutlookAccount(), accessToken: accessToken)
    }
}

import SwiftUI
import Shared
import GoogleSignIn
import MSAL

/// 앱 진입점. SwiftUI 루트 (`RootView`) 에 세션 · 라우터를 environment 로 주입한다 (#447).
///
/// 아래 Kotlin 브리지 (`import Shared`) 연결은 기능 이슈가 Swift 로 옮길 때까지 유지한다
/// (로그인 #449 · Outlook #455, 최종 제거 #457). 위젯 · 푸시 (#456) 는 Swift (`WidgetSync` · `PushService`) 로 옮겼다.
@main
struct LinkerApp: App {
    // 포그라운드 복귀 시 위젯 갱신 · 기기 등록에 필요.
    @Environment(\.scenePhase) private var scenePhase

    // APNs 토큰 · silent push (자정 위젯 갱신 #194 · Outlook sync #420) 콜백용 얇은 AppDelegate.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// 로그인 세션 상태. 생성 즉시 저장 세션 복원 · auth 이벤트 구독을 시작한다.
    /// 화면 밖 (위젯 · 푸시) 에서도 쓰므로 init 에서 만들어 연결한다.
    @State private var session: SessionManager

    /// 화면 이동 상태.
    @State private var router = AppRouter()

    init() {
        let session = SessionManager()
        _session = State(initialValue: session)

        // Debug 빌드에서만 테스트용 email/password 로그인 UI 를 노출하기 위한 플래그.
        // Release 빌드에는 이 블록이 컴파일되지 않아 enabled=false 유지.
        #if DEBUG
        DebugConfig.shared.enabled = true
        #endif

        // 푸시 · 위젯 (#456): Firebase · 알림 delegate · silent push 처리기 연결. 권한 요청은 body 의 .task 에서.
        PushService.shared.configure(session: session)
        WidgetSync.configure(session: session)
        OutlookSilentPushLegacy.register()  // #455 가 Swift 처리기로 교체

        // Apple Sign-In 브리지. shared 의 AppleLoginClient 가 이 handler 를 호출 → AppleLoginProvider 위임.
        AppleLoginBridge.shared.handler = { callback in
            AppleLoginProvider.shared.signIn { result in
                callback(result)
            }
        }

        // GoogleSignIn 설정. GIDClientID 를 Info.plist 에 중복 저장하지 않고 GoogleService-Info.plist
        // 의 CLIENT_ID 를 그대로 재사용 — Firebase 콘솔에서 Google Auth 켜면 이 값이 자동 채워지므로.
        if let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
           let plist = NSDictionary(contentsOfFile: path),
           let clientID = plist["CLIENT_ID"] as? String {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
            print("[GoogleLogin] configured clientID=\(clientID.prefix(24))…")
        } else {
            print("[GoogleLogin] GoogleService-Info.plist 에 CLIENT_ID 없음 — 재다운로드 필요")
        }

        // Google Sign-In 브리지. shared 의 GoogleLoginClient → GoogleLoginProvider (GIDSignIn).
        GoogleLoginBridge.shared.handler = { callback in
            GoogleLoginProvider.shared.signIn { result in
                callback(result)
            }
        }

        // Outlook (MSAL) 로그인 브리지 — 4개 handler 를 shared 의 OutlookAuthClient 가 호출.
        OutlookAuthBridge.shared.loginHandler = { callback in
            OutlookAuthProvider.shared.signIn { result in callback(result) }
        }
        OutlookAuthBridge.shared.signOutHandler = { callback in
            OutlookAuthProvider.shared.signOut { callback() }
        }
        OutlookAuthBridge.shared.currentAccountHandler = { callback in
            OutlookAuthProvider.shared.currentAccount { account in callback(account) }
        }
        OutlookAuthBridge.shared.accessTokenHandler = { callback in
            OutlookAuthProvider.shared.accessToken { token in callback(token) }
        }

        // Swift Supabase 클라이언트 초기화 트리거 — 설정값 (AppConfig) 누락을 앱 시작 직후 드러낸다.
        // Kotlin 쪽 클라이언트는 남은 브리지가 처음 쓸 때 lazy 초기화된다.
        _ = SupabaseProvider.client
        print("[Supabase] host = \(AppConfig.supabaseURL.host() ?? "?")")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(router)
                // 디자인 시스템 팔레트 (LinkerColor) 는 라이트 전용 — 다크 모드에서도 라이트로 고정 (#448).
                .preferredColorScheme(.light)
                .onOpenURL { url in
                    // 위젯 탭 (`linker://widget/...`, #456) → 메인에서 해당 화면으로.
                    if let link = DeepLink(url: url) {
                        DeepLinkCenter.shared.open(link)
                        return
                    }
                    // 두 provider 중 어느 스킴 콜백이든 각 SDK 가 판단 후 처리.
                    // Google (REVERSED_CLIENT_ID) 도 MSAL (msauth.<bundleId>) 도 통과시켜야 한다.
                    _ = GIDSignIn.sharedInstance.handle(url)
                    _ = MSALPublicClientApplication.handleMSALResponse(
                        url,
                        sourceApplication: nil
                    )
                }
                .task {
                    // 첫 진입 위젯 갱신 (진행 중인 갱신이 있으면 합쳐진다).
                    WidgetSync.requestRefresh()
                    // 알림 권한 요청 (수락하면 APNs 등록 → Firebase 가 FCM 토큰 발급 → delegate 가 user_devices 등록).
                    await PushService.shared.requestAuthorization()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // 첫 진입 · 포그라운드 복귀마다 오늘 위젯 갱신 (로그아웃이면 빈 payload, 세션 미준비면 기존 유지).
                WidgetSync.requestRefresh()
                // 첫 실행엔 토큰 delegate 가 로그인 전에 와서 등록이 빠질 수 있다 — 세션이 있을 때만 실제 등록.
                Task { await PushService.shared.registerCurrentDevice() }
            }
        }
    }
}

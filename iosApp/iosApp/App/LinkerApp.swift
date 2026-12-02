import SwiftUI
import Shared
import GoogleSignIn
import MSAL

/// 앱 진입점. SwiftUI 루트 (`RootView`) 에 세션 · 라우터를 environment 로 주입한다 (#447).
///
/// 아래 Kotlin 브리지 (`import Shared`) 연결은 기능 이슈가 Swift 로 옮길 때까지 유지한다
/// (로그인 #449 · Outlook #455 · 위젯 · 푸시 #456, 최종 제거 #457).
@main
struct LinkerApp: App {
    // 홈화면 · 잠금화면 위젯이 볼 오늘 일정 payload 를 앱이 write.
    // scenePhase 변화 감지에 필요.
    @Environment(\.scenePhase) private var scenePhase

    // SwiftUI @main 은 기본적으로 UIApplicationDelegate 콜백을 못 받음.
    // #194 silent push (자정 위젯 refresh) 처리에 didReceiveRemoteNotification 이
    // 필요해 얇은 AppDelegate 를 붙임.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// 로그인 세션 상태. 생성 즉시 저장 세션 복원 · auth 이벤트 구독을 시작한다.
    @State private var session = SessionManager()

    /// 화면 이동 상태.
    @State private var router = AppRouter()

    init() {
        // Debug 빌드에서만 테스트용 email/password 로그인 UI 를 노출하기 위한 플래그.
        // Release 빌드에는 이 블록이 컴파일되지 않아 enabled=false 유지.
        #if DEBUG
        DebugConfig.shared.enabled = true
        #endif

        // FCM: FirebaseApp.configure + Messaging/UNUserNotificationCenter delegate 세팅.
        // 실제 알림 권한 요청은 아래 onAppear 에서 (앱 UI 뜬 뒤에 물어보는 게 UX 상 자연스러움).
        LinkerPushBridge.shared.configure()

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

        // shared → 위젯 refresh 브리지. 스케줄 CRUD 성공 후 CreateScheduleViewModel /
        // MainViewModel.toggleTaskDone 이 이 handler 를 호출 → 앱이 foreground 에 있어도 즉시 반영.
        WidgetBridge.shared.handler = { WidgetSync.refresh() }

        // shared → FCM device 등록 브리지 (#317). shared App.kt 의 LaunchedEffect(status) 가
        // SessionStatus.Authenticated 진입 시 ensureCurrentDeviceRegistered() 호출 → 여기서
        // 위임해 캐시된 FCM 토큰을 user_devices 에 upsert. 한 앱 세션 안 계정 스왑 케이스
        // (test1 로그아웃 → test2 로그인) 커버.
        PushBridge.shared.handler = { LinkerPushBridge.shared.ensureFcmTokenRegistered() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(router)
                // 디자인 시스템 팔레트 (LinkerColor) 는 라이트 전용 — 다크 모드에서도 라이트로 고정 (#448).
                .preferredColorScheme(.light)
                .onOpenURL { url in
                    // 두 provider 중 어느 스킴 콜백이든 각 SDK 가 판단 후 처리.
                    // Google (REVERSED_CLIENT_ID) 도 MSAL (msauth.<bundleId>) 도 통과시켜야 한다.
                    _ = GIDSignIn.sharedInstance.handle(url)
                    _ = MSALPublicClientApplication.handleMSALResponse(
                        url,
                        sourceApplication: nil
                    )
                }
                .onAppear {
                    // 첫 진입 시 위젯 payload 갱신 (세션 없으면 shared 가 빈 items 로 반환).
                    WidgetSync.refresh()
                    // 알림 권한 요청 (사용자가 수락하면 APNs 등록 → Firebase 가 FCM 토큰 발급 → delegate).
                    LinkerPushBridge.shared.requestPermissionAndToken()
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // foreground 복귀 · 로그인 후 등에도 최신 오늘 일정 반영.
                WidgetSync.refresh()
                // FCM 토큰이 아직 user_devices 에 upsert 안 됐을 수 있음 (첫 실행 시 delegate
                // 는 로그인 전 fire, 이후 캐시된 토큰이라 delegate 재fire X). 명시적 fetch 로
                // gap 커버 — 세션 있을 때만 실제로 upsert 됨.
                LinkerPushBridge.shared.ensureFcmTokenRegistered()
            }
        }
    }
}

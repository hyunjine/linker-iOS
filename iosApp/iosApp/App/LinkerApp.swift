import SwiftUI
import GoogleSignIn
import MSAL

/// 앱 진입점. SwiftUI 루트 (`RootView`) 에 세션 · 라우터 · Outlook 연동 상태를 environment 로 주입한다 (#447).
///
/// 로그인 (#449) · Outlook (#455) · 위젯 · 푸시 (#456) 는 모두 Swift 로 옮겼다 — 앱 코드는 Kotlin (`Shared`) 을 부르지 않는다.
@main
struct LinkerApp: App {
    // 포그라운드 복귀 시 위젯 갱신 · 기기 등록에 필요.
    @Environment(\.scenePhase) private var scenePhase

    // APNs 토큰 · silent push (자정 위젯 갱신 #194 · Outlook sync #420) 콜백용 얇은 AppDelegate.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// 로그인 세션 상태. 생성 즉시 저장 세션 복원 · auth 이벤트 구독을 시작한다.
    /// 화면 밖 (위젯 · 푸시 · Outlook 백그라운드 sync) 에서도 쓰므로 init 에서 한 번 만들어 연결한다.
    @State private var session: SessionManager

    /// 화면 이동 상태.
    @State private var router = AppRouter()

    /// Outlook 재택 연동 상태 (#455). 더보기 섹션이 그리고, 로그인 확정 · 포그라운드 복귀 때 자동 동기화한다.
    @State private var outlook = OutlookLinkModel()

    init() {
        let session = SessionManager()
        _session = State(initialValue: session)

        // 시각 피커 5분 단위 (#472). SwiftUI DatePicker 는 minuteInterval 을 노출하지 않는다.
        AppDatePicker.configureAppearance()

        // 푸시 · 위젯 (#456): Firebase · 알림 delegate · silent push 처리기 (`widget_refresh`) 연결.
        // 권한 요청은 body 의 .task 에서 (앱 UI 가 뜬 뒤 묻는 게 자연스럽다).
        PushService.shared.configure(session: session)
        WidgetSync.configure(session: session)

        // Outlook 30분 sync silent push (#420 · #455). 사용자 알림 없이 미러만 갱신하고, 바뀌었으면 위젯도 갱신한다.
        SilentPushHandlers.register("outlook_sync") { _ in
            switch await OutlookBackgroundSync.run(session: session) {
            case .synced:
                // 위젯 결과와 무관하게 sync 는 newData.
                _ = await WidgetSync.refresh()
                return .newData
            case .skipped:
                return .noData
            case .failed:
                return .failed
            }
        }

        // GoogleSignIn 설정 (#449). GIDClientID 를 Info.plist 에 중복 저장하지 않고 GoogleService-Info.plist
        // 의 CLIENT_ID 를 그대로 재사용. Apple · Google 로그인은 Swift (Features/Auth) 가 직접 처리한다.
        GoogleSignInProvider.configure()

        // Supabase 클라이언트 초기화 트리거 — 설정값 (AppConfig) 누락을 앱 시작 직후 드러낸다.
        _ = SupabaseProvider.client
        print("[Supabase] host = \(AppConfig.supabaseURL.host() ?? "?")")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(OutlookAutoSync(session: session, outlook: outlook))
                .environment(session)
                .environment(router)
                .environment(outlook)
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

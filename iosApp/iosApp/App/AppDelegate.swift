import FirebaseMessaging
import UIKit

/// SwiftUI `@main` 앱이 받지 못하는 UIApplicationDelegate 콜백 (APNs 등록 · silent push) 을 받는 얇은 delegate.
/// `LinkerApp` 에서 `@UIApplicationDelegateAdaptor` 로 연결한다.
///
/// Firebase 자동 swizzling (`FirebaseAppDelegateProxyEnabled`) 은 Info.plist 에서 꺼 뒀다 — SwiftUI 의 delegate 연결 시점과
/// 안 맞아 APNs 토큰을 놓친다. 그래서 APNs 토큰을 여기서 직접 `Messaging.messaging().apnsToken` 에 넘겨야 FCM 에 등록된다.
final class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // 초기화는 LinkerApp.init 이 담당.
        true
    }

    /// APNs 등록 성공 — swizzling 을 꺼 뒀으니 직접 Messaging 에 넘기고, 기기 등록 (FID) 을 다시 시도한다.
    ///
    /// FID 모드 (#178) 에선 APNs 토큰이 오기 전의 `register()` 는 실패하고, SDK 는 APNs 토큰이 그대로면 (레거시 토큰 캐시가 있는
    /// 업데이트 기기) 스스로 다시 등록하지 않는다 — 여기서 다시 부르지 않으면 다음 포그라운드 복귀까지 FID 가 등록되지 않는다.
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Messaging.messaging().apnsToken = deviceToken
        print("[FCM] APNs token 등록 완료 (\(deviceToken.count) bytes)")
        Task { await PushService.shared.registerCurrentDevice() }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        print("[FCM] APNs 등록 실패: \(error)")
    }

    /// silent push 수신 (`apns-push-type: background`, `content-available: 1`). 자정 위젯 갱신 (#194, `widget_refresh`) ·
    /// Outlook 30분 sync (#420, `outlook_sync`) 등 — 종류별 처리는 ``SilentPushHandlers``.
    func application(
        _ application: UIApplication,
        didReceiveRemoteNotification userInfo: [AnyHashable: Any],
        fetchCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void
    ) {
        let data = PushService.stringData(userInfo)
        // completionHandler 는 메인 스레드에서 불러야 한다 (#589 — 백그라운드에서 부르면 UIKit 메인 스레드 assert 로 크래시).
        Task { @MainActor in
            // 정확히 한 번 호출 — SilentPushHandlers 가 25초 타임아웃으로 마감을 보장한다.
            completionHandler(await SilentPushHandlers.handle(data))
        }
    }
}

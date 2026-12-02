import FirebaseCore
import FirebaseMessaging
import UIKit
import UserNotifications

/// 푸시 알림 (#456). Kotlin 브리지 (`LinkerPushBridge` · `FcmTokenBridge` · `ensureCurrentDeviceRegistered`) 대체.
///
/// - [configure]: 앱 시작 시 Firebase 설정 · delegate 연결 · 기본 silent push 처리기 (`widget_refresh`) 등록.
/// - [requestAuthorization]: 알림 권한 요청 → APNs 등록 → (AppDelegate 가 APNs 토큰 전달) → FCM 토큰 발급.
/// - [registerCurrentDevice]: FCM 토큰을 `user_devices` 에 등록. 로그인 직후 · 포그라운드 복귀 · 토큰 갱신 시.
/// - 알림 탭 → [DeepLinkCenter] → 메인에서 해당 화면으로.
/// - silent push → [SilentPushHandlers].
@MainActor
final class PushService: NSObject {

    /// 앱 공유 인스턴스.
    static let shared = PushService()

    private weak var session: SessionManager?
    private let devices = UserDevicesRepository()

    /// delegate 로 받은 FCM 토큰. 토큰 fetch 가 "APNs 토큰 아직" 으로 실패하는 경우를 피하려고 우선 사용한다.
    private var cachedToken: String?

    /// 같은 (유저, 토큰) 을 한 프로세스에서 반복 upsert 하지 않도록 마지막 성공 키.
    private var lastRegistered: String?

    private override init() {}

    /// Firebase 설정 · delegate 연결. 앱 시작 시 한 번.
    ///
    /// - Parameter session: 조회 전 세션 확인에 쓸 세션 관리자.
    func configure(session: SessionManager) {
        self.session = session
        if FirebaseApp.app() == nil { FirebaseApp.configure() }
        Messaging.messaging().delegate = self
        UNUserNotificationCenter.current().delegate = self
        SilentPushHandlers.register("widget_refresh") { _ in
            // 세션 미준비 등으로 건너뛴 경우도 .noData — .failed 가 쌓이면 iOS 가 silent push 를 더 강하게 throttle.
            await WidgetSync.refresh() ? .newData : .noData
        }
    }

    /// 알림 표시 권한을 요청하고, 허용되면 APNs 에 등록한다. 거부 · 실패는 조용히 넘어간다.
    func requestAuthorization() async {
        do {
            let granted = try await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
            guard granted else {
                print("[FCM] 알림 권한 거부됨")
                return
            }
            UIApplication.shared.registerForRemoteNotifications()
        } catch {
            print("[FCM] 알림 권한 요청 실패: \(error)")
        }
    }

    /// 현재 기기의 FCM 토큰을 `user_devices` 에 등록한다. 반복 호출해도 안전 (idempotent).
    ///
    /// 토큰 delegate 는 토큰이 **새로 발급 · 교체** 될 때만 불려, 첫 실행 (로그인 전) 이나 한 세션 안 계정 교체 뒤엔
    /// 다시 오지 않는다 — 로그인 직후 · 포그라운드 복귀에 이 메서드로 메운다 (#317).
    /// 로그인 상태가 아니면 아무것도 하지 않는다.
    func registerCurrentDevice() async {
        guard let token = await currentToken() else { return }
        await upsert(token: token)
    }

    // MARK: - 내부

    /// 캐시 토큰, 없으면 FCM 에서 가져온다. APNs 등록 전이면 nil (delegate 가 나중에 등록한다).
    ///
    /// - Returns: FCM 토큰.
    private func currentToken() async -> String? {
        if let cachedToken { return cachedToken }
        do {
            // `token()` 은 deprecated (FID 기반 `register()` 권장) 지만 서버 Edge Function 이 FCM 토큰으로 발송하므로 유지.
            let token = try await Messaging.messaging().token()
            cachedToken = token
            return token
        } catch {
            print("[FCM] token fetch 스킵 (아직 준비 안 됨): \(error.localizedDescription)")
            return nil
        }
    }

    /// 세션을 확인한 뒤 토큰을 등록한다.
    ///
    /// - Parameter token: FCM 토큰.
    private func upsert(token: String) async {
        guard let session,
              await session.awaitUsableSession(expiryMargin: SessionPolicy.checkExpiryMargin, logTag: "FCM") == .ready,
              let uid = session.currentUserID
        else { return }
        let key = "\(uid)|\(token)"
        guard key != lastRegistered else { return }
        do {
            if try await devices.upsertMyDevice(token: token, platform: "ios") {
                lastRegistered = key
                print("[FCM] user_devices upsert 성공 token=\(token.prefix(12))…")
            }
        } catch {
            print("[FCM] user_devices upsert 실패: \(error)")
        }
    }

    /// FCM data (`[AnyHashable: Any]`) 에서 문자열 키 · 값만 추린다.
    ///
    /// - Parameter userInfo: 알림 userInfo.
    /// - Returns: 문자열 사전.
    nonisolated static func stringData(_ userInfo: [AnyHashable: Any]) -> [String: String] {
        var data: [String: String] = [:]
        for (key, value) in userInfo {
            guard let key = key as? String else { continue }
            if let value = value as? String { data[key] = value }
        }
        return data
    }
}

// MARK: - MessagingDelegate

extension PushService: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { @MainActor in
            print("[FCM] token: \(fcmToken.prefix(12))…")
            self.cachedToken = fcmToken
            await self.upsert(token: fcmToken)
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension PushService: UNUserNotificationCenterDelegate {
    /// 포그라운드에서 온 알림도 배너로 보여준다.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound, .badge]
    }

    /// 알림 탭 → 해당 화면으로 (메인 단계가 준비되면 적용).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let data = Self.stringData(response.notification.request.content.userInfo)
        print("[Push] 알림 탭 data=\(data)")
        guard let link = DeepLink(pushData: data) else { return }
        await MainActor.run { DeepLinkCenter.shared.open(link) }
    }
}

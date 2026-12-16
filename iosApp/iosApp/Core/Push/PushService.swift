import FirebaseCore
import FirebaseMessaging
import UIKit
import UserNotifications

/// 푸시 알림 (#456). Kotlin 브리지 (`LinkerPushBridge` · `FcmTokenBridge` · `ensureCurrentDeviceRegistered`) 대체.
///
/// - [configure]: 앱 시작 시 Firebase 설정 · delegate 연결 · 기본 silent push 처리기 (`widget_refresh`) 등록.
/// - [requestAuthorization]: 알림 권한 요청 → APNs 등록 → (AppDelegate 가 APNs 토큰 전달 후 [registerCurrentDevice]) → FID 등록.
/// - [registerCurrentDevice]: 기기를 `user_devices` 에 등록. 로그인 직후 · 포그라운드 복귀 · APNs 토큰 수신 시.
///
/// 등록 방식 (#178) — Info.plist `FirebaseMessagingInstallationIdEnabled = YES`. 레거시 FCM 등록 토큰 API
/// (`didReceiveRegistrationToken` · `token()`) 는 SDK 12.18 부터 deprecated 라 쓰지 않는다.
/// `Messaging.register()` → `messaging(_:didReceiveRegistration:)` 로 받은 Firebase Installation ID (FID) 를
/// `user_devices.fid` 에 등록하고, 이 기기가 레거시 모드에서 등록했던 토큰 row 를 지운다 (같은 기기가 토큰 · FID 로 두 번 받지 않게).
/// - 레거시 토큰 식별: FCM 등록 토큰은 `<FID>:<APA91…>` 형식이라 `fcm_token` 이 `<내 FID>:` 로 시작하는 row 가 이 기기 것이다.
///   UserDefaults 에 기억해 둔 토큰 (#480 이후 2.0.0 개발 빌드) 도 함께 지운다 — 1.x 에서 올라온 기기는 기억한 토큰이 없어 접두어로만 찾는다.
/// - 서버 `_shared/fcm.ts` 는 fid 우선 · token 폴백이라 토큰을 쓰는 1.x 앱과 FID 를 쓰는 2.0 앱이 함께 동작한다.
/// - 알림 탭 → [DeepLinkCenter] → 메인에서 해당 화면으로.
/// - silent push → [SilentPushHandlers].
@MainActor
final class PushService: NSObject {

    /// 앱 공유 인스턴스.
    static let shared = PushService()

    private weak var session: SessionManager?
    private let devices = UserDevicesRepository()

    /// `messaging(_:didReceiveRegistration:)` 으로 받은 FID.
    private var cachedFID: String?

    /// 같은 (유저, FID) 를 한 프로세스에서 반복 upsert 하지 않도록 마지막 성공 키.
    private var lastRegistered: String?

    /// 레거시 모드 (2.0.0 개발 빌드 · #480) 에서 마지막으로 등록한 FCM 토큰을 기억해 둔 UserDefaults 키. FID 등록 후 이 토큰 row 도 지운다.
    private static let legacyTokenKey = "push.lastRegisteredFcmToken"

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

    /// 현재 기기를 `user_devices` 에 등록한다. 반복 호출해도 안전 (idempotent).
    ///
    /// FID delegate 는 SDK 가 등록을 마칠 때 · FID 가 바뀔 때만 불려, 첫 실행 (로그인 전) 이나 한 세션 안 계정 교체 뒤엔
    /// 다시 오지 않는다 — 로그인 직후 · 포그라운드 복귀 · APNs 토큰 수신에 이 메서드로 메운다 (#317).
    /// APNs 토큰이 아직 없으면 `register()` 가 실패하므로 AppDelegate 가 APNs 토큰을 넘긴 뒤 다시 부른다.
    /// 로그인 상태가 아니면 아무것도 하지 않는다.
    func registerCurrentDevice() async {
        guard Messaging.messaging().isInstallationIdEnabled else {
            print("[FCM] FirebaseMessagingInstallationIdEnabled 꺼짐 — 등록 스킵")
            return
        }
        if let cachedFID {
            await upsert(fid: cachedFID)
            return
        }
        do {
            // 이미 등록돼 있어도 delegate (`didReceiveRegistration`) 가 기존 FID 로 다시 불린다 → 거기서 upsert.
            try await Messaging.messaging().register()
        } catch {
            print("[FCM] FID register 스킵 (아직 준비 안 됨): \(error.localizedDescription)")
        }
    }

    // MARK: - 내부

    /// 등록 가능한 세션이면 현재 유저 id.
    ///
    /// - Returns: 유저 id. 세션이 없거나 준비되지 않았으면 nil.
    private func usableUserID() async -> UUID? {
        guard let session,
              await session.awaitUsableSession(expiryMargin: SessionPolicy.checkExpiryMargin, logTag: "FCM") == .ready
        else { return nil }
        return session.currentUserID
    }

    /// 세션을 확인한 뒤 FID 를 등록하고, 이 기기가 레거시 모드에서 등록했던 토큰 row 를 지운다.
    ///
    /// FID row 를 먼저 만든 뒤 토큰 row 를 지워, 사이에 발송 대상이 비는 순간이 없게 한다.
    /// 기억한 토큰은 지우지 않고 둔다 — 같은 기기에서 다른 계정으로 로그인해도 그 계정의 예전 토큰 row 를 지울 수 있게.
    ///
    /// - Parameter fid: FCM 에 등록된 Firebase Installation ID.
    private func upsert(fid: String) async {
        guard let uid = await usableUserID() else { return }
        let key = "fid|\(uid)|\(fid)"
        guard key != lastRegistered else { return }
        do {
            guard try await devices.upsertMyDevice(fid: fid, platform: "ios") else { return }
            lastRegistered = key
            print("[FCM] user_devices upsert 성공 fid=\(fid.prefix(12))…")
        } catch {
            print("[FCM] user_devices FID upsert 실패: \(error)")
            return
        }
        do {
            let removed = try await devices.deleteMyLegacyTokens(
                fid: fid,
                rememberedToken: UserDefaults.standard.string(forKey: Self.legacyTokenKey)
            )
            if removed > 0 { print("[FCM] 레거시 토큰 row 정리 \(removed)건") }
        } catch {
            print("[FCM] 레거시 토큰 row 정리 실패: \(error)")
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
    /// FID 등록 · 갱신 (FID rotation 포함).
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistration installationId: String?) {
        guard let installationId else { return }
        Task { @MainActor in
            print("[FCM] FID: \(installationId.prefix(12))…")
            self.cachedFID = installationId
            await self.upsert(fid: installationId)
        }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension PushService: UNUserNotificationCenterDelegate {
    // completion handler 버전을 쓴다 (#589). `async` 버전은 Swift 가 UIKit 의 completionHandler 를 협력 스레드
    // (백그라운드) 에서 대신 불러, UIKit 이 그 안에서 스냅샷 · 상태 복원을 갱신하다 메인 스레드 assert 로 SIGABRT 가 난다.
    // 그래서 completionHandler 는 항상 MainActor 에서, 모든 경로에서 정확히 한 번 부른다.

    /// 포그라운드에서 온 알림도 배너로 보여준다.
    ///
    /// - Parameters:
    ///   - center: 알림 센터.
    ///   - notification: 표시하려는 알림.
    ///   - completionHandler: 표시 방식을 넘기는 콜백. 메인 스레드에서 한 번 부른다 (#589).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor in
            completionHandler([.banner, .list, .sound, .badge])
        }
    }

    /// 알림 탭 → 해당 화면으로 (메인 단계가 준비되면 적용).
    ///
    /// - Parameters:
    ///   - center: 알림 센터.
    ///   - response: 사용자의 알림 응답 (탭 · 닫기 등).
    ///   - completionHandler: 처리 완료 콜백. 메인 스레드에서 한 번 부른다 (#589).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let isDefaultTap = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        let data = Self.stringData(response.notification.request.content.userInfo)
        Task { @MainActor in
            defer { completionHandler() }
            guard isDefaultTap else { return }
            print("[Push] 알림 탭 data=\(data)")
            guard let link = DeepLink(pushData: data) else { return }
            DeepLinkCenter.shared.open(link)
        }
    }
}

import FirebaseCore
import FirebaseMessaging
import UIKit
import UserNotifications

/// 푸시 알림 (#456). Kotlin 브리지 (`LinkerPushBridge` · `FcmTokenBridge` · `ensureCurrentDeviceRegistered`) 대체.
///
/// - [configure]: 앱 시작 시 Firebase 설정 · delegate 연결 · 기본 silent push 처리기 (`widget_refresh`) 등록.
/// - [requestAuthorization]: 알림 권한 요청 → APNs 등록 → (AppDelegate 가 APNs 토큰 전달) → FCM 토큰 발급.
/// - [registerCurrentDevice]: 기기를 `user_devices` 에 등록. 로그인 직후 · 포그라운드 복귀 · 토큰 (FID) 갱신 시.
///
/// 등록 방식 (#178) — Info.plist `FirebaseMessagingInstallationIdEnabled` 로 갈린다 (SDK 가 기기 단위로 둘 중 하나만 허용).
/// - NO (기본, 현재 배포): 레거시 FCM 등록 토큰. deprecated API (`didReceiveRegistrationToken` · `token()`) 지만 이 모드에선
///   이것밖에 없다. 등록한 토큰을 UserDefaults 에 기억해 둔다 — FID 로 옮겨 갈 때 이 기기의 예전 토큰 row 를 지우기 위해.
/// - YES: `Messaging.register()` → `messaging(_:didReceiveRegistration:)` 로 받은 FID 를 `user_devices.fid` 에 등록하고,
///   기억해 둔 예전 토큰 row 를 지운다 (같은 기기가 토큰 · FID 로 두 번 받지 않게). 이 모드에선 SDK 가 토큰을 만들지 않는다.
///   켜기 전 조건: 서버 마이그레이션 `user_devices_fid` · `_shared/fcm.ts` 배포 완료 + 실기기 FID 수신 확인.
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

    /// `messaging(_:didReceiveRegistration:)` 으로 받은 FID (FID 모드).
    private var cachedFID: String?

    /// 같은 (유저, 토큰 · FID) 을 한 프로세스에서 반복 upsert 하지 않도록 마지막 성공 키.
    private var lastRegistered: String?

    /// 레거시 모드에서 마지막으로 등록한 FCM 토큰을 기억하는 UserDefaults 키. FID 모드 전환 시 이 토큰 row 를 지운다.
    private static let legacyTokenKey = "push.lastRegisteredFcmToken"

    /// FID 기반 등록 모드인지 (`FirebaseMessagingInstallationIdEnabled`).
    private var usesInstallationID: Bool { Messaging.messaging().isInstallationIdEnabled }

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
    /// 토큰 · FID delegate 는 **새로 발급 · 교체** 될 때만 불려, 첫 실행 (로그인 전) 이나 한 세션 안 계정 교체 뒤엔
    /// 다시 오지 않는다 — 로그인 직후 · 포그라운드 복귀에 이 메서드로 메운다 (#317).
    /// 로그인 상태가 아니면 아무것도 하지 않는다.
    func registerCurrentDevice() async {
        if usesInstallationID {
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
            return
        }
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
            // deprecated 지만 `FirebaseMessagingInstallationIdEnabled = NO` 모드에선 토큰 API 밖에 없다 (#178).
            let token = try await Messaging.messaging().token()
            cachedToken = token
            return token
        } catch {
            print("[FCM] token fetch 스킵 (아직 준비 안 됨): \(error.localizedDescription)")
            return nil
        }
    }

    /// 등록 가능한 세션이면 현재 유저 id.
    ///
    /// - Returns: 유저 id. 세션이 없거나 준비되지 않았으면 nil.
    private func usableUserID() async -> UUID? {
        guard let session,
              await session.awaitUsableSession(expiryMargin: SessionPolicy.checkExpiryMargin, logTag: "FCM") == .ready
        else { return nil }
        return session.currentUserID
    }

    /// 세션을 확인한 뒤 토큰을 등록하고, FID 전환 때 지울 수 있도록 기억해 둔다.
    ///
    /// - Parameter token: FCM 토큰.
    private func upsert(token: String) async {
        guard let uid = await usableUserID() else { return }
        let key = "token|\(uid)|\(token)"
        guard key != lastRegistered else { return }
        do {
            if try await devices.upsertMyDevice(token: token, platform: "ios") {
                lastRegistered = key
                UserDefaults.standard.set(token, forKey: Self.legacyTokenKey)
                print("[FCM] user_devices upsert 성공 token=\(token.prefix(12))…")
            }
        } catch {
            print("[FCM] user_devices upsert 실패: \(error)")
        }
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
        guard let legacyToken = UserDefaults.standard.string(forKey: Self.legacyTokenKey) else { return }
        do {
            try await devices.deleteMyDevice(token: legacyToken)
            print("[FCM] 레거시 토큰 row 정리 token=\(legacyToken.prefix(12))…")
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
    /// 레거시 모드 (`FirebaseMessagingInstallationIdEnabled = NO`) 토큰 발급 · 갱신. FID 모드에선 불리지 않는다.
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else { return }
        Task { @MainActor in
            print("[FCM] token: \(fcmToken.prefix(12))…")
            self.cachedToken = fcmToken
            await self.upsert(token: fcmToken)
        }
    }

    /// FID 모드 (`FirebaseMessagingInstallationIdEnabled = YES`) 등록 · 갱신 (FID rotation 포함). 레거시 모드에선 불리지 않는다.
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

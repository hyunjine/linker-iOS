import UIKit

/// silent push (`content-available: 1`, 알림 표시 없음) 종류별 처리기 등록소 (#456).
///
/// FCM data 의 `type` (예: `outlook_sync`) 또는 `reason` (예: `widget_refresh`) 값으로 처리기를 고른다.
/// 기능 쪽은 앱 시작 시 한 번 등록만 한다 — 예: Outlook 30분 sync (#455)
///
/// ```swift
/// SilentPushHandlers.register("outlook_sync") { data in
///     await OutlookBackgroundSync.run() ? .newData : .noData
/// }
/// ```
///
/// iOS 는 silent push 하나에 약 30초를 주고 완료 콜백 결과로 앱의 백그라운드 성실도를 평가한다.
/// 그래서 처리기는 [timeout] (25초) 안에 끝나야 하고, 넘기면 `.failed` 로 마감한다.
/// 할 일이 없었거나 건너뛰었으면 `.noData` — `.failed` 가 쌓이면 iOS 가 silent push 를 더 강하게 throttle 한다.
@MainActor
enum SilentPushHandlers {

    /// 처리기. FCM data (문자열 값만) 를 받아 결과를 돌려준다. 조회 전 세션 확인 (`awaitUsableSession`) 은 처리기 몫.
    typealias Handler = @MainActor @Sendable (_ data: [String: String]) async -> UIBackgroundFetchResult

    /// 처리기 하나에 주는 최대 시간. iOS 한도 (~30초) 보다 짧게.
    static let timeout: Duration = .seconds(25)

    private static var handlers: [String: Handler] = [:]

    /// 처리기를 등록한다. 같은 종류가 있으면 바꾼다.
    ///
    /// - Parameters:
    ///   - kind: data 의 `type` 또는 `reason` 값.
    ///   - handler: 처리기.
    static func register(_ kind: String, handler: @escaping Handler) {
        handlers[kind] = handler
    }

    /// 처리기를 뺀다.
    ///
    /// - Parameter kind: data 의 `type` 또는 `reason` 값.
    static func unregister(_ kind: String) {
        handlers[kind] = nil
    }

    /// silent push 하나를 처리한다. 등록된 처리기가 없으면 `.noData` (표시 알림은 UNUserNotificationCenter 가 처리).
    ///
    /// - Parameter data: FCM data.
    /// - Returns: iOS 완료 콜백에 넘길 결과.
    static func handle(_ data: [String: String]) async -> UIBackgroundFetchResult {
        guard let kind = [data["type"], data["reason"]].compactMap({ $0 }).first(where: { handlers[$0] != nil }),
              let handler = handlers[kind]
        else { return .noData }
        print("[Push] silent push 처리 kind=\(kind)")
        guard let result = await withTimeout(timeout, operation: { await handler(data) }) else {
            print("[Push] silent push \(kind) — \(timeout) 초과, failed 로 종료")
            return .failed
        }
        print("[Push] silent push \(kind) → \(result.rawValue)")
        return result
    }
}

import Foundation
import Shared
import UIKit

/// 임시: Outlook 30분 sync silent push (`type = outlook_sync`, #420) 를 Kotlin `OutlookBackgroundSync` 로 처리한다.
/// #455 가 Swift 로 옮기면 이 파일을 지우고 같은 종류로 `SilentPushHandlers.register("outlook_sync")` 를 등록한다.
enum OutlookSilentPushLegacy {

    /// `outlook_sync` 처리기 등록. 앱 시작 시 한 번.
    @MainActor
    static func register() {
        SilentPushHandlers.register("outlook_sync") { _ in
            let outcome: OutlookBackgroundSync.Outcome? = await withCheckedContinuation { continuation in
                OutlookBackgroundSync.shared.run(auth: OutlookAuthClient()) { outcome, error in
                    if let error { print("[OutlookBg] run 실패: \(error)") }
                    continuation.resume(returning: outcome)
                }
            }
            switch outcome {
            case .synced:
                // 미러가 바뀌었을 수 있으니 위젯도 갱신. 위젯 결과와 무관하게 sync 는 newData.
                await WidgetSync.refresh()
                return .newData
            case .failed, nil:
                return .failed
            default:
                // 미연동 · 세션 미준비 · 이미 sync 중.
                return .noData
            }
        }
    }
}

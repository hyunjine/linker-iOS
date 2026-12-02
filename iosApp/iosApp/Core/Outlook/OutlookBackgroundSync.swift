import Foundation

/// 서버 silent push (`type = "outlook_sync"`, #420) 로 깨어났을 때 실행하는 Outlook 재택 sync. Kotlin `OutlookBackgroundSync.kt` 이식.
///
/// Microsoft Graph 변경 알림은 delegated 권한으로 남의 공유 캘린더 (TeamAIVN) 를 구독할 수 없어서, 서버
/// (`send-outlook-sync-push`) 가 30분마다 연동 유저 기기를 깨우고 기기가 ``OutlookSyncService/syncRange(from:to:)``
/// 를 그대로 돌린다. 사용자에게 보이는 알림은 없다 (`content-available` 백그라운드 push).
///
/// 진입: `AppDelegate` → ``SilentPushHandlers`` (`outlook_sync`, `LinkerApp` 에서 등록) → ``run(session:)`` → (성공 시 위젯 갱신) → completionHandler.
/// 전체를 ``timeout`` 안에 끝낸다 — iOS 는 silent push 에 약 30초만 주고, 넘기면 이후 push 를 throttle 한다.
enum OutlookBackgroundSync {

    /// 백그라운드 sync 결과. `UIBackgroundFetchResult` 를 고르는 데 쓴다.
    enum Outcome: Sendable {
        /// sync 성공 — 미러가 바뀌었을 수 있다 (newData).
        case synced
        /// 할 일 없음 — 로그아웃 · 세션 미준비 · 미연동 · 이름 미설정 · 이미 sync 중 · 커플 없음 (noData).
        case skipped
        /// Graph · DB 오류 또는 시간 초과 (failed).
        case failed
    }

    /// 세션 확정 + Graph 조회 + upsert 전체 한도. iOS 30초 안에서 위젯 갱신 여유를 남긴다.
    static let timeout: Duration = .seconds(20)

    /// 세션 확정 대기 한도.
    static let sessionWaitTimeout: Duration = .seconds(8)

    /// 이 시간 (초) 안에 만료될 Supabase 토큰은 sync 전에 갱신 (백그라운드에선 자동 갱신 타이머가 못 돈다).
    static let tokenExpiryMargin: TimeInterval = 60

    /// silent push 한 번에 대한 sync. 오류를 던지지 않는다.
    ///
    /// - Parameter session: 세션 확인에 쓸 관리자. nil 이면 이번 실행용으로 새로 만든다 (백그라운드 깨어남엔 앱 UI 가 없을 수 있다).
    /// - Returns: 실행 결과.
    @MainActor
    static func run(session: SessionManager? = nil) async -> Outcome {
        // 이름이 없으면 미러 대상이 없다 — 세션 · MSAL 을 건드리기 전에 바로 종료.
        guard OutlookLocal.teamName != nil else {
            print("[OutlookBg] 팀 이름 미설정 — skip")
            return .skipped
        }
        // 포그라운드 sync 가 이미 돌고 있으면 같은 일을 두 번 하지 않는다.
        guard !OutlookSyncService.isSyncing else {
            print("[OutlookBg] 이미 sync 중 — skip")
            return .skipped
        }
        let session = session ?? SessionManager()
        guard let outcome = await withTimeout(timeout, operation: { @MainActor in await runInternal(session: session) }) else {
            print("[OutlookBg] 시간 초과")
            return .failed
        }
        return outcome
    }

    @MainActor
    private static func runInternal(session: SessionManager) async -> Outcome {
        switch await session.awaitUsableSession(timeout: sessionWaitTimeout, expiryMargin: tokenExpiryMargin, logTag: "OutlookBg") {
        case .ready:
            break
        case .loggedOut:
            print("[OutlookBg] 로그아웃 상태 — skip")
            return .skipped
        case .unavailable:
            print("[OutlookBg] 세션 미준비 — skip")
            return .skipped
        }
        guard await OutlookAuthClient.shared.currentAccount() != nil else {
            // 이 기기에선 연동 안 됨 (다른 기기에서만 연동했거나 해제됨). 서버 플래그는 유저 단위라 건드리지 않는다.
            print("[OutlookBg] MSAL 계정 없음 — skip")
            return .skipped
        }
        let range = OutlookSyncService.defaultRange()
        do {
            guard let result = try await OutlookSyncService.shared.syncRange(from: range.from, to: range.to) else {
                print("[OutlookBg] sync no-op (커플 없음 등)")
                return .skipped
            }
            print("[OutlookBg] sync 완료 upserted=\(result.upserted) deleted=\(result.deleted)")
            return .synced
        } catch is CancellationError {
            return .failed
        } catch {
            print("[OutlookBg] sync 실패: \(error)")
            return .failed
        }
    }
}

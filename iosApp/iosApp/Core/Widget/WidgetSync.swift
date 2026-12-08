import Foundation
import WidgetKit

/// 앱 → 위젯 데이터 동기화 (#456). [WidgetPayloadBuilder] 로 payload 를 만들어 App Group 파일에 쓰고 WidgetKit 타임라인을 다시 읽힌다.
/// Kotlin 브리지 (`WidgetSync` + `TodayWidgetPayloadBuilder` + `refreshTodayWidget`) 대체.
///
/// - App Group · 파일 이름은 위젯 `SharedTodayStore` 와 같아야 한다 (`group.com.hyunjine.linker` / `widget-today.json`).
/// - 세션 미준비 · 조회 실패면 파일을 덮어쓰지 않는다 (#367). 로그아웃이면 빈 payload 로 비운다.
/// - 호출 시점: 앱 시작 · 포그라운드 복귀 · 로그인 직후 · 일정 / 할 일 변경 직후 ([requestRefresh]) · silent push (`widget_refresh`).
@MainActor
enum WidgetSync {

    /// 위젯 extension 과 공유하는 App Group.
    static let appGroupID = "group.com.hyunjine.linker"

    /// payload 파일 이름.
    static let fileName = "widget-today.json"

    private static weak var session: SessionManager?
    private static var inFlight: Task<Bool, Never>?
    private static let builder = WidgetPayloadBuilder()

    /// 앱 시작 시 한 번 — 조회 전 세션 확인에 쓸 세션 관리자를 연결한다.
    ///
    /// - Parameter session: 앱 세션 관리자.
    static func configure(session: SessionManager) {
        self.session = session
        WidgetPhotoSync.configure(session: session)
    }

    /// 결과를 기다리지 않고 갱신한다. 일정 · 할 일 저장 · 삭제 · 완료 토글 성공 직후 화면 모델이 호출한다
    /// (Kotlin `refreshTodayWidget()` 대응 — 앱이 포그라운드에 머물러 scenePhase 가 안 바뀌는 경우를 덮는다).
    static func requestRefresh() {
        Task { await refresh() }
    }

    /// payload 를 만들어 쓰고 위젯을 다시 그리게 한다. 이미 진행 중이면 그 결과를 같이 기다린다.
    ///
    /// - Returns: 새 payload 를 썼으면 true. 세션 미준비 · 조회 실패 · 쓰기 실패로 건너뛰면 false.
    @discardableResult
    static func refresh() async -> Bool {
        // 디데이 위젯 사진 배경 풀 (#339) 도 같은 시점에 갱신한다 — 기다리지 않는다 (사진 내려받기가 길 수 있다).
        WidgetPhotoSync.requestRefresh()
        if let inFlight { return await inFlight.value }
        let task = Task { () -> Bool in
            guard let session else {
                print("[WidgetSync] 세션 관리자 미연결 — 건너뜀")
                return false
            }
            guard let payload = await builder.build(session: session) else { return false }
            do {
                try write(payload)
            } catch {
                print("[WidgetSync] 파일 쓰기 실패: \(error)")
                return false
            }
            WidgetCenter.shared.reloadAllTimelines()
            print("[WidgetSync] 갱신 완료 items=\(payload.items.count) openTasks=\(payload.openTasks.count)")
            return true
        }
        inFlight = task
        defer { inFlight = nil }
        return await task.value
    }

    /// payload 를 App Group 파일에 원자적으로 쓴다.
    ///
    /// - Parameter payload: 쓸 payload.
    static func write(_ payload: WidgetPayload) throws {
        guard let url = fileURL else { throw CocoaError(.fileNoSuchFile) }
        let data = try JSONEncoder().encode(payload)
        try data.write(to: url, options: .atomic)
    }

    /// 지금 App Group 에 있는 payload (검증 · 디버그용).
    ///
    /// - Returns: 디코딩한 payload. 없거나 형식이 다르면 nil.
    static func readBack() -> WidgetPayload? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetPayload.self, from: data)
    }

    /// App Group 의 payload 파일 위치. App Group 권한이 없으면 nil.
    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent(fileName)
    }
}

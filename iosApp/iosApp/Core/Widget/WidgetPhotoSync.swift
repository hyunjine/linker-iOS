import Foundation
import WidgetKit

/// 「우리 사진」 위젯 (#561) 사진 풀 동기화 (#339).
///
/// 위젯은 인증 · 네트워크를 쓰지 않으므로 앱이 사진첩 (`couple_photos`) 에서 최대 ``WidgetPhotoPool/poolSize`` 장을
/// 무작위로 골라 작게 줄여 (긴 변 1000px · JPEG 0.7) App Group `widget-photos/` 에 쓰고 manifest 를 갱신한다.
/// 위젯은 manifest 를 읽어 1시간마다 다른 사진을 보여준다.
///
/// - 호출 시점: ``WidgetSync/refresh()`` (앱 시작 · 포그라운드 복귀 · 로그인 · 로그아웃 · silent push) + 사진 업로드 ·
///   삭제 성공 직후 + 사진첩 realtime 변경.
/// - 로그아웃 · 커플 없음이면 풀을 비운다 (이전 계정 · 다른 커플 사진이 위젯에 남지 않게).
/// - 세션 미준비 · 조회 실패면 기존 풀을 그대로 둔다.
@MainActor
enum WidgetPhotoSync {

    private static weak var session: SessionManager?
    /// 진행 중인 동기화가 시작된 시각. nil 이면 쉬는 중.
    private static var runningSince: Date?
    private static var rerunRequested = false
    /// 동기화 세대. 오래 걸린 이전 동기화가 새 동기화 뒤에 파일을 덮어쓰지 않게 한다.
    private static var generation = 0

    /// 진행 중인 동기화를 기다려 줄 최대 시간 (초). 네트워크가 멈춰 끝나지 않는 동기화가 이후 요청을 영영 막지 않게.
    static let staleRunInterval: TimeInterval = 90

    /// 앱 시작 시 한 번 — 조회 전 세션 확인에 쓸 세션 관리자를 연결한다.
    ///
    /// - Parameter session: 앱 세션 관리자.
    static func configure(session: SessionManager) {
        self.session = session
    }

    /// 결과를 기다리지 않고 풀을 갱신한다. 진행 중이면 끝난 뒤 한 번 더 돈다 (그 사이 삭제된 사진도 빠지게).
    static func requestRefresh() {
        if let since = runningSince, Date().timeIntervalSince(since) < staleRunInterval {
            rerunRequested = true
            return
        }
        generation += 1
        let mine = generation
        runningSince = Date()
        Task {
            repeat {
                rerunRequested = false
                await refreshOnce(generation: mine)
            } while rerunRequested && mine == generation
            if mine == generation { runningSince = nil }
        }
    }

    /// 한 번 동기화한다.
    ///
    /// - Parameter generation: 이 동기화의 세대. 도중에 새 세대가 시작되면 파일을 건드리지 않고 끝낸다.
    private static func refreshOnce(generation mine: Int) async {
        guard let session else { return }
        switch await session.awaitUsableSession(
            timeout: WidgetPayloadBuilder.sessionWaitTimeout,
            expiryMargin: WidgetPayloadBuilder.tokenExpiryMargin,
            logTag: "WidgetPhoto"
        ) {
        case .loggedOut:
            guard mine == generation else { return }
            clear()
            return
        case .unavailable:
            return
        case .ready:
            break
        }

        let repository = CouplePhotosRepository()
        let coupleID: UUID?
        let rows: [CouplePhoto]
        do {
            coupleID = try await repository.myCoupleID()
            rows = coupleID == nil ? [] : try await repository.list()
        } catch {
            print("[WidgetPhoto] 사진 조회 실패 — 기존 풀 유지: \(error)")
            return
        }
        guard mine == generation else { return }
        guard let coupleID else {
            clear()
            return
        }

        let couple = coupleID.uuidString.lowercased()
        let today = WidgetDate.string(from: Date(), calendar: .current)
        let current = WidgetPhotoPool.readManifest()
        let byID = Dictionary(rows.map { ($0.id.uuidString.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        let plan = WidgetPhotoPool.plan(
            current: current,
            available: rows.map { $0.id.uuidString.lowercased() },
            coupleID: couple,
            today: today
        )

        guard let directory = WidgetPhotoPool.directoryURL else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var added: [String] = []
        if !plan.add.isEmpty {
            let paths = plan.add.compactMap { byID[$0]?.storagePath }
            let urls = (try? await repository.signedURLs(paths: paths)) ?? [:]
            for id in plan.add {
                guard let path = byID[id]?.storagePath, let url = urls[path] else { continue }
                if await download(url: url, to: directory.appendingPathComponent(fileName(id))) {
                    added.append(id)
                }
            }
        }

        // 내려받기에 실패한 사진은 뺀다 (다음 갱신 때 다시 채운다).
        let ids = plan.keep + added
        let manifest = WidgetPhotoManifest(
            coupleID: couple,
            selectedOn: today,
            photos: ids.map { .init(id: $0, fileName: fileName($0)) }
        )
        guard manifest != current, mine == generation else { return }
        // manifest 를 먼저 바꾸고 파일을 지운다 — 위젯이 사이에 읽어도 없는 파일을 가리키지 않게.
        write(manifest, in: directory)
        sweepOrphans(keeping: Set(manifest.photos.map(\.fileName)), in: directory)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetPhotoPool.widgetKind)
        print("[WidgetPhoto] 풀 갱신 \(manifest.photos.count)장 (추가 \(added.count) · 삭제 \(plan.remove.count))")
    }

    /// 풀을 비운다 (사진 · manifest 모두 삭제).
    private static func clear() {
        guard let directory = WidgetPhotoPool.directoryURL,
              FileManager.default.fileExists(atPath: directory.path) else { return }
        try? FileManager.default.removeItem(at: directory)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetPhotoPool.widgetKind)
        print("[WidgetPhoto] 풀 비움")
    }

    /// 원본을 받아 위젯 규격으로 줄여 저장한다.
    ///
    /// - Parameters:
    ///   - url: 원본 signed URL.
    ///   - file: 저장 위치.
    /// - Returns: 저장했으면 true.
    private static func download(url: URL, to file: URL) async -> Bool {
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
            let encoded = await Task.detached(priority: .utility) { PhotoEncoder.widgetJPEG(data) }.value
            guard let encoded else { return false }
            try encoded.write(to: file, options: .atomic)
            return true
        } catch {
            print("[WidgetPhoto] 사진 내려받기 실패: \(error)")
            return false
        }
    }

    private static func write(_ manifest: WidgetPhotoManifest, in directory: URL) {
        guard let data = try? JSONEncoder().encode(manifest) else { return }
        try? data.write(to: directory.appendingPathComponent(WidgetPhotoPool.manifestFileName), options: .atomic)
    }

    /// manifest 에 없는 사진 파일 (풀에서 빠진 사진 · 중단된 이전 동기화가 남긴 것) 을 지운다.
    ///
    /// - Parameters:
    ///   - keeping: 남길 파일 이름.
    ///   - directory: 사진 폴더.
    private static func sweepOrphans(keeping: Set<String>, in directory: URL) {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for file in files where file.hasSuffix(".jpg") && !keeping.contains(file) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(file))
        }
    }

    private static func fileName(_ id: String) -> String { "\(id).jpg" }
}

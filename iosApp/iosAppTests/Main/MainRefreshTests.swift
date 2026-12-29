import Foundation
import Supabase
import Testing
@testable import Linker

/// 당겨서 새로고침 (#616) — 다시 받는 대상 · 끝까지 기다리기 · 취소 · 실패 시 유지.
@MainActor
@Suite(.serialized)
struct MainRefreshTests {

    private let march = YearMonth(CalendarDate(year: 2026, month: 3, day: 1))
    private let april = YearMonth(CalendarDate(year: 2026, month: 4, day: 1))

    init() { StubServer.shared.reset() }

    private func makeModel() -> MainModel {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let urlSession = URLSession(configuration: configuration)
        let client = SupabaseClient(
            supabaseURL: URL(string: "https://stub.invalid")!,
            supabaseKey: "stub",
            options: SupabaseClientOptions(
                auth: .init(storage: StubAuthStorage(), storageKey: "stub", autoRefreshToken: false, emitLocalSessionAsInitialSession: true),
                global: .init(session: urlSession)
            )
        )
        return MainModel(
            client: client,
            schedules: SchedulesRepository(client: client),
            users: UsersRepository(client: client),
            couples: CouplesRepository(client: client),
            anniversaries: AnniversariesRepository(client: client),
            specialDays: SpecialDayRepository(api: SpecialDayAPI(session: urlSession, serviceKey: "stub")),
            monthFetchRetryDelays: []
        )
    }

    /// 3월 · 4월을 받아 둔 모델 (보이는 달은 4월).
    private func loadedModel() async -> MainModel {
        let model = makeModel()
        model.monthBecameVisible(march)
        model.monthBecameVisible(april)
        await model.refreshAll()
        return model
    }

    private func titles(_ model: MainModel, _ month: YearMonth) -> Set<String> {
        Set((model.entriesByMonth[month] ?? [:]).values.flatMap(\.events).map(\.label))
    }

    private func labels(_ model: MainModel) -> Set<String> {
        Set(model.entries.values.flatMap(\.events).map(\.label))
    }

    @Test func refetchesEverythingDrawnOnCalendar() async {
        let model = await loadedModel()
        #expect(titles(model, march) == ["v1"])
        #expect(titles(model, april) == ["v1"])

        StubServer.shared.setVersion("v2")
        await model.refreshAll()  // 방금 받았어도 (throttle 없이) 다시 받는다

        #expect(titles(model, march) == ["v2"])
        #expect(titles(model, april) == ["v2"])
        #expect(model.myProfile?.nickname == "v2")
        #expect(model.anniversaries.map(\.title) == ["기념일 v2"])
        #expect(labels(model).contains("공휴일 v2"))
    }

    @Test func returnsOnlyAfterSchedulesArrive() async throws {
        let model = await loadedModel()
        StubServer.shared.setVersion("v2")
        StubServer.shared.hold("schedules")

        var finished = false
        let refresh = Task { await model.refreshAll(); finished = true }
        try await waitUntil { StubServer.shared.heldCount >= 2 && model.myProfile?.nickname == "v2" }
        #expect(!finished)
        #expect(titles(model, april) == ["v1"])  // 받는 동안 보던 일정 유지

        StubServer.shared.release()
        await refresh.value
        #expect(titles(model, april) == ["v2"])
    }

    @Test func callerCancellationDoesNotStopFetching() async throws {
        let model = await loadedModel()
        StubServer.shared.setVersion("v2")
        StubServer.shared.hold("schedules")

        let refresh = Task { await model.refreshAll() }
        try await waitUntil { StubServer.shared.heldCount >= 2 }
        refresh.cancel()
        StubServer.shared.release()
        await refresh.value
        #expect(titles(model, march) == ["v2"])
        #expect(titles(model, april) == ["v2"])
    }

    @Test func failureKeepsShownValues() async {
        let model = await loadedModel()
        let colors = model.ownerColors
        let before = labels(model)
        #expect(before.isSuperset(of: ["v1", "공휴일 v1"]))
        #expect(model.hasPartner)
        StubServer.shared.setFailing(true)

        await model.refreshAll()

        #expect(labels(model) == before)
        #expect(model.myProfile?.nickname == "v1")
        #expect(model.hasPartner)
        #expect(model.ownerColors == colors)
        #expect(model.anniversaries.map(\.title) == ["기념일 v1"])
    }

    /// 조건이 참이 될 때까지 최대 5초 기다린다.
    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<500 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condition())
    }
}

// MARK: - 가짜 서버

/// 요청 경로별 고정 응답. 값에 버전 문자열을 넣어 다시 받았는지 구분한다.
private final class StubServer: @unchecked Sendable {
    static let shared = StubServer()

    static let me = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    static let partner = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
    static let couple = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!

    private let lock = NSLock()
    private var version = "v1"
    private var failing = false
    private var heldPath: String?
    private var held: [() -> Void] = []

    var heldCount: Int { lock.withLock { held.count } }
    func setVersion(_ value: String) { lock.withLock { version = value } }
    func setFailing(_ value: Bool) { lock.withLock { failing = value } }
    /// 이 경로의 응답을 ``release()`` 까지 붙잡는다.
    func hold(_ path: String) { lock.withLock { heldPath = path } }

    func release() {
        let pending = lock.withLock { () -> [() -> Void] in
            defer { held = []; heldPath = nil }
            return held
        }
        pending.forEach { $0() }
    }

    func reset() {
        release()
        lock.withLock { version = "v1"; failing = false }
    }

    func respond(to url: URL, send: @escaping (Int, Data) -> Void) {
        let reply: (() -> Void)? = lock.withLock {
            let status = failing ? 400 : 200
            let body = Data((failing ? "{}" : json(for: url)).utf8)
            let reply = { send(status, body) }
            if url.lastPathComponent == heldPath { held.append(reply); return nil }
            return reply
        }
        reply?()
    }

    private func json(for url: URL) -> String {
        let query = url.query(percentEncoded: false) ?? ""
        let me = Self.me.uuidString, partner = Self.partner.uuidString, couple = Self.couple.uuidString
        switch url.lastPathComponent {
        case "couple_members":
            let user = query.contains("neq.") ? partner : me
            return #"[{"couple_id":"\#(couple)","user_id":"\#(user)"}]"#
        case "users":
            let isPartner = query.lowercased().contains(partner.lowercased())
            return #"[{"id":"\#(isPartner ? partner : me)","nickname":"\#(version)","calendar_color":"\#(isPartner ? "green" : "blue")"}]"#
        case "couples":
            return #"[{"id":"\#(couple)","invite_code":"STUB","us_calendar_color":"orange","created_at":"2026-01-01T00:00:00Z"}]"#
        case "schedules":
            return #"[{"id":"00000000-0000-0000-0000-0000000000B1","couple_id":"\#(couple)","created_by":"\#(me)","type":"schedule","owner_kind":"us","title":"\#(version)","start_date":"2026-04-02","end_date":"2026-04-02","all_day":true,"is_done":false,"is_private":false}]"#
        case "couple_anniversaries":
            return #"[{"id":"00000000-0000-0000-0000-0000000000C1","couple_id":"\#(couple)","title":"기념일 \#(version)","date":"2026-04-10","repeat_yearly":true}]"#
        default:  // 특일 API
            return #"{"response":{"body":{"items":{"item":{"locdate":20260405,"dateName":"공휴일 \#(version)","isHoliday":"Y"}}}}}"#
        }
    }
}

private final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        StubServer.shared.respond(to: url) { [self] status, data in
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

/// 만료되지 않은 가짜 세션을 돌려주는 저장소.
private struct StubAuthStorage: AuthLocalStorage {
    func store(key: String, value: Data) throws {}
    func remove(key: String) throws {}
    func retrieve(key: String) throws -> Data? {
        guard key == "stub" else { return nil }
        return try JSONEncoder().encode(Session(
            accessToken: "stub", tokenType: "bearer", expiresIn: 3600,
            expiresAt: Date.now.timeIntervalSince1970 + 3600, refreshToken: "stub",
            user: User(id: StubServer.me, appMetadata: [:], userMetadata: [:], aud: "authenticated", createdAt: .now, updatedAt: .now)
        ))
    }
}

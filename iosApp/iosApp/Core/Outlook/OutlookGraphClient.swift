import Foundation

/// Microsoft Graph API 클라이언트 (v1.0 `/me/calendars` · `/me/calendars/{id}/calendarView` · `/me/calendars/{id}/events/{id}`).
/// Kotlin `OutlookGraphClient.kt` 이식.
///
/// Bearer 토큰은 매 요청마다 [tokenProvider] 로 fresh 발급받는다 (만료는 MSAL 이 refresh_token 으로 갱신).
/// 토큰이 nil 이면 401 을 기다리지 않고 ``OutlookGraphError/notAuthenticated`` 로 조기 실패한다.
///
/// 시간대: `Prefer: outlook.timezone` 헤더에 [timeZone] 을 실어 서버가 그 시간대 로컬 시각 문자열로
/// start/end 를 돌려주게 한다 — 클라이언트는 문자열을 잘라 쓰기만 한다.
struct OutlookGraphClient: Sendable {

    /// Graph Bearer 토큰 발급. nil 이면 미연동 · refresh 만료.
    let tokenProvider: @Sendable () async -> String?
    /// HTTP 세션.
    let session: URLSession
    /// `Prefer: outlook.timezone` 값.
    let timeZone: String

    private static let base = "https://graph.microsoft.com/v1.0"

    /// nextLink 무한 루프 방지용 상한 (200건 × 20쪽 = 4,000건).
    static let maxPages = 20

    /// - Parameters:
    ///   - tokenProvider: Graph Bearer 토큰 발급. 기본은 ``OutlookAuthClient/shared``.
    ///   - session: HTTP 세션.
    ///   - timeZone: 응답 시각의 시간대 (IANA).
    init(
        tokenProvider: @escaping @Sendable () async -> String? = { await OutlookAuthClient.shared.accessToken() },
        session: URLSession = .shared,
        timeZone: String = "Asia/Seoul"
    ) {
        self.tokenProvider = tokenProvider
        self.session = session
        self.timeZone = timeZone
    }

    /// 내 캘린더 목록에서 [name] 과 이름이 같은 캘린더 id. 공유받은 팀 캘린더 (TeamAIVN) 도 포함.
    ///
    /// - Parameter name: 캘린더 표시 이름.
    /// - Returns: 캘린더 id. 없으면 nil.
    func findCalendarId(name: String) async throws -> String? {
        let token = try await bearer()
        let url = Self.url("/me/calendars", query: [("$select", "id,name"), ("$top", "100")])
        let response: GraphListResponse<OutlookCalendarDTO> = try await get(url, token: token, op: "calendars")
        return response.value.first { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) == name }?.id
    }

    /// 지정 캘린더 · 기간 안의 모든 이벤트 (반복 시리즈는 발생별로 확장된 인스턴스).
    /// 회사 캘린더는 몇 달치만 해도 수백 건이라 `@odata.nextLink` 를 ``maxPages`` 까지 따라간다 (#242).
    ///
    /// - Parameters:
    ///   - calendarId: ``findCalendarId(name:)`` 로 찾은 id.
    ///   - startISO: `2026-09-01T00:00:00` 같은 로컬 시각 문자열 (Z · 오프셋 없음).
    ///   - endISO: 같은 형식.
    /// - Returns: 이벤트 목록.
    func calendarView(calendarId: String, startISO: String, endISO: String) async throws -> [OutlookEventDTO] {
        let token = try await bearer()
        let first = Self.url("/me/calendars/\(calendarId)/calendarView", query: [
            ("startDateTime", startISO),
            ("endDateTime", endISO),
            ("$select", "id,subject,start,end,isAllDay,seriesMasterId,type,bodyPreview,location"),
            ("$top", "200"),
        ])
        var page: GraphListResponse<OutlookEventDTO> = try await get(first, token: token, op: "calendarView", preferTimeZone: true)
        var events = page.value
        var pages = 1
        // nextLink 에는 원래 쿼리가 모두 들어 있어 Prefer 헤더만 다시 실으면 된다.
        while let next = page.nextLink.flatMap(URL.init(string:)), pages < Self.maxPages {
            page = try await get(next, token: token, op: "calendarView", preferTimeZone: true)
            events += page.value
            pages += 1
        }
        return events
    }

    /// 이벤트 한 건 조회. 앱에서 미러를 고칠 때 원본 제목 (이름) · 시각을 읽는 용도.
    ///
    /// - Parameters:
    ///   - calendarId: 일정이 있는 캘린더 id.
    ///   - id: Graph event id (미러의 external_id).
    /// - Returns: 이벤트.
    func getEvent(calendarId: String, id: String) async throws -> OutlookEventDTO {
        let token = try await bearer()
        let url = Self.url("/me/calendars/\(calendarId)/events/\(id)", query: [
            ("$select", "id,subject,start,end,isAllDay,seriesMasterId,type"),
        ])
        return try await get(url, token: token, op: "getEvent", preferTimeZone: true)
    }

    /// 이벤트 PATCH — [patch] 에 담긴 필드만 바꾼다. 본문 · 장소 · 참석자 등은 원본 그대로 (nil 필드는 보내지 않음).
    ///
    /// - Parameters:
    ///   - calendarId: 일정이 있는 캘린더 id.
    ///   - id: Graph event id.
    ///   - patch: 바꿀 필드.
    func patchEvent(calendarId: String, id: String, patch: OutlookEventPatch) async throws {
        let token = try await bearer()
        var request = URLRequest(url: Self.url("/me/calendars/\(calendarId)/events/\(id)"))
        request.httpMethod = "PATCH"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(patch)
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw OutlookGraphError.http(op: "patchEvent", status: status) }
    }

    /// 이벤트 DELETE. 204 · 404 (이미 지워짐) 를 성공으로 본다. 반복 시리즈 인스턴스 id 면 그 발생만 지워진다.
    ///
    /// - Parameters:
    ///   - calendarId: 일정이 있는 캘린더 id.
    ///   - id: Graph event id.
    func deleteEvent(calendarId: String, id: String) async throws {
        let token = try await bearer()
        var request = URLRequest(url: Self.url("/me/calendars/\(calendarId)/events/\(id)"))
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 204 || status == 404 else { throw OutlookGraphError.http(op: "deleteEvent", status: status) }
    }

    // MARK: - 내부

    /// fresh Bearer 토큰. 없으면 ``OutlookGraphError/notAuthenticated``.
    private func bearer() async throws -> String {
        guard let token = await tokenProvider() else { throw OutlookGraphError.notAuthenticated }
        return token
    }

    /// GET + JSON 디코딩. 2xx 가 아니면 ``OutlookGraphError/http(op:status:)``.
    ///
    /// - Parameters:
    ///   - url: 요청 URL.
    ///   - token: Bearer 토큰.
    ///   - op: 오류 메시지용 이름.
    ///   - preferTimeZone: `Prefer: outlook.timezone` 헤더를 실을지.
    /// - Returns: 디코딩된 응답.
    private func get<T: Decodable>(_ url: URL, token: String, op: String, preferTimeZone: Bool = false) async throws -> T {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if preferTimeZone { request.setValue("outlook.timezone=\"\(timeZone)\"", forHTTPHeaderField: "Prefer") }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else { throw OutlookGraphError.http(op: op, status: status) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    /// Graph URL. 쿼리 값은 퍼센트 인코딩된다 (`$select` 의 `$` 는 그대로).
    ///
    /// - Parameters:
    ///   - path: `/me/...` 경로.
    ///   - query: 쿼리 (이름, 값) 목록.
    /// - Returns: 완성된 URL.
    static func url(_ path: String, query: [(String, String)] = []) -> URL {
        var components = URLComponents(string: base + path)!
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) } }
        return components.url!
    }
}

/// Graph 호출 오류.
enum OutlookGraphError: Error, CustomStringConvertible {
    /// access token 없음 (미연동 · refresh 만료).
    case notAuthenticated
    /// 2xx 가 아닌 응답.
    case http(op: String, status: Int)

    var description: String {
        switch self {
        case .notAuthenticated: "not authenticated (accessToken nil)"
        case let .http(op, status): "\(op) HTTP \(status)"
        }
    }
}

// MARK: - DTO

/// Graph 목록 응답.
struct GraphListResponse<T: Decodable>: Decodable {
    /// 이번 페이지 항목.
    let value: [T]
    /// 다음 페이지 전체 URL. 마지막 페이지면 nil.
    let nextLink: String?

    enum CodingKeys: String, CodingKey {
        case value
        case nextLink = "@odata.nextLink"
    }
}

/// 캘린더 목록 항목.
struct OutlookCalendarDTO: Decodable, Sendable {
    /// 캘린더 id.
    let id: String
    /// 표시 이름.
    let name: String
}

/// Graph event 응답 축약. `type` 예: `singleInstance` · `occurrence` · `exception` · `seriesMaster`.
struct OutlookEventDTO: Codable, Equatable, Sendable {
    let id: String
    var subject: String?
    var start: OutlookDateTime
    var end: OutlookDateTime
    var isAllDay: Bool = false
    var type: String?
    var seriesMasterId: String?
    var bodyPreview: String?
    var location: OutlookLocation?

    enum CodingKeys: String, CodingKey {
        case id, subject, start, end, isAllDay, type, seriesMasterId, bodyPreview, location
    }

    init(
        id: String,
        subject: String? = nil,
        start: OutlookDateTime,
        end: OutlookDateTime,
        isAllDay: Bool = false,
        type: String? = nil,
        seriesMasterId: String? = nil,
        bodyPreview: String? = nil,
        location: OutlookLocation? = nil
    ) {
        self.id = id
        self.subject = subject
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.type = type
        self.seriesMasterId = seriesMasterId
        self.bodyPreview = bodyPreview
        self.location = location
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        start = try c.decode(OutlookDateTime.self, forKey: .start)
        end = try c.decode(OutlookDateTime.self, forKey: .end)
        isAllDay = try c.decodeIfPresent(Bool.self, forKey: .isAllDay) ?? false
        type = try c.decodeIfPresent(String.self, forKey: .type)
        seriesMasterId = try c.decodeIfPresent(String.self, forKey: .seriesMasterId)
        bodyPreview = try c.decodeIfPresent(String.self, forKey: .bodyPreview)
        location = try c.decodeIfPresent(OutlookLocation.self, forKey: .location)
    }
}

/// Graph 시각.
struct OutlookDateTime: Codable, Equatable, Sendable {
    /// 로컬 시각 문자열 (예: `2026-09-10T09:00:00.0000000`).
    var dateTime: String
    /// IANA 또는 Windows 시간대 이름 (예: `Asia/Seoul`).
    var timeZone: String
}

/// Graph 장소.
struct OutlookLocation: Codable, Equatable, Sendable {
    var displayName: String?
}

/// 부분 수정 body. nil 인 필드는 키를 빼서 Graph 가 "삭제" 로 해석하지 않게 한다.
struct OutlookEventPatch: Encodable, Equatable, Sendable {
    /// 새 제목.
    var subject: String?
    /// 새 시작.
    var start: OutlookDateTime?
    /// 새 종료.
    var end: OutlookDateTime?

    /// 바꿀 필드가 하나도 없는지.
    var isEmpty: Bool { subject == nil && start == nil && end == nil }
}

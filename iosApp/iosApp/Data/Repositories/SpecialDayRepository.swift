import Foundation

/// data.go.kr 특일정보 API 래퍼. Kotlin `SpecialDayApi` 이식.
///
/// 응답은 `response.body.items.item` 에 항목이 오는데, 항목이 없으면 `items = ""`, 하나면 객체, 여러 개면 배열이다.
/// 서비스 키는 xcconfig 에 이미 URL 인코딩된 상태로 있어 (`%2F` · `%2B`), 다시 인코딩하지 않고 query 에 그대로 붙인다.
struct SpecialDayAPI: Sendable {

    private let session: URLSession
    private let serviceKey: String

    /// - Parameters:
    ///   - session: HTTP 세션.
    ///   - serviceKey: URL 인코딩된 서비스 키. 기본은 ``AppConfig/holidayAPIKey``.
    init(session: URLSession = .shared, serviceKey: String = AppConfig.holidayAPIKey) {
        self.session = session
        self.serviceKey = serviceKey
    }

    /// 한 해의 특일 목록.
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - kind: 카테고리.
    ///   - timeout: 응답 대기 상한 (초).
    /// - Returns: 항목 (필터 전).
    func fetchYear(_ year: Int, kind: SpecialDayKind, timeout: TimeInterval = 60) async throws -> [SpecialDay] {
        var components = URLComponents(string: "https://apis.data.go.kr/B090041/openapi/service/SpcdeInfoService/\(kind.endpoint)")!
        components.percentEncodedQuery = [
            "serviceKey=\(serviceKey)",
            "solYear=\(year)",
            "numOfRows=100",
            "pageNo=1",
            "_type=json",
        ].joined(separator: "&")
        let (data, response) = try await session.data(for: URLRequest(url: components.url!, timeoutInterval: timeout))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try Self.parse(data)
    }

    /// 응답 JSON → 항목. 구조가 예상과 다르면 빈 배열.
    ///
    /// - Parameter data: 응답 본문.
    /// - Returns: 항목.
    static func parse(_ data: Data) throws -> [SpecialDay] {
        let root = try JSONSerialization.jsonObject(with: data)
        guard let body = ((root as? [String: Any])?["response"] as? [String: Any])?["body"] as? [String: Any],
              let items = body["items"] as? [String: Any],  // 빈 경우 "" (문자열) 이라 여기서 걸러진다
              let item = items["item"] else { return [] }
        let objects: [[String: Any]] = (item as? [[String: Any]]) ?? ((item as? [String: Any]).map { [$0] } ?? [])
        return objects.map { obj in
            let locdate = (obj["locdate"] as? Int) ?? Int("\(obj["locdate"] ?? "")") ?? 0
            return SpecialDay(
                locdate: locdate,
                dateName: (obj["dateName"] as? String) ?? "",
                isHoliday: (obj["isHoliday"] as? String) == "Y"
            )
        }
    }
}

/// 특일정보를 (연도, 카테고리) 로 캐시하는 메모리 저장소. Kotlin `SpecialDayRepository` 이식.
/// 앱 프로세스 동안만 유효 (재실행 시 다시 요청). 공유 인스턴스 ``shared`` 를 쓴다.
actor SpecialDayRepository {

    /// 앱 공유 캐시.
    static let shared = SpecialDayRepository()

    /// 다시 받을 때 응답 대기 상한 (초). 공공 API 가 느려도 새로고침 표시가 오래 남지 않게 한다.
    private static let refreshTimeout: TimeInterval = 10

    private let api: SpecialDayAPI
    private var cache: [Key: [SpecialDay]] = [:]
    private var inFlight: [Key: Task<[SpecialDay], Never>] = [:]

    /// - Parameter api: 특일 API.
    init(api: SpecialDayAPI = SpecialDayAPI()) {
        self.api = api
    }

    /// 한 해의 특일. **오류를 삼키고** 빈 배열을 돌려준다 — 캘린더는 특일 없이도 동작해야 한다.
    /// 실패 결과도 캐시한다 (Kotlin 과 같음 — 같은 실행 동안 재요청하지 않는다).
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - kind: 카테고리.
    ///   - refresh: true 면 캐시가 있어도 다시 받는다. 실패하면 캐시 값을 유지한다.
    /// - Returns: 항목 (필터 전).
    func year(_ year: Int, kind: SpecialDayKind, refresh: Bool = false) async -> [SpecialDay] {
        let key = Key(year: year, kind: kind)
        let cached = cache[key]
        if let cached, !refresh { return cached }
        if let running = inFlight[key] { return await running.value }
        let api = self.api
        let task = Task<[SpecialDay], Never> {
            do {
                let fetched = try await api.fetchYear(year, kind: kind, timeout: refresh ? Self.refreshTimeout : 60)
                print("[SpecialDay] \(year)/\(kind) 결과: \(fetched.count) 개")
                return fetched
            } catch {
                print("[SpecialDay] \(year)/\(kind) fetch 실패: \(error)")
                return cached ?? []
            }
        }
        inFlight[key] = task
        let result = await task.value
        cache[key] = result
        inFlight[key] = nil
        return result
    }

    private struct Key: Hashable {
        let year: Int
        let kind: SpecialDayKind
    }
}

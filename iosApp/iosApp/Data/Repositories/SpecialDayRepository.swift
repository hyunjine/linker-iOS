import Foundation

/// data.go.kr 특일정보 (`SpcdeInfoService`) 하루짜리 항목. Kotlin `SpecialDayDto` 이식.
struct SpecialDay: Hashable, Sendable {
    /// 날짜 `yyyyMMdd` 정수.
    let locdate: Int
    /// 특일 이름.
    let dateName: String
    /// 공휴일 여부 (`isHoliday == "Y"`).
    let isHoliday: Bool
}

/// 특일정보 API 엔드포인트 종류. Kotlin `SpecialDayKind` 이식.
enum SpecialDayKind: String, Sendable {
    /// 국경일 · 공휴일 (`getRestDeInfo`).
    case holiday = "getRestDeInfo"
    /// 24절기 (`get24DivisionsInfo`).
    case solarTerm = "get24DivisionsInfo"
}

/// 특일정보를 (연도, 종류) 단위로 앱 프로세스 동안 캐시한다. Kotlin `SpecialDayRepository` · `SpecialDayApi` 이식.
///
/// 실패는 **삼키고** 빈 배열을 돌려준다 — 캘린더 · 위젯은 특일 없이도 동작해야 한다. 실패 결과도 캐시한다 (Kotlin 과 같음).
actor SpecialDayRepository {

    /// 앱 공유 인스턴스 (캐시 공유용).
    static let shared = SpecialDayRepository()

    private var cache: [String: [SpecialDay]] = [:]
    private let session: URLSession

    /// - Parameter session: 사용할 URLSession.
    init(session: URLSession = .shared) {
        self.session = session
    }

    /// 한 해의 특일 목록.
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - kind: 특일 종류.
    /// - Returns: 특일 목록. 실패하면 빈 배열.
    func year(_ year: Int, kind: SpecialDayKind) async -> [SpecialDay] {
        let key = "\(year)/\(kind.rawValue)"
        if let cached = cache[key] { return cached }
        let fetched: [SpecialDay]
        do {
            fetched = try await fetch(year: year, kind: kind)
        } catch {
            print("[SpecialDayRepository] \(key) fetch 실패: \(error)")
            fetched = []
        }
        print("[SpecialDayRepository] \(key) 결과: \(fetched.count) 개")
        cache[key] = fetched
        return fetched
    }

    /// API 1회 호출.
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - kind: 특일 종류.
    /// - Returns: 파싱한 특일 목록.
    private func fetch(year: Int, kind: SpecialDayKind) async throws -> [SpecialDay] {
        var components = URLComponents(string: "https://apis.data.go.kr/B090041/openapi/service/SpcdeInfoService/\(kind.rawValue)")!
        // 서비스 키는 이미 URL 인코딩된 원본 (%2F · %2B · %3D) — 다시 인코딩하지 않도록 percentEncoded 로 넣는다.
        components.percentEncodedQueryItems = [
            URLQueryItem(name: "serviceKey", value: AppConfig.holidayApiKey),
            URLQueryItem(name: "solYear", value: String(year)),
            URLQueryItem(name: "numOfRows", value: "100"),
            URLQueryItem(name: "pageNo", value: "1"),
            URLQueryItem(name: "_type", value: "json"),
        ]
        let (data, _) = try await session.data(from: components.url!)
        return Self.parseItems(data)
    }

    /// 응답 JSON → 특일 목록. `response.body.items.item` 이 배열 · 단일 객체 · (항목 없으면) `items = ""` 셋 다 올 수 있다.
    ///
    /// - Parameter data: 응답 본문.
    /// - Returns: 특일 목록. 형식이 다르면 빈 배열.
    static func parseItems(_ data: Data) -> [SpecialDay] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = (root["response"] as? [String: Any])?["body"] as? [String: Any],
              let items = body["items"] as? [String: Any],
              let item = items["item"]
        else { return [] }
        let objects: [[String: Any]]
        if let one = item as? [String: Any] {
            objects = [one]
        } else {
            objects = (item as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
        }
        return objects.map { object in
            let locdate = (object["locdate"] as? NSNumber)?.intValue
                ?? Int(object["locdate"] as? String ?? "") ?? 0
            return SpecialDay(
                locdate: locdate,
                dateName: object["dateName"] as? String ?? "",
                isHoliday: (object["isHoliday"] as? String) == "Y"
            )
        }
    }
}

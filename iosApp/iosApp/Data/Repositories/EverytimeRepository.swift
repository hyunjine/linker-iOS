import Foundation

/// 에브리타임 (`api.everytime.kr`) 시간표 조회 클라이언트 (#306). Kotlin `EverytimeRepository.kt` 이식.
///
/// 공식 API 가 아니라 웹 프론트 (`/@identifier` 페이지) 가 쓰는 XHR 엔드포인트를 그대로 호출한다. 인증은 필요 없고 응답은 XML.
///
/// - `POST https://api.everytime.kr/find/timetable/table/friend`
/// - body (`application/x-www-form-urlencoded`): `identifier=<@ 뒤 문자열>&friendInfo=true`
///   (`friendInfo` 를 넘겨야 `user` · `primaryTables` 가 함께 온다)
///
/// 실패 응답:
/// - `<response>-1</response>` : identifier 가 없음 (혹은 폐기)
/// - `<response>-2</response>` : 친구만 볼 수 있는 시간표 — 로그인 없이 접근 불가
struct EverytimeRepository: Sendable {

    /// 시간표 조회 엔드포인트.
    static let endpoint = URL(string: "https://api.everytime.kr/find/timetable/table/friend")!

    /// 흔한 데스크톱 브라우저 UA. 서버가 모바일 · 비브라우저 UA 를 차단하는 경우를 막는다 (값 자체는 비밀 · 사용자 식별 정보가 아님).
    static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 " +
        "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    private let session: URLSession

    /// - Parameter session: 사용할 URL 세션. 기본은 쿠키 · 캐시를 남기지 않는 ephemeral 세션.
    init(session: URLSession = .init(configuration: .ephemeral)) {
        self.session = session
    }

    /// `identifier` 의 시간표를 조회한다.
    ///
    /// - Parameter identifier: 공유 URL `@` 뒤 identifier.
    /// - Returns: 정규화된 시간표.
    /// - Throws: 실패 코드 · HTTP 오류 · 파싱 실패면 ``EverytimeError`` (화면은 `errorDescription` 을 그대로 노출).
    func fetchTimetable(identifier: String) async throws -> EverytimeTimetable {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        // Origin · Referer 를 붙여야 서버가 정상 응답한다 (일부 경로에서 origin 검사).
        request.setValue("https://everytime.kr", forHTTPHeaderField: "Origin")
        request.setValue("https://everytime.kr/@\(identifier)", forHTTPHeaderField: "Referer")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "identifier", value: identifier),
            URLQueryItem(name: "friendInfo", value: "true"),
        ]
        request.httpBody = Data((form.percentEncodedQuery ?? "").utf8)

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw EverytimeError.http(http.statusCode)
        }
        return try Self.parse(identifier: identifier, body: String(decoding: data, as: UTF8.self))
    }

    /// 응답 본문 → 시간표. 실패 코드 응답 (`<response>-1</response>`) 이면 해당 오류를 던진다.
    ///
    /// - Parameters:
    ///   - identifier: 요청한 identifier (응답에 없을 때 대신 쓴다).
    ///   - body: XML 본문.
    /// - Returns: 정규화된 시간표.
    static func parse(identifier: String, body: String) throws -> EverytimeTimetable {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = trimmed.firstMatch(of: /<response>\s*(-?\d+)\s*<\/response>/) {
            throw EverytimeError.failureCode(String(match.1))
        }
        let delegate = EverytimeXMLDelegate()
        let parser = XMLParser(data: Data(body.utf8))
        parser.delegate = delegate
        guard parser.parse() else {
            throw EverytimeError.parse(parser.parserError?.localizedDescription ?? "알 수 없는 형식")
        }
        return EverytimeTimetable(
            ownerName: delegate.ownerName,
            year: delegate.tableYear,
            semester: delegate.tableSemester,
            identifier: delegate.tableIdentifier ?? identifier,
            lectures: delegate.lectures,
            availableSemesters: delegate.semesters
        )
    }
}

/// 에브리타임 조회 실패. 화면은 ``errorDescription`` 을 그대로 보여준다.
enum EverytimeError: LocalizedError, Equatable {
    /// `<response>코드</response>` 실패 응답.
    case failureCode(String)
    /// 2xx 가 아닌 HTTP 응답.
    case http(Int)
    /// XML 파싱 실패.
    case parse(String)

    var errorDescription: String? {
        switch self {
        case .failureCode("-1"): "존재하지 않는 시간표"
        case .failureCode("-2"): "친구만 볼 수 있는 시간표"
        case let .failureCode(code): "에브리타임 응답 오류 (\(code))"
        case let .http(status): "HTTP \(status)"
        case let .parse(reason): "응답 파싱 실패: \(reason)"
        }
    }
}

/// 시간표 XML 을 훑어 필요한 속성만 모은다. 모르는 element (`<internal>` 등) 는 무시한다.
///
/// ```xml
/// <response>
///   <table year="2026" semester="2" identifier="…">
///     <subject id="…">
///       <name value="…"/> <professor value="…"/> <place value="…"/> <credit value="3"/>
///       <time value="…"><data day="1" starttime="192" endtime="204" place="…"/></time>
///     </subject>
///   </table>
///   <user name="…"/>
///   <primaryTables><primaryTable year="2026" semester="2" identifier="…"/></primaryTables>
/// </response>
/// ```
private final class EverytimeXMLDelegate: NSObject, XMLParserDelegate {
    var ownerName = ""
    var tableYear: Int?
    var tableSemester: Int?
    var tableIdentifier: String?
    var lectures: [EverytimeLecture] = []
    var semesters: [EverytimeSemester] = []

    private var stack: [String] = []
    private var subject: SubjectBuilder?

    private struct SubjectBuilder {
        var id: String
        var name = ""
        var professor = ""
        var credit = 0
        var place = ""
        var slots: [EverytimeTimeSlot] = []
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes: [String: String] = [:]
    ) {
        let parent = stack.last
        stack.append(elementName)
        switch (parent, elementName) {
        case ("response", "table"):
            tableYear = attributes["year"].flatMap(Int.init)
            tableSemester = attributes["semester"].flatMap(Int.init)
            tableIdentifier = attributes["identifier"]
        case ("table", "subject"):
            subject = SubjectBuilder(id: attributes["id"] ?? "")
        case ("subject", "name"):
            subject?.name = attributes["value"] ?? ""
        case ("subject", "professor"):
            subject?.professor = attributes["value"] ?? ""
        case ("subject", "place"):
            subject?.place = attributes["value"] ?? ""
        case ("subject", "credit"):
            subject?.credit = attributes["value"].flatMap(Int.init) ?? 0
        case ("time", "data"):
            guard let day = attributes["day"].flatMap(Int.init),
                  let start = attributes["starttime"].flatMap(Int.init),
                  let end = attributes["endtime"].flatMap(Int.init) else { return }
            subject?.slots.append(EverytimeTimeSlot(day: day, startSlot: start, endSlot: end, place: attributes["place"] ?? ""))
        case ("response", "user"):
            ownerName = attributes["name"] ?? ""
        case ("primaryTables", "primaryTable"):
            guard let identifier = attributes["identifier"] else { return }
            semesters.append(EverytimeSemester(
                year: attributes["year"].flatMap(Int.init) ?? 0,
                semester: attributes["semester"].flatMap(Int.init) ?? 0,
                identifier: identifier
            ))
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        _ = stack.popLast()
        if elementName == "subject", let s = subject {
            lectures.append(EverytimeLecture(
                id: s.id, name: s.name, professor: s.professor, credit: s.credit, defaultPlace: s.place, slots: s.slots
            ))
            subject = nil
        }
    }
}

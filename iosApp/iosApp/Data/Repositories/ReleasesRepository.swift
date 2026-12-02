import Foundation

/// GitHub Releases API 클라이언트 (#255). Kotlin `ReleasesRepository.kt` 이식.
///
/// 공개 저장소라 인증 없이 호출한다 (rate limit 시간당 60회 / IP). 캐시 없이 매번 새로 받는다.
/// draft · prerelease 는 화면 모델이 거른다 — Repository 는 원본 그대로 돌려준다.
///
/// 호출 URL: `GET https://api.github.com/repos/hyunjine/linker-iOS/releases`
struct ReleasesRepository: Sendable {

    /// 릴리즈 목록 URL.
    static let releasesURL = URL(string: "https://api.github.com/repos/hyunjine/linker-iOS/releases")!

    private let session: URLSession

    /// - Parameter session: 사용할 URL 세션. 기본은 캐시를 쓰지 않는 ephemeral 세션.
    init(session: URLSession = .init(configuration: .ephemeral)) {
        self.session = session
    }

    /// 모든 릴리즈를 **최신 → 과거 순** 으로 돌려준다. GitHub 기본 순서와 같지만 `published_at` 으로 명시적으로 정렬한다.
    ///
    /// - Returns: 최신순 릴리즈 (draft · prerelease 포함).
    func fetchAll() async throws -> [GithubRelease] {
        var request = URLRequest(url: Self.releasesURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ReleasesError.http(http.statusCode)
        }
        let list = try JSONDecoder().decode([GithubRelease].self, from: data)
        return list.sorted { ($0.publishedAt ?? "") > ($1.publishedAt ?? "") }
    }
}

/// GitHub Releases 조회 실패.
enum ReleasesError: LocalizedError {
    /// 2xx 가 아닌 응답 (rate limit 403 등).
    case http(Int)

    var errorDescription: String? {
        switch self {
        case let .http(code): "HTTP \(code)"
        }
    }
}

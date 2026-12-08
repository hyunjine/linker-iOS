import Foundation

/// GitHub Releases API 응답 한 건에서 앱이 쓰는 필드 (#255). Kotlin `ReleasesRepository.GithubRelease` 이식.
///
/// `body` 는 GitHub 마크다운 원문 (사용자 섹션 + `## [x.y.z · 개발자 노트]` 섹션) 그대로다.
struct GithubRelease: Codable, Identifiable, Hashable, Sendable {
    /// 태그 (`v1.7.0`).
    let tagName: String

    /// 릴리즈 제목. 비었으면 화면은 태그를 쓴다.
    var name: String?

    /// 마크다운 본문.
    var body: String?

    /// 게시 시각 (ISO 8601 UTC). 정렬 · 화면 표시 (앞 10자 = `yyyy-MM-dd`) 에 쓴다.
    var publishedAt: String?

    /// 초안 여부. 앱은 숨긴다.
    var draft: Bool

    /// 사전 배포 여부. 앱은 숨긴다.
    var prerelease: Bool

    var id: String { tagName }

    /// 화면 제목 — 이름이 비었으면 태그.
    var displayTitle: String {
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        return tagName
    }

    /// 사용자에게 보여도 되는 정식 릴리즈인지 (draft · prerelease 제외).
    var isPublic: Bool { !draft && !prerelease }

    /// - Parameters:
    ///   - tagName: 태그.
    ///   - name: 제목.
    ///   - body: 마크다운 본문.
    ///   - publishedAt: 게시 시각.
    ///   - draft: 초안 여부.
    ///   - prerelease: 사전 배포 여부.
    init(
        tagName: String,
        name: String? = nil,
        body: String? = nil,
        publishedAt: String? = nil,
        draft: Bool = false,
        prerelease: Bool = false
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.publishedAt = publishedAt
        self.draft = draft
        self.prerelease = prerelease
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try c.decode(String.self, forKey: .tagName)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        publishedAt = try c.decodeIfPresent(String.self, forKey: .publishedAt)
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try c.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case publishedAt = "published_at"
        case draft
        case prerelease
    }
}

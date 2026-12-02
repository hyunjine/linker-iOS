import Foundation
import Observation

/// 릴리즈 노트 화면 상태 · 로딩. Kotlin `ReleaseNotesViewModel` 이식.
/// 진입마다 GitHub API 를 새로 부르고 (캐시 없음, #255), draft · prerelease 는 숨긴다.
@MainActor
@Observable
final class ReleaseNotesModel {

    /// 화면 상태.
    enum State: Equatable {
        /// 로딩 (로딩 스피너).
        case loading
        /// 실패 — 오류 문구.
        case failed(String)
        /// 정식 릴리즈 (최신 먼저). 비었으면 빈 상태.
        case loaded([GithubRelease])
    }

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    @ObservationIgnored private let repository: ReleasesRepository

    /// - Parameter repository: 릴리즈 조회 Repository.
    nonisolated init(repository: ReleasesRepository = ReleasesRepository()) {
        self.repository = repository
    }

    /// 릴리즈를 다시 받는다. 로딩 스피너는 실패여도 최소 0.8초 보인다 (#406 — 에러 화면이 깜빡이듯 뜨지 않게).
    func load() async {
        state = .loading
        let result: Result<[GithubRelease], any Error> = await withMinLoadingDuration {
            do { return .success(try await repository.fetchAll()) } catch { return .failure(error) }
        }
        switch result {
        case let .success(list):
            state = .loaded(list.filter(\.isPublic))
        case let .failure(error):
            if error is CancellationError { return }
            print("[ReleaseNotes] fetch 실패: \(error)")
            let message = error.localizedDescription
            state = .failed(message.isEmpty ? "네트워크 오류" : message)
        }
    }

    /// 릴리즈 본문에서 사용자 섹션만 남긴다. GitHub 본문에는 사용자 노트 뒤에 `## [1.7.0 · 개발자 노트]` 가 함께 담겨
    /// 오므로, 첫 `## [` 줄 전까지만 쓴다.
    ///
    /// - Parameter body: 릴리즈 마크다운 원문.
    /// - Returns: 사용자 섹션 마크다운.
    nonisolated static func userSection(of body: String) -> String {
        var lines: [Substring] = []
        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.drop(while: { $0 == " " || $0 == "\t" }).hasPrefix("## [") { break }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }
}

#if DEBUG
extension ReleaseNotesModel {
    /// 프리뷰 · DEBUG 화면 확인용 — 지정한 상태로 바로 만든다.
    ///
    /// - Parameter state: 초기 상태.
    /// - Returns: 상태가 채워진 모델.
    static func preview(_ state: State) -> ReleaseNotesModel {
        let model = ReleaseNotesModel()
        model.state = state
        return model
    }

    /// 프리뷰용 샘플 (Kotlin 프리뷰와 같은 2건 + 서식 확인용 1건).
    static let sampleReleases: [GithubRelease] = [
        GithubRelease(
            tagName: "v1.7.0",
            name: "v1.7.0",
            body: """
            ### 신규 기능
            - **사진첩** — 커플 사진을 날짜에 붙여 모아 볼 수 있어요.
            - Outlook 재택 일정 연동 — `더보기 → 캘린더 연동` 에서 연결해요.

            ### 버그 수정
            - 위젯을 누르거나 앱으로 돌아왔을 때 일정이 비어 보이던 문제 해결.

            ## [1.7.0 · 개발자 노트]
            - 앱에서는 보이지 않아야 하는 줄
            """,
            publishedAt: "2026-11-18T09:07:43Z"
        ),
        GithubRelease(
            tagName: "v1.2.0",
            name: "v1.2.0",
            body: "## 신규 기능\n- 자정 위젯 자동 갱신\n\n## 버그 수정\n- iOS FCM 토큰 upsert 개선",
            publishedAt: "2026-09-07T08:19:41Z"
        ),
        GithubRelease(
            tagName: "v1.1.0",
            name: "",
            body: "## 신규 기능\n- 카카오 소셜 로그인\n- 프로필 편집 화면\n\n## 개선\n- 캘린더 그리드 성능 튜닝",
            publishedAt: "2026-09-04T08:17:40Z"
        ),
    ]
}
#endif

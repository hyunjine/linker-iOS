import Foundation
import Observation

/// 더보기 화면 (#385) 상태. Kotlin `MoreViewModel` 이식.
///
/// 현재 버전은 번들의 `CFBundleShortVersionString` (``AppConfig/appVersion``), 최신 버전은 GitHub Releases 의
/// 최신 정식 릴리즈 (draft · prerelease 제외) 태그.
@MainActor
@Observable
final class MoreModel {

    /// 최신 버전 조회 상태.
    enum LatestVersion: Equatable {
        /// 조회 중.
        case loading
        /// 조회 실패 (네트워크 · GitHub rate limit 등).
        case unavailable
        /// `1.5.2` 형식 (앞의 `v` 제거).
        case loaded(String)
    }

    /// 설치된 앱 버전 (`2.0.0`).
    let currentVersion: String

    /// 최신 버전 조회 상태.
    private(set) var latest: LatestVersion = .loading

    /// 최신 버전이 현재보다 높으면 true — 파란 강조 · 업데이트 안내.
    var updateAvailable: Bool {
        guard case let .loaded(version) = latest else { return false }
        return Self.compareVersions(version, currentVersion) > 0
    }

    @ObservationIgnored private let releases: ReleasesRepository

    /// - Parameters:
    ///   - currentVersion: 설치된 앱 버전. 기본은 번들 값.
    ///   - releases: 최신 버전 조회 Repository.
    nonisolated init(currentVersion: String = AppConfig.appVersion, releases: ReleasesRepository = ReleasesRepository()) {
        self.currentVersion = currentVersion
        self.releases = releases
    }

    /// 최신 정식 릴리즈 태그를 받는다. 실패는 ``LatestVersion/unavailable`` 로 두고 화면은 `-` 를 보인다.
    /// 이미 받았으면 다시 부르지 않는다 (릴리즈 노트에서 돌아올 때 재조회 방지).
    func loadLatestIfNeeded() async {
        guard latest == .loading else { return }
        do {
            let list = try await releases.fetchAll()
            if let tag = list.first(where: \.isPublic)?.tagName {
                latest = .loaded(tag.hasPrefix("v") ? String(tag.dropFirst()) : tag)
            } else {
                latest = .unavailable
            }
        } catch is CancellationError {
            return
        } catch {
            print("[More] 최신 버전 조회 실패: \(error)")
            latest = .unavailable
        }
    }

    /// `major.minor.patch` 비교. 숫자가 아닌 조각과 빠진 자리는 0 으로 본다 (`1.5` == `1.5.0`).
    ///
    /// - Parameters:
    ///   - a: 비교할 버전.
    ///   - b: 기준 버전.
    /// - Returns: `a` 가 크면 양수, 같으면 0, 작으면 음수.
    nonisolated static func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = a.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        let pb = b.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let diff = (i < pa.count ? pa[i] : 0) - (i < pb.count ? pb[i] : 0)
            if diff != 0 { return diff }
        }
        return 0
    }
}

#if DEBUG
extension MoreModel {
    /// 프리뷰 · DEBUG 화면 확인용 — 최신 버전 상태를 지정해 만든다.
    ///
    /// - Parameters:
    ///   - currentVersion: 현재 버전.
    ///   - latest: 최신 버전 상태.
    /// - Returns: 상태가 채워진 모델.
    static func preview(currentVersion: String, latest: LatestVersion) -> MoreModel {
        let model = MoreModel(currentVersion: currentVersion)
        model.latest = latest
        return model
    }
}
#endif

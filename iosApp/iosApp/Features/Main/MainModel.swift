import Foundation
import Observation

/// 메인 화면 상태. 화면 모델의 기준 패턴이다:
/// - `@MainActor @Observable final class`, 화면이 `@State` 로 소유한다.
/// - 의존 Repository 는 `init` 기본 인자로 받는다 (프리뷰 · 테스트에서 교체).
/// - 화면 상태는 하나의 `enum` 으로 둬서 로딩 · 오류 · 결과가 섞이지 않게 한다.
/// - 비동기 작업은 `async` 메서드로 노출하고 화면이 `.task` / `.refreshable` 에서 부른다 (화면이 사라지면 자동 취소).
///
/// #450 이 캘린더 상태로 확장한다.
@MainActor
@Observable
final class MainModel {

    /// 화면 상태.
    enum State {
        case loading
        case loaded(UserProfile?)
        case failed(String)
    }

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    @ObservationIgnored private let users: UsersRepository

    /// - Parameter users: 프로필 조회에 쓸 Repository.
    init(users: UsersRepository = UsersRepository()) {
        self.users = users
    }

    /// 내 프로필을 불러온다. 취소되면 상태를 바꾸지 않는다.
    func load() async {
        do {
            let profile = try await users.myProfile()
            state = .loaded(profile)
        } catch is CancellationError {
            return
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

import Foundation
import Observation

/// 프로필 편집 상태. 진입 시 현재 값을 불러오고 저장 시 `updateProfile` 을 부른다. Kotlin `ProfileEditViewModel.kt` 이식.
@MainActor
@Observable
final class ProfileEditModel {

    /// 화면 상태.
    enum State {
        /// 프로필 조회 중 (로딩 스피너).
        case loading
        /// 조회 완료 — 폼 초기값.
        case loaded(UserProfile)
        /// 프로필이 없거나 조회 실패 — Kotlin 과 같이 편집 화면을 닫는다.
        case missing
    }

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    /// 저장 진행 중.
    private(set) var saving = false

    @ObservationIgnored private let users: UsersRepository
    @ObservationIgnored private let avatars: AvatarsRepository

    /// - Parameters:
    ///   - users: 프로필 조회 · 저장에 쓸 Repository.
    ///   - avatars: 사진 업로드에 쓸 Repository.
    nonisolated init(users: UsersRepository = UsersRepository(), avatars: AvatarsRepository = AvatarsRepository()) {
        self.users = users
        self.avatars = avatars
    }

    /// 화면 진입 시 내 프로필을 새로 불러온다 (로딩 스피너 최소 0.8초). 이미 불러왔으면 다시 부르지 않는다.
    func load() async {
        guard case .loading = state else { return }
        #if DEBUG
        if isPreview { return }
        #endif
        let users = self.users
        do {
            let profile = try await withMinLoadingDuration { try await users.myProfile() }
            state = profile.map { .loaded($0) } ?? .missing
            if profile == nil { print("[ProfileEdit] 프로필 없음 — 편집 화면 진입 취소") }
        } catch is CancellationError {
            return
        } catch {
            print("[ProfileEdit] 프로필 로드 실패: \(error)")
            state = .missing
        }
    }

    /// 프로필을 저장한다. 사진을 새로 골랐으면 먼저 업로드해 그 URL 도 함께 저장하고, 아니면 사진은 그대로 둔다.
    /// 실패는 Kotlin 과 같이 로그만 남기고 화면에 머문다.
    ///
    /// - Parameter values: 폼 제출 값.
    /// - Returns: 성공 여부.
    func save(_ values: ProfileFormValues) async -> Bool {
        guard !saving else { return false }
        saving = true
        defer { saving = false }
        do {
            var newImageURL: String?
            if let picked = values.pickedImage, let jpeg = AvatarImageEncoder.jpeg(from: picked) {
                newImageURL = try await avatars.uploadJPEG(jpeg)
            }
            try await users.updateProfile(
                nickname: values.nickname,
                birthDate: ProfileFormatting.isoString(from: values.birthDate),
                calendarColor: values.colorID,
                profileImageUrl: newImageURL
            )
            print("[ProfileEdit] 저장 성공")
            return true
        } catch {
            print("[ProfileEdit] 저장 실패: \(error)")
            return false
        }
    }

    #if DEBUG
    /// 미리보기 · 화면 확인용 — 상태를 바로 지정한다.
    ///
    /// - Parameter state: 지정할 상태.
    func setPreviewState(_ state: State) {
        self.state = state
        isPreview = true
    }

    /// 미리보기 상태면 조회를 건너뛴다.
    @ObservationIgnored private var isPreview = false
    #endif
}

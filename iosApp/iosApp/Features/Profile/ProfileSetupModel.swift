import Foundation
import Observation

/// 첫 로그인 온보딩 프로필 설정 상태. Kotlin `ProfileSetupViewModel.kt` 이식.
///
/// 저장 규칙:
/// - 사용자가 사진을 골랐으면 `avatars` 버킷에 업로드하고 그 public URL 을 `profile_image_url` 로 저장.
/// - 아니면 provider `avatar_url` (기본 아바타) 을 그대로 저장.
/// - `profile_completed_at` 을 채워 다음 부트스트랩부터 이 화면을 건너뛴다.
@MainActor
@Observable
final class ProfileSetupModel {

    /// 저장 진행 중.
    private(set) var saving = false

    @ObservationIgnored private let users: UsersRepository
    @ObservationIgnored private let avatars: AvatarsRepository

    /// - Parameters:
    ///   - users: 프로필 저장에 쓸 Repository.
    ///   - avatars: 사진 업로드에 쓸 Repository.
    init(users: UsersRepository = UsersRepository(), avatars: AvatarsRepository = AvatarsRepository()) {
        self.users = users
        self.avatars = avatars
    }

    /// 프로필을 저장한다. 실패는 Kotlin 과 같이 로그만 남기고 화면에 머문다.
    ///
    /// - Parameters:
    ///   - values: 폼 제출 값.
    ///   - defaultAvatarURL: provider 기본 아바타 URL. 사진을 고르지 않았을 때 저장할 값.
    /// - Returns: 성공 여부.
    func save(_ values: ProfileFormValues, defaultAvatarURL: String?) async -> Bool {
        guard !saving else { return false }
        saving = true
        defer { saving = false }
        do {
            var imageURL = defaultAvatarURL
            if let picked = values.pickedImage, let jpeg = AvatarImageEncoder.jpeg(from: picked) {
                imageURL = try await avatars.uploadJPEG(jpeg)
            }
            try await users.completeProfile(
                nickname: values.nickname,
                birthDate: ProfileFormatting.isoString(from: values.birthDate),
                profileImageUrl: imageURL,
                calendarColor: values.colorID
            )
            print("[Profile] 저장 성공")
            return true
        } catch {
            print("[Profile] 저장 실패: \(error)")
            return false
        }
    }
}

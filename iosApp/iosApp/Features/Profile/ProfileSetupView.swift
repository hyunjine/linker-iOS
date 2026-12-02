import SwiftUI

/// 온보딩 프로필 설정 화면 (프로필 설정 단계의 루트). Kotlin `ProfileSetupRoute` 이식.
///
/// - 초기값은 소셜 provider 가 채운 `user_metadata` (`full_name` · `name` · `avatar_url`).
/// - 저장에 성공하면 `router.goHome()` 으로 메인 단계로 간다. 커플 연결은 선택이라 드로어에서 언제든지.
/// - 온보딩 중 뒤로가기 = 로그아웃 (프로필 미완성이라 갈 곳이 없다). 세션이 사라지면 `RootView` 가 로그인으로 보낸다.
struct ProfileSetupView: View {
    @Environment(AppRouter.self) private var router
    @Environment(SessionManager.self) private var session

    @State private var model = ProfileSetupModel()

    private var defaults: ProfileDefaults {
        if case let .authenticated(current) = session.status { return ProfileDefaults(user: current.user) }
        return ProfileDefaults(user: nil)
    }

    var body: some View {
        let defaults = defaults
        ProfileFormView(
            nickname: defaults.nickname,
            birthDate: ProfileFormatting.defaultBirthDate,
            colorID: "blue",
            defaultAvatarURL: ProfileFormatting.secureImageURL(defaults.avatarURL),
            submitText: "다음",
            saving: model.saving
        ) { values in
            Task {
                if await model.save(values, defaultAvatarURL: ProfileFormatting.secureImageURL(defaults.avatarURL)?.absoluteString) {
                    NotificationCenter.default.post(name: .linkerProfileDidChange, object: nil)
                    router.goHome()
                }
            }
        }
        // 계정이 바뀌면 (로그아웃 → 다른 계정) 이전 입력이 남지 않도록 새로 만든다.
        .id(session.currentUserID)
        .appNavigationBar(title: "프로필 편집")
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("뒤로가기", systemImage: "chevron.left") {
                    Task { await session.signOut() }
                }
            }
        }
    }
}

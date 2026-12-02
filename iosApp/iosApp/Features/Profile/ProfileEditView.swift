import SwiftUI

/// 프로필 편집 화면. 드로어 "프로필 편집" 진입. Kotlin `ProfileEditRoute` 이식.
///
/// - 진입할 때마다 서버에서 새로 조회한다 (조회 중 로딩 스피너).
/// - 프로필이 없거나 조회에 실패하면 화면을 닫는다.
/// - 저장에 성공하면 위젯 · 메인이 새 값을 보도록 알리고 이전 화면으로 돌아간다.
/// - 에브리타임 URL 은 Kotlin 처럼 이 화면에서 노출 · 수정하지 않는다 (값은 서버에 그대로 남는다).
struct ProfileEditView: View {
    @Environment(AppRouter.self) private var router

    @State private var model: ProfileEditModel

    /// - Parameter model: 화면 모델. 기본은 새 모델 (미리보기에서 상태를 지정한 모델을 넣는다).
    init(model: ProfileEditModel = ProfileEditModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .linkerNavigationBar(title: "프로필 편집")
            .task { await model.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            LoadingContent()
                .background(LinkerColor.surfaceGray)
        case let .loaded(profile):
            ProfileFormView(
                nickname: profile.nickname ?? "",
                birthDate: ProfileFormatting.date(fromISO: profile.birthDate) ?? ProfileFormatting.defaultBirthDate,
                colorID: profile.calendarColor,
                defaultAvatarURL: ProfileFormatting.secureImageURL(profile.profileImageUrl),
                submitText: "저장",
                saving: model.saving
            ) { values in
                Task {
                    if await model.save(values) {
                        // 캘린더 색이 바뀌었을 수 있어 오늘 위젯 payload 도 새로 만든다 (#246).
                        WidgetSync.requestRefresh()
                        NotificationCenter.default.post(name: .linkerProfileDidChange, object: nil)
                        router.pop()
                    }
                }
            }
            .id(profile.id)
        case .missing:
            LinkerColor.surfaceGray
                .ignoresSafeArea()
                .onAppear { router.pop() }
        }
    }
}

#Preview {
    NavigationStack { ProfileEditView() }
        .environment(AppRouter())
}

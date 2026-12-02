import SwiftUI

/// 프로필 편집 화면. 드로어 "프로필 편집" 진입. Kotlin `ProfileEditRoute` 이식.
///
/// - 진입할 때마다 서버에서 새로 조회한다 (조회 중 스켈레톤).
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
            ProfileFormSkeleton()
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

/// 프로필 폼 로딩 스켈레톤 — 사진 · 정보 카드 · 색 카드 자리.
private struct ProfileFormSkeleton: View {
    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                SkeletonBox(Circle()).frame(width: 100, height: 100)
                SkeletonBar(width: 56, height: 14)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)

            VStack(spacing: 0) {
                skeletonRow(valueWidth: 64)
                LinkerColor.separator.frame(height: 0.5).padding(.leading, 16)
                skeletonRow(valueWidth: 96)
            }
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
            .padding(.horizontal, 16)

            HStack {
                SkeletonBar(width: 80, height: 12, color: LinkerColor.skeletonLabel)
                Spacer()
            }
            .padding(.horizontal, 32)
            .padding(.top, 20)

            HStack {
                ForEach(0..<9, id: \.self) { index in
                    if index > 0 { Spacer(minLength: 0) }
                    SkeletonBox(Circle()).frame(width: 28, height: 28)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 12))
            .padding(.horizontal, 16)
            .padding(.top, 11)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinkerColor.surfaceGray)
        .accessibilityLabel("불러오는 중")
    }

    private func skeletonRow(valueWidth: CGFloat) -> some View {
        HStack {
            SkeletonBar(width: 56, height: 14)
            Spacer()
            SkeletonBar(width: valueWidth, height: 14)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
    }
}

#Preview {
    NavigationStack { ProfileEditView() }
        .environment(AppRouter())
}

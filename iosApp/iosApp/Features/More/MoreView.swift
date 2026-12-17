import SwiftUI

/// 더보기 화면 (#385 · Figma 4401:80455). Kotlin `MoreScreen` 이식. 드로어에서 뺀 부가 항목을 모은다.
///
/// - 앱 정보: 릴리즈 노트 `›` · 현재 버전 · 최신 버전 (+ 상태 안내) · 앱 아이콘 변경 `›` (#588)
/// - 캘린더 연동: Outlook 연결 (``OutlookSettingsSection``, #455)
/// - 계정: 로그아웃 — 확인 알림 (Figma 4407:80805) 후 실행
///
/// 최신 버전이 현재보다 높으면 파란 굵은 글씨 + "새 버전이 나왔어요" 안내, 같거나 낮으면 회색 + 초록 점
/// "최신 버전을 사용하고 있어요". 조회 중 · 실패면 값만 `…` / `-` 로 두고 안내는 숨긴다.
struct MoreView: View {
    @Environment(AppRouter.self) private var router
    @Environment(SessionManager.self) private var session

    @State private var model: MoreModel
    @State private var confirmLogout = false

    /// - Parameter model: 화면 모델. 기본은 GitHub 조회 모델 (프리뷰 · DEBUG 확인 시 주입).
    init(model: MoreModel = MoreModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                MoreSection("앱 정보") {
                    MoreCard {
                        MoreRow("릴리즈 노트", action: { router.push(.releaseNotes) }) { MoreChevron() }
                        MoreCardDivider()
                        MoreRow("현재 버전") { MoreValueText(text: "v\(model.currentVersion)") }
                        MoreCardDivider()
                        MoreRow("최신 버전") { latestValue }
                        MoreCardDivider()
                        MoreRow("앱 아이콘 변경", action: { router.push(.appIcon) }) { MoreChevron() }
                    }
                    versionHint
                }
                OutlookSettingsSection()
                MoreSection("계정") {
                    MoreCard {
                        MoreRow("로그아웃", labelColor: LinkerColor.destructiveRed, action: { confirmLogout = true })
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .scrollsToTopOnTitleTap()
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "더보기")
        .task { await model.loadLatestIfNeeded() }
        .appAlert(
            "로그아웃할까요?",
            isPresented: $confirmLogout,
            message: "다시 로그인하면 일정과 설정을\n그대로 이용할 수 있어요.",
            actions: [
                AlertAction("로그아웃", style: .destructiveText) {
                    // 세션 종료 → `.notAuthenticated` → RootView 가 로그인 게이트로 보낸다.
                    Task { await session.signOut() }
                },
                AlertAction("취소하기", style: .cancel),
            ]
        )
    }

    /// 최신 버전 값 — 조회 중 `…`, 실패 `-`, 업데이트 있으면 파란 SemiBold.
    @ViewBuilder
    private var latestValue: some View {
        switch model.latest {
        case .loading:
            MoreValueText(text: "…")
        case .unavailable:
            MoreValueText(text: "-")
        case let .loaded(version):
            if model.updateAvailable {
                MoreValueText(text: "v\(version)", color: LinkerColor.primaryBlue, weight: .semibold)
            } else {
                MoreValueText(text: "v\(version)")
            }
        }
    }

    /// 카드 아래 버전 안내. 최신 버전을 모르면 표시하지 않는다.
    @ViewBuilder
    private var versionHint: some View {
        if case .loaded = model.latest {
            HStack(spacing: 4) {
                if !model.updateAvailable {
                    Circle()
                        .fill(LinkerColor.statusOkGreen)
                        .frame(width: 6, height: 6)
                }
                Text(model.updateAvailable ? "새 버전이 나왔어요. 업데이트하고 새 기능을 만나 보세요." : "최신 버전을 사용하고 있어요.")
                    .font(.linker(12))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
            .padding(.leading, 4)
        }
    }
}

#if DEBUG
#Preview("업데이트 있음") {
    NavigationStack { MoreView(model: .preview(currentVersion: "1.5.1", latest: .loaded("1.5.2"))) }
        .environment(AppRouter())
        .environment(SessionManager())
}

#Preview("최신") {
    NavigationStack { MoreView(model: .preview(currentVersion: "1.5.1", latest: .loaded("1.5.1"))) }
        .environment(AppRouter())
        .environment(SessionManager())
}
#endif

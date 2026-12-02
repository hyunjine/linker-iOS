import SwiftUI

/// 알림 내역 화면 (#303 · Figma Section 4280:86006). Kotlin `NotificationsScreen` 이식.
///
/// 날짜별 그룹 (라벨 + 흰 카드) 을 쌓고 맨 아래 보관 기간 안내. 행은 탭 동작이 없다.
/// 로딩 스켈레톤 · 에러 (다시 시도) · 빈 상태, 목록 · 빈 상태에서 당겨서 새로고침 (#365).
struct NotificationsView: View {
    @State private var model: NotificationsModel

    /// - Parameter model: 화면 모델. 기본은 서버 조회 모델 (프리뷰 · DEBUG 확인 시 주입).
    init(model: NotificationsModel = NotificationsModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(LinkerColor.surfaceGray)
            .linkerNavigationBar(title: "알림")
            .task {
                // 진입 시 1회. 뒤로 돌아와 다시 보일 때 (상태가 이미 정해졌으면) 다시 받지 않는다.
                if model.state == .loading { await model.load() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            NotificationsSkeleton()
        case .failed:
            NotificationsErrorState { Task { await model.load() } }
        case let .loaded(groups):
            ScrollView {
                if groups.isEmpty {
                    NotificationsEmptyState()
                        .containerRelativeFrame(.vertical)
                } else {
                    NotificationList(groups: groups)
                }
            }
            .scrollsToTopOnTitleTap()
            .refreshable { await model.refresh() }
        }
    }
}

/// 날짜 그룹 목록 + 보관 기간 안내.
private struct NotificationList: View {
    let groups: [NotificationGroup]

    var body: some View {
        LazyVStack(spacing: 20) {
            ForEach(groups) { group in
                VStack(alignment: .leading, spacing: 8) {
                    Text(group.label)
                        .font(.pretendard(13, weight: .semibold))
                        .foregroundStyle(LinkerColor.textSecondary)
                        .padding(.leading, 4)
                    VStack(spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                            NotificationRow(item: item, timeLabel: group.timeLabels[index])
                        }
                    }
                    .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 12))
                }
            }
            Text("최근 30일 동안 받은 알림만 보여요")
                .font(.pretendard(12))
                .foregroundStyle(LinkerColor.textSecondary)
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
        .padding(.bottom, 20)
    }
}

/// 알림 한 줄 (Figma Notification Row) — 종류 아이콘 · 제목 + 시간 · 본문 (최대 2줄).
private struct NotificationRow: View {
    let item: NotificationItem
    let timeLabel: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NotificationKindIcon(kind: item.kind)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: 8) {
                    Text(item.title)
                        .font(.pretendard(15, weight: .medium))
                        .foregroundStyle(LinkerColor.textPrimary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(timeLabel)
                        .font(.pretendard(12))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
                Text(item.body)
                    .font(.pretendard(13))
                    .foregroundStyle(LinkerColor.textSecondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .padding(.vertical, 14)
    }
}

/// 종류별 36pt 원 아이콘.
private struct NotificationKindIcon: View {
    let kind: NotificationKind

    var body: some View {
        let style = kind.iconStyle
        Image(systemName: style.symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(style.foreground)
            .frame(width: 36, height: 36)
            .background(style.background, in: .circle)
    }
}

private extension NotificationKind {
    /// 종류별 SF Symbol · 원 배경 · 아이콘 색 (Kotlin `ic_noti_schedule` · `ic_bell` · `ic_megaphone` · `ic_sparkles`).
    var iconStyle: (symbol: String, background: Color, foreground: Color) {
        switch self {
        case .partner: ("checkmark.square.fill", LinkerColor.notiPartnerBg, LinkerColor.notiPartnerFg)
        case .reminder: ("bell.fill", LinkerColor.notiReminderBg, LinkerColor.notiReminderFg)
        case .announcement: ("megaphone.fill", LinkerColor.notiAnnouncementBg, LinkerColor.notiAnnouncementFg)
        case .update: ("sparkles", LinkerColor.notiUpdateBg, LinkerColor.notiUpdateFg)
        }
    }
}

/// 로딩 스켈레톤 (Figma Screen 3) — 그룹 라벨 자리 + 카드 안 5줄.
private struct NotificationsSkeleton: View {
    private let widths: [(CGFloat, CGFloat)] = [(180, 120), (140, 90), (200, 150), (160, 110), (120, 170)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SkeletonBar(width: 36, height: 12, color: LinkerColor.skeletonLabel)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(widths.indices, id: \.self) { index in
                    HStack(spacing: 12) {
                        SkeletonBox(Circle()).frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 8) {
                            SkeletonBar(width: widths[index].0, height: 14)
                            SkeletonBar(width: widths[index].1, height: 12)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 16)
                    .padding(.vertical, 14)
                }
            }
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 12))
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
    }
}

/// 빈 상태 (Figma Screen 2) — 화면 가운데보다 살짝 위.
private struct NotificationsEmptyState: View {
    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "bell")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(LinkerColor.textPrimary)
                .frame(width: 80, height: 80)
            Text("아직 받은 알림이 없어요")
                .font(.pretendard(18, weight: .bold))
                .foregroundStyle(LinkerColor.textPrimary)
                .padding(.top, 16)
            Text("일정을 등록하거나\n일정이 곧 시작되면 여기에 모여요")
                .font(.pretendard(14, weight: .medium))
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .padding(.top, 8)
        }
        .offset(y: -20)
    }
}

/// 에러 상태 (Figma Screen 4).
private struct NotificationsErrorState: View {
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("알림을 불러오지 못했어요")
                .font(.pretendard(16, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            Text("네트워크 연결을 확인하고 다시 시도해 주세요")
                .font(.pretendard(13))
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.top, 6)
            SaveActionPill(label: "다시 시도", action: onRetry)
                .padding(.top, 16)
        }
        .offset(y: -20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
#Preview("목록") {
    NavigationStack { NotificationsView(model: .preview(.loaded(NotificationsModel.sampleGroups))) }
}

#Preview("빈 상태") {
    NavigationStack { NotificationsView(model: .preview(.loaded([]))) }
}

#Preview("에러") {
    NavigationStack { NotificationsView(model: .preview(.failed("네트워크 오류"))) }
}
#endif

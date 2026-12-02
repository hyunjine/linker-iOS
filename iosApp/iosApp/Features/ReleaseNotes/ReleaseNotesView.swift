import SwiftUI

/// 릴리즈 노트 화면 (#255). Kotlin `ReleaseNotesScreen` 이식.
///
/// 진입마다 GitHub Releases 를 받아 최신 → 과거 순 카드로 보여준다. 최신 카드만 펼친 채 시작하고,
/// 헤더 (제목 · 날짜 · 셰브론) 탭으로 접고 편다. 로딩 스켈레톤 (#399) · 에러 (다시 시도) · 빈 상태.
struct ReleaseNotesView: View {
    @State private var model: ReleaseNotesModel

    /// - Parameter model: 화면 모델. 기본은 GitHub 조회 모델 (프리뷰 · DEBUG 확인 시 주입).
    init(model: ReleaseNotesModel = ReleaseNotesModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(LinkerColor.surfaceGray)
            .linkerNavigationBar(title: "릴리즈 노트")
            .task {
                if model.state == .loading { await model.load() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            ReleaseNotesSkeleton()
        case let .failed(message):
            ReleaseNotesErrorState(message: message) { Task { await model.load() } }
        case let .loaded(releases) where releases.isEmpty:
            Text("표시할 릴리즈가 없어요")
                .font(.pretendard(15))
                .foregroundStyle(LinkerColor.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case let .loaded(releases):
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(Array(releases.enumerated()), id: \.element.id) { index, release in
                        // 최신 (0번) 만 기본 펼침 — 이전 버전은 접어 리스트가 길어지지 않게.
                        ReleaseCard(release: release, defaultExpanded: index == 0)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .scrollsToTopOnTitleTap()
        }
    }
}

/// 릴리즈 카드 — 헤더는 항상 보이고 본문은 접기 · 펼치기. 셰브론은 0° ↔ 180° 회전.
private struct ReleaseCard: View {
    let release: GithubRelease
    @State private var expanded: Bool
    /// 사용자 섹션만 블록으로 나눈 결과. 카드마다 한 번만 파싱한다.
    private let blocks: [ReleaseMarkdownBlock]

    init(release: GithubRelease, defaultExpanded: Bool) {
        self.release = release
        _expanded = State(initialValue: defaultExpanded)
        blocks = ReleaseMarkdownParser.parse(ReleaseNotesModel.userSection(of: release.body ?? ""))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(release.displayTitle)
                            .font(.pretendard(18, weight: .bold))
                            .foregroundStyle(LinkerColor.textPrimary)
                        if let date = release.publishedAt?.prefix(10) {
                            Text(date)
                                .font(.pretendard(12))
                                .foregroundStyle(LinkerColor.textSecondary)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(LinkerColor.chevron)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .accessibilityLabel(expanded ? "접기" : "펼치기")
                }
                .padding(16)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if expanded {
                Group {
                    if (release.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("설명이 없습니다.")
                            .font(.pretendard(13))
                            .foregroundStyle(LinkerColor.textSecondary)
                    } else {
                        ReleaseMarkdownView(blocks: blocks)
                    }
                }
                .padding([.horizontal, .bottom], 16)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 12))
        .clipShape(.rect(cornerRadius: 12))
    }
}

/// 로딩 스켈레톤 (#399) — 목록과 같은 배치. 최신 카드는 펼친 상태 (헤더 + 본문 줄), 나머지는 접힌 카드.
private struct ReleaseNotesSkeleton: View {
    /// 펼친 첫 카드 본문의 줄 폭 비율.
    private let bodyLines: [CGFloat] = [0.9, 0.75, 0.85, 0.6]
    /// 접힌 카드 제목 폭.
    private let collapsedTitles: [CGFloat] = [88, 72, 96, 80]

    var body: some View {
        VStack(spacing: 12) {
            SkeletonReleaseCard(titleWidth: 104) {
                VStack(alignment: .leading, spacing: 10) {
                    SkeletonBar(width: 72, height: 16)
                    ForEach(bodyLines.indices, id: \.self) { index in
                        SkeletonBox(.rect(cornerRadius: 7))
                            .frame(height: 14)
                            .containerRelativeFrame(.horizontal, alignment: .leading) { width, _ in
                                (width - 64) * bodyLines[index]
                            }
                    }
                }
                .padding([.horizontal, .bottom], 16)
            }
            ForEach(collapsedTitles.indices, id: \.self) { index in
                SkeletonReleaseCard(titleWidth: collapsedTitles[index]) { EmptyView() }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }
}

/// 스켈레톤 릴리즈 카드 한 장 — 헤더 (제목 · 날짜 · 셰브론 자리) + 선택적 본문.
private struct SkeletonReleaseCard<Body: View>: View {
    let titleWidth: CGFloat
    @ViewBuilder let content: () -> Body

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBar(width: titleWidth, height: 18)
                    SkeletonBar(width: 72, height: 12)
                }
                Spacer()
                SkeletonBox(.rect(cornerRadius: 6)).frame(width: 20, height: 20)
            }
            .padding(16)
            content()
        }
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 12))
    }
}

/// 에러 상태 — 제목 · 오류 문구 · 다시 시도.
private struct ReleaseNotesErrorState: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("릴리즈 노트를 불러오지 못했어요")
                .font(.pretendard(16, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            Text(message)
                .font(.pretendard(13))
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            SaveActionPill(label: "다시 시도", action: onRetry)
                .padding(.top, 16)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
#Preview("목록") {
    NavigationStack { ReleaseNotesView(model: .preview(.loaded(ReleaseNotesModel.sampleReleases))) }
}

#Preview("에러") {
    NavigationStack { ReleaseNotesView(model: .preview(.failed("HTTP 403"))) }
}
#endif

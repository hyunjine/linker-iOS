import SwiftUI

/// 스케줄 · 기념일 통합 검색 화면. Kotlin `SearchScreen.kt` 이식.
///
/// - 입력 후 300ms debounce 로 검색, 빈 문자열은 결과 초기화.
/// - 스케줄 탭 → 편집 화면, 기념일 탭 → 기념일 목록.
/// - 검색 필드는 네이티브 `.searchable` (iOS 26 Liquid Glass) 이다 (#498). 배치는 시스템 기본 (`.automatic`) 으로 둬
///   iPhone 에서는 화면 하단 툴바에 놓이고, 키보드가 뜨면 그 위로 따라 올라온다. 진입 시 바로 포커스한다.
///   필드 옆 원형 ✕ 는 시스템이 붙이는 검색 해제 버튼이다. 검색 중에도 내비게이션 바를 유지하고
///   뒤로가기는 시스템 back 버튼을 쓴다.
struct SearchView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var mainModel: MainModel?
    @State private var model = SearchModel()
    /// 검색 필드 포커스. 진입 시 `true` 로 올려 키보드를 바로 띄운다.
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var model = model
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinkerColor.surfaceGray)
            .linkerNavigationBar(title: "검색")
            .searchable(text: $model.query, prompt: "제목 검색")
            // 검색이 활성이어도 내비게이션 바 (back · "검색") 를 숨기지 않는다 (Figma 124:704).
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .searchFocused($searchFocused)
            .onAppear { searchFocused = true }
            .task {
                await model.loadColors(ownerColors: mainModel?.ownerColors, viewerID: mainModel?.myProfile?.id)
            }
            .task(id: model.query) { await model.searchDebounced() }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .hint:
            message("제목으로 스케줄 · 기념일을 찾아보세요")
        case .loading:
            message("검색 중…")
        case .empty:
            LinkerEmptyState("\"\(model.query)\" 결과가 없어요", systemImage: "magnifyingglass")
        case .results:
            ResultsList(
                schedules: model.schedules,
                anniversaries: model.anniversaries,
                onSchedule: { router.push(.createSchedule(scheduleID: $0)) },
                onAnniversary: { _ in router.push(.anniversaries) }
            )
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.linker(15))
            .foregroundStyle(LinkerColor.textSecondary)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
    }
}

private struct ResultsList: View {
    let schedules: [SearchScheduleItem]
    let anniversaries: [SearchAnniversaryItem]
    let onSchedule: (UUID) -> Void
    let onAnniversary: (UUID) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if !schedules.isEmpty {
                    header("스케줄")
                    ForEach(schedules) { item in
                        ResultRow(title: item.title, subtitle: format(item.date), dotColor: item.ownerColor) {
                            onSchedule(item.id)
                        }
                    }
                }
                if !anniversaries.isEmpty {
                    if !schedules.isEmpty { Spacer().frame(height: 4) }
                    header("기념일")
                    ForEach(anniversaries) { item in
                        ResultRow(
                            title: item.title,
                            subtitle: item.repeatYearly ? "\(format(item.date)) · 매년 반복" : format(item.date),
                            dotColor: nil
                        ) {
                            onAnniversary(item.id)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.immediately)
        .scrollsToTopOnTitleTap()
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.linker(12, weight: .semibold))
            .foregroundStyle(LinkerColor.textSecondary)
            .padding(.leading, 4)
            .padding(.vertical, 4)
    }

    /// "2026. 08. 20".
    private func format(_ date: CalendarDate) -> String {
        String(format: "%d. %02d. %02d", date.year, date.month, date.day)
    }
}

private struct ResultRow: View {
    let title: String
    let subtitle: String
    /// 소유자 색 점. 기념일은 nil.
    let dotColor: Color?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let dotColor {
                    Circle().fill(dotColor).frame(width: 10, height: 10)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.linker(16, weight: .semibold))
                        .foregroundStyle(LinkerColor.textPrimary)
                    Text(subtitle)
                        .font(.linker(13))
                        .foregroundStyle(LinkerColor.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }
}

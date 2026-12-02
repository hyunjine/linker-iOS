import SwiftUI

/// 할 일 내역 화면 (#304 · Figma 4280:85790 / 4280:85830). Kotlin `TasksRoute` + `TasksScreen` 이식.
///
/// 구성: 내비게이션 바 → 남은 일 / 끝낸 일 세그먼트 → 우측 정렬 메뉴 (최신순 · 과거순) →
/// 흰 카드 한 장 안에 할 일 행. 행 탭은 편집 화면, 체크박스 탭은 완료 토글 (반대 탭으로 이동).
/// 편집 화면에서 돌아오면 조용히 다시 조회한다.
struct TasksView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var mainModel: MainModel?
    @State private var model: TasksModel

    /// - Parameter model: 화면 모델. 기본은 실제 조회 모델 (프리뷰에서 교체).
    init(model: TasksModel = TasksModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        VStack(spacing: 0) {
            AppSegmentedControl(TasksModel.Tab.allCases, selection: $model.tab) { $0.label }
                .padding(.horizontal, 16)
                .padding(.top, 18)
            HStack {
                Spacer()
                sortMenu
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            content
                .padding(.top, 7)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "할 일")
        .task {
            model.onScheduleChanged = { [weak mainModel] in mainModel?.refreshSchedules() }
            await model.onAppear()
        }
    }

    // MARK: - 상태별 본문

    @ViewBuilder
    private var content: some View {
        if model.isLoading {
            TasksLoadingCard()
                .frame(maxHeight: .infinity, alignment: .top)
        } else if let message = model.errorMessage {
            TasksErrorState(message: message) {
                Task { await model.load() }
            }
        } else if model.visibleItems.isEmpty {
            Text(model.tab == .open ? "남은 할 일이 없어요" : "끝낸 할 일이 없어요")
                .font(.pretendard(15))
                .foregroundStyle(LinkerColor.textSecondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            taskList
        }
    }

    /// 한 장의 카드처럼 보이는 리스트. 체크로 빠지는 행은 페이드로 사라지고,
    /// 정렬을 바꾸면 행이 미끄러지는 대신 제자리에서 교차 페이드된다 (스크롤 위치 유지).
    private var taskList: some View {
        let today = CalendarDate.today
        let items = model.visibleItems
        return ScrollView {
            VStack(spacing: 0) {
                ForEach(items) { item in
                    TaskRow(
                        item: item,
                        dateLabel: item.date.label(relativeTo: today),
                        onToggle: {
                            withAnimation(.easeInOut(duration: 0.22)) { model.toggleDone(id: item.id) }
                        },
                        onTap: { router.push(.createSchedule(scheduleID: item.id)) }
                    )
                    .transition(.opacity)
                }
            }
            .background(LinkerColor.surfaceCard)
            .clipShape(.rect(cornerRadius: 12))
            .id(model.sort)
            .transition(.opacity)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .scrollsToTopOnTitleTap()
    }

    /// "최신순 ≡" 버튼. 탭하면 iOS 풀다운 메뉴로 정렬을 고른다 (선택 항목 체크 표시).
    private var sortMenu: some View {
        let selection = Binding(
            get: { model.sort },
            set: { sort in withAnimation(.easeInOut(duration: 0.2)) { model.sort = sort } }
        )
        return Menu {
            Picker("정렬", selection: selection) {
                ForEach(TasksModel.Sort.allCases, id: \.self) { sort in
                    Text(sort.label).tag(sort)
                }
            }
        } label: {
            HStack(spacing: 2) {
                Text(model.sort.label)
                    .font(.pretendard(12))
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 16, height: 16)
                    .accessibilityLabel("정렬")
            }
            .foregroundStyle(LinkerColor.textPrimary)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// 체크박스 · 제목 · 날짜 한 줄 (Figma 행 높이 62 = 상하 20 + 본문).
private struct TaskRow: View {
    /// 표시할 할 일.
    let item: TasksModel.Item
    /// 우측 날짜 라벨.
    let dateLabel: String
    /// 체크박스 탭.
    let onToggle: () -> Void
    /// 행 본문 탭 (편집 진입).
    let onTap: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            TaskCheckbox(checked: item.isDone, action: onToggle)
            Text(item.title)
                .font(.pretendard(15, weight: .medium))
                .foregroundStyle(LinkerColor.textPrimary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(dateLabel)
                .font(.pretendard(13, weight: .semibold))
                .foregroundStyle(LinkerColor.textSecondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 20)
        .contentShape(.rect)
        .onTapGesture(perform: onTap)
    }
}

/// Figma 체크박스: 22pt · radius 6. 체크 = 파란 fill + 흰 체크마크, 언체크 = 1.5pt 회색 테두리.
/// 행 탭 (편집) 과 분리된 자체 탭 영역.
private struct TaskCheckbox: View {
    /// 체크 여부.
    let checked: Bool
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if checked {
                    RoundedRectangle(cornerRadius: 6).fill(LinkerColor.drawerCheckBlue)
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(LinkerColor.surfaceCard)
                } else {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(LinkerColor.taskCheckBorder, lineWidth: 1.5)
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(checked ? "완료 취소" : "완료")
        .sensoryFeedback(.selection, trigger: checked)
    }
}

/// 로딩 스켈레톤 (#401) — 리스트와 같은 한 장짜리 카드에 행 배치 그대로 (체크박스 · 제목 · 날짜 자리).
/// 탭 · 정렬 버튼은 로딩 중에도 실제 컴포넌트가 보인다.
private struct TasksLoadingCard: View {
    /// 행 제목 자리 폭. 줄마다 달라야 목록처럼 보인다.
    private let titleWidths: [CGFloat] = [168, 120, 200, 144, 96, 180]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(titleWidths.enumerated()), id: \.offset) { _, width in
                HStack(spacing: 12) {
                    SkeletonBox(.rect(cornerRadius: 6))
                        .frame(width: 22, height: 22)
                    SkeletonBar(width: width, height: 15)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    SkeletonBar(width: 36, height: 13)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 20)
            }
        }
        .background(LinkerColor.surfaceCard)
        .clipShape(.rect(cornerRadius: 12))
        .padding(.horizontal, 16)
        .accessibilityLabel("불러오는 중")
    }
}

/// 조회 실패 — 안내 문구 · 오류 메시지 · "다시 시도".
private struct TasksErrorState: View {
    /// 오류 메시지.
    let message: String
    /// "다시 시도" 탭.
    let onRetry: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Text("할 일을 불러오지 못했어요")
                .font(.pretendard(16, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            Text(message)
                .font(.pretendard(13))
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            Button(action: onRetry) {
                Text("다시 시도")
                    .font(.pretendard(14, weight: .semibold))
                    .foregroundStyle(LinkerColor.onPrimary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                    .background(LinkerColor.primaryBlue, in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, 16)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#if DEBUG
extension TasksModel {
    /// 프리뷰 · 화면 확인용 샘플 (Kotlin `TasksScreenPreview` 와 같은 구성, 날짜는 오늘 기준).
    static var sample: TasksModel {
        let today = CalendarDate.today
        return .preview(items: [
            Item(id: UUID(), title: "분리수거 배출", date: today, isDone: false),
            Item(id: UUID(), title: "병원 예약 확정 전화", date: today.adding(days: -1), isDone: false),
            Item(id: UUID(), title: "데이트 코스 짜기", date: today.adding(days: -3), isDone: false),
            Item(id: UUID(), title: "세탁소 픽업", date: today.adding(days: -120), isDone: false),
            Item(id: UUID(), title: "치과 정기검진 예약", date: today.adding(days: -400), isDone: false),
            Item(id: UUID(), title: "장보기", date: today.adding(days: 1), isDone: true),
            Item(id: UUID(), title: "택배 반품 접수", date: today.adding(days: -2), isDone: true),
        ])
    }
}

#Preview("할 일") {
    NavigationStack {
        TasksView(model: .sample)
    }
    .environment(AppRouter())
}
#endif

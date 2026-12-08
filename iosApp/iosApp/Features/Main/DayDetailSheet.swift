import SwiftUI

/// 캘린더 셀 탭 시 뜨는 날짜 상세 시트. Kotlin `DayDetailSheet.kt` 이식.
///
/// - 큰 날짜 "M.d (요일)" + 추가 chip (할 일 · 일정, #518) + 오른쪽 끝 「목록 | 타임라인」 보기 토글 (#547)
/// - 타임라인 보기: 시간 있는 일정 · 알림이 켜진 할 일을 ``DayTimelineView`` 로 그린다. 블록 탭 → 목록과 같은 편집.
/// - 할 일 (체크박스 — 만든 사람만 토글) · 하루 일정 (시각) · 종일 일정. 섹션마다 헤더 아래 둥근 박스
///   (``GroupedBox``, inset grouped 스타일) 로 행을 묶는다. 항목이 없어도 헤더와 빈 박스 (안내 문구) 를 항상 노출.
/// - 일정 · 할 일 행 탭 → 편집. 디데이 milestone · 생일 자동 등록 종일 일정은 편집 진입 차단.
/// - 사진은 다루지 않는다 — 사진 추가 · 보기는 사진첩에서만 한다.
struct DayDetailSheet: View {
    /// 상세를 볼 날짜.
    var date: Date

    @Environment(MainModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var detail: DayDetail?
    @State private var loadFailed = false
    /// 목록 · 타임라인 보기. 마지막 선택을 기기에 기억한다 (#547). 알 수 없는 값이면 목록.
    @AppStorage(DayDetailViewModeLocal.key) private var viewMode: DayDetailViewMode = .list
    /// 목록 보기 스크롤 위치. 일정 · 할 일 화면에 다녀오면 되살린다 (#563).
    @State private var listScroll = ScrollPosition(edge: .top)
    /// 목록 보기 세로 스크롤 위치 (마지막 값).
    @State private var listOffset: CGFloat = 0
    /// 타임라인 보기 세로 스크롤 위치 (마지막 값). 타임라인을 안 봤으면 nil.
    @State private var timelineOffset: CGFloat?
    /// 다시 뜬 시트가 타임라인에 넘길 되살릴 위치.
    @State private var restoredTimelineOffset: CGFloat?

    private var day: CalendarDate { CalendarDate(date) }

    var body: some View {
        content
            // 로딩 · 실패 표시는 스크롤 콘텐츠 흐름이 아니라 시트 영역 정중앙에 띄운다 (#503).
            .overlay { placeholder }
            .background(LinkerColor.surfaceCard)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationBackground(LinkerColor.surfaceCard)
            // 일정 · 할 일 화면에서 돌아와 다시 뜬 시트면 떠나기 전 내용 · 스크롤을 되살린다 (#563).
            .onAppear(perform: restoreSnapshot)
            // 일정이 바뀌면 (편집 · 실시간) 같은 날짜를 다시 읽는다. 목록 · 타임라인이 같은 상세를 쓴다.
            .task(id: model.scheduleRevision) { await load() }
    }

    /// 보기별 본문. 헤더 (날짜 · 추가 chip · 보기 토글) 는 두 보기에서 같은 자리에 둔다.
    @ViewBuilder
    private var content: some View {
        switch viewMode {
        case .list:
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if let detail {
                        sections(detail)
                    }
                }
                .padding(.top, 28)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($listScroll)
            .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { _, offset in
                listOffset = offset
            }
        case .timeline:
            // 타임라인은 자체 스크롤 (처음 오전 9시로 이동) 을 가지므로 헤더는 위에 고정한다.
            VStack(alignment: .leading, spacing: 0) {
                header
                    .padding(.top, 28)
                if let detail {
                    timeline(detail)
                } else {
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// 큰 날짜 + [추가 chip … 보기 토글] 줄.
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            DayHeader(date: day, lunarLabel: detail?.lunarLabel)
            HStack(spacing: 8) {
                AddChips(actions: DayAddAction.allCases, onAdd: add)
                Spacer(minLength: 0)
                CapsuleSegmentedToggle(options: DayDetailViewMode.allCases, selection: $viewMode) { $0.label }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
    }

    /// 타임라인 보기. 오늘이면 현재 시각 선이 1분마다 따라가도록 `now` 를 갱신해 넘긴다.
    ///
    /// - Parameter detail: 날짜 상세.
    private func timeline(_ detail: DayDetail) -> some View {
        TimelineView(.everyMinute) { context in
            DayTimelineView(
                date: date,
                items: detail.timelineItems,
                now: context.date,
                onSelect: { item in
                    guard let id = TimelineItemMapper.scheduleID(of: item) else { return }
                    openEditor(id)
                },
                // 목록 pill 과 같은 작성자 색 (프로필에서 고른 색) 을 쓴다.
                ownerColors: model.ownerColors,
                restoredOffset: restoredTimelineOffset,
                onOffsetChange: { timelineOffset = $0 }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func sections(_ detail: DayDetail) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            DaySection(title: "할 일 \(detail.tasks.count)", emptyText: "할 일이 없어요") {
                ForEach(detail.tasks) { task in
                    TaskRow(task: task, ownerColors: model.ownerColors) {
                        toggle(task)
                    } onSelect: {
                        openEditor(task.id)
                    }
                }
            }
            DaySection(title: "하루 일정 \(detail.timedSchedules.count)", emptyText: "일정이 없어요") {
                ForEach(detail.timedSchedules) { schedule in
                    TimedRow(schedule: schedule, ownerColors: model.ownerColors) { openEditor(schedule.id) }
                }
            }
            DaySection(title: "종일 일정 \(detail.allDaySchedules.count)", emptyText: "종일 일정이 없어요") {
                ForEach(detail.allDaySchedules) { schedule in
                    AllDayRow(schedule: schedule, ownerColors: model.ownerColors) { openEditor(schedule.id) }
                }
            }
        }
    }

    /// 추가 chip 탭. 그 종류 (할 일 · 일정) 로 일정 추가 화면을 연다. 돌아오면 시트가 다시 뜬다 (#563).
    ///
    /// - Parameter action: 탭한 chip.
    private func add(_ action: DayAddAction) {
        leave(to: .createSchedule(initialDate: day.date, initialType: action.entryType))
    }

    /// 일정 · 할 일 편집 화면을 연다. 돌아오면 시트가 다시 뜬다 (#563).
    ///
    /// - Parameter id: 편집할 일정 · 할 일 id.
    private func openEditor(_ id: UUID) {
        leave(to: .createSchedule(scheduleID: id))
    }

    /// 지금 모습 (내용 · 스크롤) 을 맡기고 시트를 잠시 내린 뒤 화면을 쌓는다.
    /// 그 화면에서 돌아오면 라우터가 같은 시트를 다시 띄우고, ``restoreSnapshot()`` 이 모습을 되살린다.
    ///
    /// - Parameter route: 쌓을 화면.
    private func leave(to route: AppRoute) {
        model.dayDetailSnapshots.save(
            DayDetailSnapshot(date: day, detail: detail, listOffset: listOffset, timelineOffset: timelineOffset)
        )
        router.pushOverSheet(route)
    }

    /// 맡겨 둔 모습이 있으면 되살린다. 내용은 곧 `.task` 가 최신으로 다시 읽는다 (편집 · 삭제 반영).
    private func restoreSnapshot() {
        guard let snapshot = model.dayDetailSnapshots.take(for: day) else { return }
        detail = snapshot.detail
        timelineOffset = snapshot.timelineOffset
        restoredTimelineOffset = snapshot.timelineOffset
        listOffset = snapshot.listOffset
        listScroll.scrollTo(y: snapshot.listOffset)
    }

    /// 상세를 아직 못 받았을 때 시트 정중앙에 띄우는 표시. 로드 실패면 재시도, 아니면 스피너.
    @ViewBuilder
    private var placeholder: some View {
        if detail == nil {
            if loadFailed {
                failedState
            } else {
                LoadingContent()
            }
        }
    }

    /// 로드 실패 문구 + 다시 시도 버튼.
    private var failedState: some View {
        VStack(spacing: 12) {
            Text("일정을 불러오지 못했어요")
                .font(.linker(15))
                .foregroundStyle(LinkerColor.textSecondary)
            Button("다시 시도") { Task { await load() } }
                .font(.linker(15, weight: .semibold))
                .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 상세를 읽는다. 첫 로드만 로딩 스피너 최소 노출 시간을 지킨다.
    private func load() async {
        loadFailed = false
        let isFirst = detail == nil
        let loaded = isFirst
            ? await withMinLoadingDuration { await model.loadDayDetail(day) }
            : await model.loadDayDetail(day)
        guard !Task.isCancelled else { return }
        if let loaded {
            detail = loaded
        } else if isFirst {
            loadFailed = true
        }
    }

    /// 옵티미스틱 토글 후 서버 저장. 실패하면 되돌린다.
    private func toggle(_ task: DayTask) {
        guard let index = detail?.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let newValue = !task.isDone
        detail?.tasks[index].isDone = newValue
        Task {
            if !(await model.toggleTaskDone(id: task.id, done: newValue)),
               let i = detail?.tasks.firstIndex(where: { $0.id == task.id }) {
                detail?.tasks[i].isDone = !newValue
            }
        }
    }
}

// MARK: - 헤더 · 추가 pill

private struct DayHeader: View {
    let date: CalendarDate
    let lunarLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let lunarLabel {
                Text(lunarLabel)
                    .font(.linker(13, weight: .medium))
                    .foregroundStyle(LinkerColor.calendarLunarText)
            }
            Text(verbatim: "\(date.month).\(date.day) (\(date.weekday.koreanShort))")
                .font(.linker(24, weight: .bold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var color: Color {
        switch date.weekday {
        case .sunday: LinkerColor.calendarSunday
        case .saturday: LinkerColor.calendarSaturday
        default: LinkerColor.textPrimary
        }
    }
}

/// 헤더 아래 추가 chip (할 일 · 일정). 탭하면 그 종류로 일정 추가 화면을 연다.
private struct AddChips: View {
    /// 표시할 chip (순서대로).
    let actions: [DayAddAction]
    /// chip 탭 콜백.
    let onAdd: (DayAddAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(actions, id: \.self) { chip($0) }
        }
    }

    private func chip(_ action: DayAddAction) -> some View {
        Button { onAdd(action) } label: {
            HStack(spacing: 6) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 13, weight: .semibold))
                Text(action.label)
                    .font(.linker(13, weight: .semibold))
            }
            .foregroundStyle(LinkerColor.textPrimary)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, 8)
            .background(LinkerColor.segmentTrack, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(action.label) 추가")
    }
}

// MARK: - 섹션 · 행

/// 섹션 헤더 + 행을 감싼 박스 (#518).
private struct DaySection<Content: View>: View {
    /// 헤더 문구 ("할 일 N").
    let title: String
    /// 항목이 없을 때 박스 안 안내 문구.
    let emptyText: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DaySectionHeader(title: title)
            GroupedBox(emptyText: emptyText, content: content)
                .padding(.horizontal, 20)
        }
    }
}

/// 섹션 헤더 ("할 일 N"). 박스 안 행 글자선보다 살짝 안쪽 (좌 24pt).
private struct DaySectionHeader: View {
    /// 헤더 문구.
    let title: String

    var body: some View {
        Text(title)
            .font(.linker(13, weight: .semibold))
            .foregroundStyle(LinkerColor.textSecondary)
            .padding(.horizontal, 24)
            .padding(.vertical, 4)
    }
}

private struct TaskRow: View {
    let task: DayTask
    let ownerColors: OwnerColors
    let onToggle: () -> Void
    let onSelect: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // 만든 사람만 완료 상태를 바꿀 수 있다 (#197) — 아니면 체크박스가 탭을 받지 않는다.
            Button(action: onToggle) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(task.isDone ? LinkerColor.primaryBlue : LinkerColor.surfaceCard)
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(task.isDone ? LinkerColor.primaryBlue : LinkerColor.separator, lineWidth: 1.5)
                    if task.isDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 22, height: 22)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(!task.createdByMe)
            .sensoryFeedback(.selection, trigger: task.isDone)
            .accessibilityLabel(task.isDone ? "완료됨" : "미완료")

            Text(task.title)
                .font(.linker(16, weight: .semibold))
                .foregroundStyle(task.isDone ? LinkerColor.textSecondary : LinkerColor.textPrimary)
                .strikethrough(task.isDone)
                .frame(maxWidth: .infinity, alignment: .leading)
            OwnerPill(owner: task.owner, ownerColors: ownerColors)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(.rect)
        .onTapGesture(perform: onSelect)
    }
}

private struct TimedRow: View {
    let schedule: TimedSchedule
    let ownerColors: OwnerColors
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(schedule.startTime)
                        .font(.linker(13, weight: .medium))
                    if let end = schedule.endTime {
                        Text(end).font(.linker(13))
                    }
                }
                .foregroundStyle(LinkerColor.textSecondary)
                .frame(width: 64, alignment: .leading)
                Text(schedule.title)
                    .font(.linker(16, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OwnerPill(owner: schedule.owner, ownerColors: ownerColors)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct AllDayRow: View {
    let schedule: AllDaySchedule
    let ownerColors: OwnerColors
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                Text(schedule.title)
                    .font(.linker(16, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OwnerPill(owner: schedule.owner, ownerColors: ownerColors)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(schedule.readOnly)
    }
}

/// 소유자 pill — 소유자 색 18% 배경 + 원색 글자 (캘린더 chip 과 같은 톤, #264).
private struct OwnerPill: View {
    let owner: DayOwner
    let ownerColors: OwnerColors

    var body: some View {
        let tint = ownerColors.color(for: owner)
        Text(owner.label)
            .font(.linker(11, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.18), in: .capsule)
    }
}

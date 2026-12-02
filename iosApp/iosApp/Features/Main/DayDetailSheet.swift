import SwiftUI

/// 캘린더 셀 탭 시 뜨는 날짜 상세 시트. Kotlin `DayDetailSheet.kt` 이식.
///
/// - 큰 날짜 "M.d (요일)" + 추가 pill (할 일 · 일정)
/// - 할 일 (체크박스 — 만든 사람만 토글) · 하루 일정 (시각) · 종일 일정. 세 섹션 헤더는 항목이 없어도 항상 노출.
/// - 일정 · 할 일 행 탭 → 편집. 디데이 milestone · 생일 자동 등록 종일 일정은 편집 진입 차단.
///
/// 사진 섹션 (그날 사진 · 사진 추가) 은 사진첩 데이터 (#453) 가 붙인다.
struct DayDetailSheet: View {
    /// 상세를 볼 날짜.
    var date: Date

    @Environment(MainModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var detail: DayDetail?
    @State private var loadFailed = false

    private var day: CalendarDate { CalendarDate(date) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DayHeader(date: day, lunarLabel: detail?.lunarLabel)
                AddChips { type in
                    router.dismissSheet()
                    router.push(.createSchedule(initialDate: day.date, initialType: type == .task ? .task : .schedule))
                }
                .padding(.top, 12)
                .padding(.bottom, 20)

                if let detail {
                    sections(detail)
                } else if loadFailed {
                    failedState
                } else {
                    SkeletonSections()
                }
            }
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(LinkerColor.surfaceCard)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(LinkerColor.surfaceCard)
        // 일정이 바뀌면 (편집 · 실시간) 같은 날짜를 다시 읽는다.
        .task(id: model.scheduleRevision) { await load() }
    }

    @ViewBuilder
    private func sections(_ detail: DayDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            DaySection(title: "할 일 \(detail.tasks.count)") {
                ForEach(detail.tasks) { task in
                    TaskRow(task: task, ownerColors: model.ownerColors) {
                        toggle(task)
                    } onSelect: {
                        openEditor(task.id)
                    }
                }
            }
            DaySection(title: "하루 일정 \(detail.timedSchedules.count)") {
                ForEach(detail.timedSchedules) { schedule in
                    TimedRow(schedule: schedule, ownerColors: model.ownerColors) { openEditor(schedule.id) }
                }
            }
            DaySection(title: "종일 일정 \(detail.allDaySchedules.count)") {
                ForEach(detail.allDaySchedules) { schedule in
                    AllDayRow(schedule: schedule, ownerColors: model.ownerColors) { openEditor(schedule.id) }
                }
            }
        }
    }

    private var failedState: some View {
        VStack(spacing: 12) {
            Text("일정을 불러오지 못했어요")
                .font(.pretendard(15))
                .foregroundStyle(LinkerColor.textSecondary)
            Button("다시 시도") { Task { await load() } }
                .font(.pretendard(15, weight: .semibold))
                .buttonStyle(.glass)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    /// 상세를 읽는다. 첫 로드만 스켈레톤 최소 노출 시간을 지킨다.
    private func load() async {
        loadFailed = false
        let isFirst = detail == nil
        let loaded = isFirst
            ? await withSkeletonMinDuration { await model.loadDayDetail(day) }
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

    private func openEditor(_ id: UUID) {
        router.dismissSheet()
        router.push(.createSchedule(scheduleID: id))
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
                    .font(.pretendard(13, weight: .medium))
                    .foregroundStyle(LinkerColor.calendarLunarText)
            }
            Text(verbatim: "\(date.month).\(date.day) (\(date.weekday.koreanShort))")
                .font(.pretendard(24, weight: .bold))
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

/// 헤더 아래 추가 pill 두 개 (할 일 · 일정). 탭하면 그 종류로 일정 추가 화면.
private struct AddChips: View {
    let onAdd: (ScheduleType) -> Void

    var body: some View {
        HStack(spacing: 8) {
            chip(.task, systemImage: "checklist")
            chip(.schedule, systemImage: "calendar")
        }
        .padding(.horizontal, 20)
    }

    private func chip(_ type: ScheduleType, systemImage: String) -> some View {
        Button { onAdd(type) } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                Text(type.label)
                    .font(.pretendard(13, weight: .semibold))
            }
            .foregroundStyle(LinkerColor.textPrimary)
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, 8)
            .background(LinkerColor.segmentTrack, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(type.label) 추가")
    }
}

// MARK: - 섹션 · 행

private struct DaySection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.pretendard(13, weight: .semibold))
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            content()
        }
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
                        .fill(task.isDone ? LinkerColor.primaryBlue : .clear)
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
                .font(.pretendard(16, weight: .semibold))
                .foregroundStyle(task.isDone ? LinkerColor.textSecondary : LinkerColor.textPrimary)
                .strikethrough(task.isDone)
                .frame(maxWidth: .infinity, alignment: .leading)
            OwnerPill(owner: task.owner, ownerColors: ownerColors)
        }
        .padding(.horizontal, 20)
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
                        .font(.pretendard(13, weight: .medium))
                    if let end = schedule.endTime {
                        Text(end).font(.pretendard(13))
                    }
                }
                .foregroundStyle(LinkerColor.textSecondary)
                .frame(width: 64, alignment: .leading)
                Text(schedule.title)
                    .font(.pretendard(16, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OwnerPill(owner: schedule.owner, ownerColors: ownerColors)
            }
            .padding(.horizontal, 20)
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
                    .font(.pretendard(16, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                OwnerPill(owner: schedule.owner, ownerColors: ownerColors)
            }
            .padding(.horizontal, 20)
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
            .font(.pretendard(11, weight: .bold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.18), in: .capsule)
    }
}

/// 첫 로드 중 스켈레톤 — 섹션 헤더 + 행 두 줄씩.
private struct SkeletonSections: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 14) {
                    SkeletonBar(width: 70, height: 12, color: LinkerColor.skeletonLabel)
                    ForEach(0..<2, id: \.self) { _ in
                        HStack(spacing: 12) {
                            SkeletonBox(RoundedRectangle(cornerRadius: 6)).frame(width: 22, height: 22)
                            SkeletonBar(width: 160, height: 14)
                            Spacer()
                            SkeletonBox(Capsule()).frame(width: 36, height: 18)
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .accessibilityLabel("불러오는 중")
    }
}

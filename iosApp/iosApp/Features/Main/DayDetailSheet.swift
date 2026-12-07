import PhotosUI
import SwiftUI

/// 캘린더 셀 탭 시 뜨는 날짜 상세 시트. Kotlin `DayDetailSheet.kt` 이식.
///
/// - 큰 날짜 "M.d (요일)" + 추가 chip (할 일 · 일정 · 사진, #518)
/// - 할 일 (체크박스 — 만든 사람만 토글) · 사진 · 하루 일정 (시각) · 종일 일정. 섹션마다 헤더 아래 둥근 박스
///   (``GroupedBox``, inset grouped 스타일) 로 행을 묶는다. 항목이 없어도 헤더와 빈 박스 (안내 문구) 를 항상 노출.
/// - 일정 · 할 일 행 탭 → 편집. 디데이 milestone · 생일 자동 등록 종일 일정은 편집 진입 차단.
/// - 사진 (#509 · #518): 할 일과 하루 일정 사이 (Figma "날짜 상세 · 사진"). 그날 커플 사진 가로 목록.
///   `사진` chip → 사진 선택 → 날짜 확인 시트 (이 날짜로 seed) → 업로드. 썸네일 탭 → 전체 보기.
///   커플 미연결이면 `사진` chip 을 숨기고, 사진도 없으면 섹션 자체를 숨긴다 (``DayDetailLayout``).
struct DayDetailSheet: View {
    /// 상세를 볼 날짜.
    var date: Date

    @Environment(MainModel.self) private var model
    @Environment(AppRouter.self) private var router

    @State private var detail: DayDetail?
    @State private var loadFailed = false
    /// 그날 사진 섹션 상태.
    @State private var photoModel: DayPhotosModel
    /// 사진 선택기 표시 여부.
    @State private var showsPhotoPicker = false
    /// 사진 선택기에서 고른 항목. 고르면 바로 비우고 인코딩으로 넘긴다.
    @State private var pickerItem: PhotosPickerItem?

    /// - Parameter date: 상세를 볼 날짜.
    init(date: Date) {
        self.date = date
        _photoModel = State(initialValue: DayPhotosModel(date: PhotoDate.iso(CalendarDate(date).date)))
    }

    private var day: CalendarDate { CalendarDate(date) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                DayHeader(date: day, lunarLabel: detail?.lunarLabel)
                AddChips(
                    actions: DayAddAction.available(hasPartner: model.hasPartner),
                    photoBusy: photoBusy,
                    onAdd: add
                )
                .padding(.top, 12)
                .padding(.bottom, 20)

                if let detail {
                    sections(detail)
                }
            }
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        // 로딩 · 실패 표시는 스크롤 콘텐츠 흐름이 아니라 시트 영역 정중앙에 띄운다 (#503).
        .overlay { placeholder }
        .background(LinkerColor.surfaceCard)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(LinkerColor.surfaceCard)
        // 일정이 바뀌면 (편집 · 실시간) 같은 날짜를 다시 읽는다.
        .task(id: model.scheduleRevision) { await load() }
        // 사진이 바뀌면 (내 업로드 · 파트너 변경 · 삭제, 실시간) 그날 사진만 다시 읽는다.
        .task(id: model.photoRevision) { await photoModel.reload() }
        .photosPicker(isPresented: $showsPhotoPicker, selection: $pickerItem, matching: .images, preferredItemEncoding: .current)
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await photoModel.picked(data)
            }
        }
        .appBottomSheet(
            isPresented: Binding(get: { photoModel.pending != nil }, set: { if !$0 { photoModel.cancelPending() } })
        ) {
            PhotoDateConfirmSheet(
                preview: photoModel.pending?.previewImage,
                // 날짜 상세에서 올리면 그 날짜가 기본값 (사진첩에서 올리면 오늘).
                initialDate: day.date,
                busy: photoModel.uploading,
                failed: photoModel.failed
            ) { takenOn in
                Task { await photoModel.confirmUpload(takenOn: takenOn) }
            }
            .interactiveDismissDisabled(photoModel.uploading)
        }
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
            if showsPhotoSection {
                VStack(alignment: .leading, spacing: 4) {
                    DaySectionHeader(title: "사진 \(photoModel.photos.count)")
                    DayPhotoSection(photos: photoModel.photos, busy: photoBusy, onSelect: openPhoto)
                        .padding(.horizontal, 20)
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

    /// 사진 섹션 노출 여부 (``DayDetailLayout/showsPhotoSection(hasPartner:photoCount:busy:)``).
    private var showsPhotoSection: Bool {
        DayDetailLayout.showsPhotoSection(hasPartner: model.hasPartner, photoCount: photoModel.photos.count, busy: photoBusy)
    }

    /// 고른 사진을 인코딩 · 업로드하는 중. `사진` chip 이 진행 표시로 바뀌고 탭을 받지 않는다.
    private var photoBusy: Bool {
        photoModel.preparing || photoModel.uploading
    }

    /// 추가 chip 탭. 할 일 · 일정은 시트를 닫고 일정 추가 화면으로, 사진은 시트 위에서 사진 선택기를 띄운다.
    ///
    /// - Parameter action: 탭한 chip.
    private func add(_ action: DayAddAction) {
        switch action {
        case .task, .schedule:
            router.dismissSheet()
            router.push(.createSchedule(initialDate: day.date, initialType: action == .task ? .task : .schedule))
        case .photo:
            showsPhotoPicker = true
        }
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

    /// 썸네일 탭 → 시트를 닫고 사진 전체 보기로 (1.x 와 같이 시트는 다시 열지 않는다).
    ///
    /// - Parameter photo: 탭한 사진.
    private func openPhoto(_ photo: PhotoItem) {
        router.dismissSheet()
        router.push(.photoViewer(photoID: photo.id))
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

/// 헤더 아래 추가 chip (할 일 · 일정 · 사진). 할 일 · 일정은 그 종류로 일정 추가 화면, 사진은 사진 선택기.
private struct AddChips: View {
    /// 표시할 chip (순서대로).
    let actions: [DayAddAction]
    /// 사진 인코딩 · 업로드 중. `사진` chip 아이콘이 진행 표시로 바뀌고 탭을 받지 않는다.
    let photoBusy: Bool
    /// chip 탭 콜백.
    let onAdd: (DayAddAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(actions, id: \.self) { chip($0) }
        }
        .padding(.horizontal, 20)
    }

    private func chip(_ action: DayAddAction) -> some View {
        let busy = action == .photo && photoBusy
        return Button { onAdd(action) } label: {
            HStack(spacing: 6) {
                if busy {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(LinkerColor.textSecondary)
                } else {
                    Image(systemName: action.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                }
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
        .disabled(busy)
        .accessibilityLabel(busy ? "사진 올리는 중" : "\(action.label) 추가")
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

import SwiftUI

/// 일정 등록 · 수정 화면. Kotlin `CreateScheduleScreen.kt` 이식 (Figma 2759:77318).
///
/// 제목 → 공개 범위 (주체가 나일 때만) → 일정 유형 (할 일 / 일정) → 날짜 · 시각 → 반복 → 알림 → 일정 주체 (나 / 공동)
/// → (수정 · 편집 가능 시) 일정 삭제. 상대방 일정은 읽기 전용 ("일정 보기" · 저장 비활성 · 입력 잠금 · 삭제 숨김).
/// 반복 시리즈 인스턴스는 저장 · 삭제 시 "이 스케줄만 / 이후 모든 반복" 을 묻고, 단일 삭제는 한 번 더 확인한다.
struct CreateScheduleView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var mainModel: MainModel?
    @State private var model: CreateScheduleModel

    @State private var repeatSheet = false
    @State private var reminderSheet = false
    @State private var saveScopeAlert = false
    @State private var deleteScopeAlert = false
    /// 단일 일정 · 할 일 삭제 확인 (#471). 반복 시리즈는 ``deleteScopeAlert`` 가 확인을 겸한다.
    @State private var deleteConfirmAlert = false
    @FocusState private var titleFocused: Bool

    /// - Parameters:
    ///   - scheduleID: 수정할 일정 id. nil 이면 신규.
    ///   - initialDate: 신규 일정에 seed 할 날짜. nil 이면 오늘.
    ///   - initialType: 신규 진입 시 기본 종류. nil 이면 일정.
    init(scheduleID: UUID? = nil, initialDate: Date? = nil, initialType: ScheduleEntryType? = nil) {
        _model = State(initialValue: CreateScheduleModel(scheduleID: scheduleID, initialDate: initialDate, initialType: initialType))
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinkerColor.surfaceGray)
            .appNavigationBar(title: navigationTitle)
            .toolbar {
                if model.phase == .ready {
                    ToolbarItem(placement: .topBarTrailing) {
                        // 삭제 중에도 잠가 double-op 를 막는다.
                        SaveActionPill(label: "저장", enabled: model.canEdit && !model.deleting, loading: model.saving) {
                            titleFocused = false
                            if model.isSeriesEdit { saveScopeAlert = true } else { save(nil) }
                        }
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .task { await model.load() }
            .modifier(sheets)
            .appAlert(
                "이 반복 스케줄을 어떻게 저장할까요?",
                isPresented: $saveScopeAlert,
                message: "변경사항을 어디까지 적용할지 선택하세요.",
                actions: [
                    AlertAction("이 스케줄만") { save(.onlyThis) },
                    AlertAction("이후 모든 반복") { save(.thisAndFuture) },
                    AlertAction("취소", style: .cancel),
                ]
            )
            .appAlert(
                "이 반복 스케줄을 어떻게 삭제할까요?",
                isPresented: $deleteScopeAlert,
                message: "삭제 범위를 선택하세요.",
                actions: [
                    AlertAction("이 스케줄만", style: .destructive) { delete(.onlyThis) },
                    AlertAction("이후 모든 반복", style: .destructive) { delete(.thisAndFuture) },
                    AlertAction("취소", style: .cancel),
                ]
            )
            .appAlert(
                model.draft.type == .task ? "할 일을 삭제할까요?" : "일정을 삭제할까요?",
                isPresented: $deleteConfirmAlert,
                message: "삭제하면 되돌릴 수 없어요.",
                actions: [
                    AlertAction("삭제", style: .destructive) { delete(nil) },
                    AlertAction("취소", style: .cancel),
                ]
            )
            .appAlert(
                model.errorMessage ?? "",
                isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }),
                actions: [AlertAction("확인")]
            )
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            FormSkeleton()
        case .failed:
            VStack(spacing: 12) {
                Text("일정을 불러오지 못했어요")
                    .font(.pretendard(15))
                    .foregroundStyle(LinkerColor.textSecondary)
                Button("다시 시도") { Task { await model.load() } }
                    .font(.pretendard(15, weight: .semibold))
                    .buttonStyle(.glass)
            }
        case .ready:
            form
        }
    }

    private var form: some View {
        @Bindable var model = model
        let canEdit = model.canEdit
        return ScrollView {
            VStack(spacing: 20) {
                FormCard {
                    TextField("", text: $model.draft.title, prompt: Text("제목을 입력하세요").foregroundStyle(LinkerColor.placeholderText))
                        .font(.pretendard(17))
                        .foregroundStyle(LinkerColor.textPrimary)
                        .tint(LinkerColor.primaryBlue)
                        .focused($titleFocused)
                        .submitLabel(.done)
                        .padding(16)
                }
                .disabled(!canEdit)

                // 비공개는 주체가 나일 때만 의미 (공동이면 논리 모순).
                if model.draft.owner == .me {
                    FormSection(label: "공개 범위") {
                        FormCard {
                            HStack {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text("비공개").font(.pretendard(17)).foregroundStyle(LinkerColor.textPrimary)
                                    Text("나만 볼 수 있어요").font(.pretendard(13)).foregroundStyle(LinkerColor.textSecondary)
                                }
                                Spacer()
                                AppSwitch(isOn: $model.draft.isPrivate, accessibilityLabel: "비공개")
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .disabled(!canEdit)
                    }
                }

                FormSection(label: "일정 유형") {
                    AppSegmentedControl(ScheduleType.allCases, selection: $model.draft.type) { $0.label }
                        .disabled(!canEdit)
                }

                FormCard {
                    if model.draft.showsAllDayToggle {
                        HStack {
                            Text("종일").font(.pretendard(17)).foregroundStyle(LinkerColor.textPrimary)
                            Spacer()
                            AppSwitch(isOn: $model.draft.allDay, accessibilityLabel: "종일")
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        FormDivider()
                    }
                    // iOS 기본 compact 피커 (#472) — 탭하면 시스템 달력 · 시각 팝업, 고르는 즉시 draft 에 반영.
                    FormPickerRow(label: "시작일") {
                        AppDatePicker("시작일", selection: startDateBinding, in: Self.minDate...Self.maxDate)
                    }
                    FormDivider()
                    FormPickerRow(label: "종료일") {
                        AppDatePicker("종료일", selection: endDateBinding, in: model.draft.startDate.date...Self.maxDate)
                    }
                    if model.draft.showsTimeRows {
                        FormDivider()
                        FormPickerRow(label: "시작 시각") {
                            AppDatePicker("시작 시각", selection: startTimeBinding, displayedComponents: .hourAndMinute)
                        }
                        FormDivider()
                        FormPickerRow(label: "종료 시각") {
                            if let range = endTimeRange {
                                AppDatePicker("종료 시각", selection: endTimeBinding, in: range, displayedComponents: .hourAndMinute)
                            } else {
                                AppDatePicker("종료 시각", selection: endTimeBinding, displayedComponents: .hourAndMinute)
                            }
                        }
                    }
                }
                .simultaneousGesture(TapGesture().onEnded { titleFocused = false })
                .disabled(!canEdit)

                FormSection(label: "반복") {
                    FormCard {
                        FormRow(label: "반복", value: model.draft.repeat.label) { open($repeatSheet) }
                    }
                    .disabled(!canEdit)
                }

                // 알림 (#251): 시간 있는 일정은 시작 몇 분 전, 종일 · 할 일은 하루 중 시각.
                FormSection(label: "알림") {
                    FormCard {
                        if model.draft.showsTimeRows {
                            FormRow(label: "알림", value: ReminderOffset.from(minutes: model.draft.reminderMinutesBefore).label) {
                                open($reminderSheet)
                            }
                        } else {
                            FormPickerRow(label: "알림") {
                                AppDatePicker("알림 시각", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                            }
                        }
                    }
                    .simultaneousGesture(TapGesture().onEnded { titleFocused = false })
                    .disabled(!canEdit)
                }

                // "상대방" 은 고를 수 없다 (파트너에게 일정을 배정할 권한 없음). 상대방 일정 (읽기 전용) 만
                // 보는 사람 관점 그대로 "상대방" 을 보여 준다 (#471).
                FormSection(label: "일정 주체") {
                    AppSegmentedControl(canEdit ? [ScheduleOwner.me, .us] : ScheduleOwner.allCases, selection: ownerBinding) { $0.label }
                        .disabled(!canEdit)
                }

                if model.editing && canEdit {
                    Button {
                        titleFocused = false
                        if model.isSeriesEdit { deleteScopeAlert = true } else { deleteConfirmAlert = true }
                    } label: {
                        ZStack {
                            Text("일정 삭제")
                                .font(.pretendard(15, weight: .semibold))
                                .foregroundStyle(LinkerColor.destructiveRed)
                                .opacity(model.deleting ? 0 : 1)
                            if model.deleting {
                                ProgressView().tint(LinkerColor.destructiveRed).controlSize(.small)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
                        .contentShape(.rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.saving || model.deleting)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
            // 카드 사이 여백 탭이 근처 반복 · 알림 행으로 넘어가지 않게 (#486).
            .absorbsStrayTaps()
        }
        .scrollDismissesKeyboard(.interactively)
        // 종일 일정을 시간 일정으로 바꾸면 비어 있던 시각을 채운다 — 피커가 보여 주는 값이 저장되도록 (#472).
        .onChange(of: model.draft.showsTimeRows, initial: true) { _, shows in
            if shows { model.draft.fillMissingTimes() }
        }
    }

    /// 내비게이션 제목. 상대방 일정은 읽기 전용이라 "일정 보기" (#471).
    private var navigationTitle: String {
        if !model.editing { return "일정 추가" }
        return model.canEdit ? "일정 수정" : "일정 보기"
    }

    /// 주체 세그먼트 바인딩. `draft.owner` 는 이미 보는 사람 관점 (`Schedule.ownerKind(forViewer:)`) 이다.
    /// 편집 가능한데 상대방인 경우는 없지만 (편집 중 상대방은 고를 수 없음) 방어로 나로 보인다. 공동으로 바꾸면 비공개를 끈다.
    private var ownerBinding: Binding<ScheduleOwner> {
        Binding(
            get: { model.canEdit && model.draft.owner == .partner ? .me : model.draft.owner },
            set: { owner in
                guard model.canEdit else { return }
                model.draft.owner = owner
                if owner == .us { model.draft.isPrivate = false }
            }
        )
    }

    /// 행 탭 → 키보드를 내리고 시트를 연다 (#270).
    private func open(_ flag: Binding<Bool>) {
        guard model.canEdit else { return }
        titleFocused = false
        flag.wrappedValue = true
    }

    private func save(_ scope: SeriesEditScope?) {
        Task {
            if await model.save(scope: scope) { finish() }
        }
    }

    private func delete(_ scope: SeriesEditScope?) {
        Task {
            if await model.delete(scope: scope) { finish() }
        }
    }

    /// 저장 · 삭제 완료 → 메인 캘린더 재조회 후 닫기.
    private func finish() {
        mainModel?.refreshSchedules()
        router.pop()
    }

    // MARK: - 날짜 · 시각 바인딩 (#472)

    /// 날짜 선택 하한.
    private static let minDate = CalendarDate(year: 1900, month: 1, day: 1).date
    /// 날짜 선택 상한 — 올해 + 100년 말일.
    private static var maxDate: Date { CalendarDate(year: CalendarDate.today.year + 100, month: 12, day: 31).date }

    /// 시각 피커가 쓰는 기준일 (날짜 부분은 의미 없음, 시 · 분만 읽는다).
    private var timeReferenceDay: Date { Calendar.current.startOfDay(for: .now) }

    /// 시작일. 종료일보다 뒤로 옮기면 종료일도 따라간다.
    private var startDateBinding: Binding<Date> {
        Binding(
            get: { model.draft.startDate.date },
            set: { picked in
                let start = CalendarDate(picked)
                model.draft.startDate = start
                if model.draft.endDate < start { model.draft.endDate = start }
            }
        )
    }

    /// 종료일 (시작일 이상).
    private var endDateBinding: Binding<Date> {
        Binding(
            get: { model.draft.endDate.date },
            set: { model.draft.endDate = max(CalendarDate($0), model.draft.startDate) }
        )
    }

    /// `"HH:mm"` 시각 바인딩. 비었거나 형식이 다르면 `fallback` 을 보여 준다.
    ///
    /// - Parameters:
    ///   - get: 현재 `"HH:mm"`.
    ///   - fallback: 표시용 기본 `"HH:mm"`.
    ///   - set: 고른 `"HH:mm"` 반영.
    /// - Returns: 기준일의 그 시각 `Date` 바인딩.
    private func timeBinding(_ get: @escaping () -> String?, fallback: String, set: @escaping (String) -> Void) -> Binding<Date> {
        let day = timeReferenceDay
        return Binding(
            get: { HourMinuteText.date(get(), on: day) ?? HourMinuteText.date(fallback, on: day) ?? day },
            set: { set(HourMinuteText.string(from: $0)) }
        )
    }

    /// 시작 시각. 같은 날 일정은 종료 시각도 같이 옮겨 길이를 유지한다 (#471).
    private var startTimeBinding: Binding<Date> {
        timeBinding({ model.draft.startTime }, fallback: "10:00") { model.draft.moveStartTime(to: $0) }
    }

    /// 종료 시각.
    private var endTimeBinding: Binding<Date> {
        timeBinding({ model.draft.endTime }, fallback: "11:00") { model.draft.endTime = $0 }
    }

    /// 종일 · 할 일 알림 시각.
    private var reminderTimeBinding: Binding<Date> {
        timeBinding({ model.draft.reminderTime }, fallback: ScheduleDraft.defaultTaskReminderTime) { model.draft.reminderTime = $0 }
    }

    /// 같은 날 일정이면 종료 시각은 시작 시각 ~ 23:55 만. 여러 날 일정은 제한 없음.
    private var endTimeRange: ClosedRange<Date>? {
        let day = timeReferenceDay
        guard model.draft.startDate == model.draft.endDate,
              let start = HourMinuteText.date(model.draft.startTime, on: day),
              let last = HourMinuteText.date(HourMinuteText.format(totalMinutes: HourMinuteText.lastSlotOfDay), on: day)
        else { return nil }
        return start...max(start, last)
    }

    // MARK: - 시트

    private var sheets: some ViewModifier {
        ScheduleSheets(model: model, repeatSheet: $repeatSheet, reminderSheet: $reminderSheet)
    }
}

/// 반복 · 알림 선택 시트 묶음. 날짜 · 시각은 폼 안의 iOS 기본 피커가 맡는다 (#472).
private struct ScheduleSheets: ViewModifier {
    @Bindable var model: CreateScheduleModel
    @Binding var repeatSheet: Bool
    @Binding var reminderSheet: Bool

    func body(content: Content) -> some View {
        let draft = model.draft
        content
            .appBottomSheet(isPresented: $repeatSheet, sizing: .detents([.large])) {
                RepeatPickerSheet(current: draft.repeat, currentEndDate: draft.repeatEndDate, anchorDate: draft.startDate) { rule, end in
                    model.draft.repeat = rule
                    model.draft.repeatEndDate = end
                    repeatSheet = false
                }
            }
            .listBottomSheet(
                isPresented: $reminderSheet,
                options: ReminderOffset.allCases,
                selection: ReminderOffset.from(minutes: draft.reminderMinutesBefore),
                label: \.label
            ) { picked in
                model.draft.reminderMinutesBefore = picked.minutesBefore
            }
    }
}

// MARK: - 폼 조각

/// 섹션 라벨 + 내용.
private struct FormSection<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(label, horizontalPadding: 4)
            content()
        }
    }
}

/// 흰 라운드 카드.
private struct FormCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .frame(maxWidth: .infinity)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
    }
}

/// 라벨 · 값 · `›` 행. 탭하면 선택 시트.
private struct FormRow: View {
    let label: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(label).foregroundStyle(LinkerColor.textPrimary)
                Spacer()
                HStack(spacing: 6) {
                    Text(value).foregroundStyle(LinkerColor.textSecondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LinkerColor.chevron)
                }
            }
            .font(.pretendard(17))
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// 라벨 · iOS 기본 compact 피커 행 (#472). 피커가 탭 영역 · 값 표시를 맡는다.
private struct FormPickerRow<Picker: View>: View {
    let label: String
    @ViewBuilder let picker: () -> Picker

    var body: some View {
        HStack {
            Text(label)
                .font(.pretendard(17))
                .foregroundStyle(LinkerColor.textPrimary)
            Spacer(minLength: 12)
            picker()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct FormDivider: View {
    var body: some View {
        Rectangle().fill(LinkerColor.separatorGrouped).frame(height: 0.5)
    }
}

/// 편집 대상 조회 중 스켈레톤.
private struct FormSkeleton: View {
    var body: some View {
        VStack(spacing: 20) {
            SkeletonBox(RoundedRectangle(cornerRadius: 18)).frame(height: 56)
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    SkeletonBar(width: 60, height: 12, color: LinkerColor.skeletonLabel)
                    SkeletonBox(RoundedRectangle(cornerRadius: 18)).frame(height: 44)
                }
            }
            SkeletonBox(RoundedRectangle(cornerRadius: 18)).frame(height: 200)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityLabel("불러오는 중")
    }
}

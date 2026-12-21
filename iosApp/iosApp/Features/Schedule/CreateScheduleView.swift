import SwiftUI

/// 일정 등록 · 수정 화면. Kotlin `CreateScheduleScreen.kt` 이식 (Figma 2759:77318).
///
/// 제목 → 공개 범위 (주체가 나일 때만) → 일정 유형 (할 일 / 일정) → 날짜 · 시각 → 반복 → 알림 → 일정 주체 (나 / 공동)
/// → (수정 · 편집 가능 시) 일정 삭제. 상대방 일정은 읽기 전용 (저장 비활성 · 입력 잠금 · 삭제 숨김).
/// 반복 시리즈 인스턴스는 저장 · 삭제 시 "이 스케줄만 / 이후 모든 반복" 을 묻고, 단일 삭제는 한 번 더 확인한다.
struct CreateScheduleView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var mainModel: MainModel?
    @State private var model: CreateScheduleModel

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
            .linkerNavigationBar(title: navigationTitle, trailing: saveAction)
            .task { await model.load() }
            .task { await autofocusTitleIfCreating() }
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
            LoadingContent()
        case .failed:
            VStack(spacing: 12) {
                Text("일정을 불러오지 못했어요")
                    .font(.linker(15))
                    .foregroundStyle(LinkerColor.textSecondary)
                Button("다시 시도") { Task { await model.load() } }
                    .font(.linker(15, weight: .semibold))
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
                        .font(.linker(17))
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
                                    Text("비공개").font(.linker(17)).foregroundStyle(LinkerColor.textPrimary)
                                    Text("나만 볼 수 있어요").font(.linker(13)).foregroundStyle(LinkerColor.textSecondary)
                                }
                                Spacer()
                                AppSwitch(isOn: $model.draft.isPrivate, accessibilityLabel: "비공개")
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                        }
                        .dismissesKeyboardOnTap()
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
                            Text("종일").font(.linker(17)).foregroundStyle(LinkerColor.textPrimary)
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
                .dismissesKeyboardOnTap()
                .disabled(!canEdit)

                // 반복 (#504): iOS 캘린더처럼 메뉴 피커 → 반복이 있으면 (매주는 요일 ·) 종료 날짜 행이 붙는다.
                FormSection(label: "반복") {
                    FormCard {
                        FormPickerRow(label: "반복") {
                            FormMenuPicker("반복", options: RepeatKind.allCases, selection: repeatKindBinding) { $0.label }
                        }
                        if case let .weekly(days) = model.draft.repeat {
                            FormDivider()
                            WeekdayChipsRow(selection: days) { model.draft.repeat = .weekly($0) }
                        }
                        if model.draft.repeat != .none {
                            FormDivider()
                            FormPickerRow(label: "반복 종료") {
                                AppDatePicker("반복 종료", selection: repeatEndBinding, in: repeatEndDateRange)
                            }
                        }
                    }
                    .dismissesKeyboardOnTap()
                    .disabled(!canEdit)
                }

                // 알림 (#251): 시간 있는 일정은 시작 몇 분 전, 종일 · 할 일은 하루 중 시각. 할 일은 토글로 끌 수 있다 (#562 · #578).
                FormSection(label: "알림") {
                    FormCard {
                        if model.draft.showsTimeRows {
                            FormPickerRow(label: "알림") {
                                FormMenuPicker("알림", options: ReminderOffset.allCases, selection: reminderOffsetBinding) { $0.label }
                            }
                        } else if model.draft.type == .task {
                            // 할 일 (#578): 「알림」 토글 → 켜져 있으면 알림 시각 행이 붙는다. 꺼도 시각은 draft 에 남는다.
                            FormPickerRow(label: "알림") {
                                AppSwitch(isOn: $model.draft.reminderEnabled, accessibilityLabel: "알림")
                            }
                            if model.draft.reminderEnabled {
                                FormDivider()
                                FormPickerRow(label: "알림 시각") {
                                    AppDatePicker("알림 시각", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                                }
                            }
                        } else {
                            FormPickerRow(label: "알림") {
                                AppDatePicker("알림 시각", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                            }
                        }
                    }
                    .dismissesKeyboardOnTap()
                    .disabled(!canEdit)
                }

                // "상대방" 은 고를 수 없다 (파트너에게 일정을 배정할 권한 없음). 상대방 일정 (읽기 전용) 만
                // 보는 사람 관점 그대로 "상대방" 을 보여 준다 (#471).
                FormSection(label: "일정 주체") {
                    AppSegmentedControl(canEdit ? [ScheduleOwner.me, .us] : ScheduleOwner.allCases, selection: ownerBinding) { $0.label }
                        .disabled(!canEdit)
                }

                if model.editing && canEdit {
                    DestructiveButton("일정 삭제", loading: model.deleting) {
                        titleFocused = false
                        if model.isSeriesEdit { deleteScopeAlert = true } else { deleteConfirmAlert = true }
                    }
                    .disabled(model.saving || model.deleting)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
            // 카드 사이 여백 탭이 근처 반복 · 알림 행으로 넘어가지 않게 (#486). 여백 탭은 키보드도 내린다.
            .absorbsStrayTaps(onTap: Keyboard.dismiss)
        }
        // 내용 아래 남는 배경을 탭해도 키보드를 내린다.
        .absorbsStrayTaps(onTap: Keyboard.dismiss)
        .scrollsToTopOnTitleTap()
        .scrollDismissesKeyboard(.interactively)
        // 세그먼트는 UIKit 컨트롤이 터치를 직접 받아 탭 제스처가 안 닿는다 — 선택이 바뀌면 키보드를 내린다.
        .onChange(of: model.draft.type) { Keyboard.dismiss() }
        .onChange(of: model.draft.owner) { Keyboard.dismiss() }
        // 종일 일정을 시간 일정으로 바꾸면 비어 있던 시각을 채운다 — 피커가 보여 주는 값이 저장되도록 (#472).
        .onChange(of: model.draft.showsTimeRows, initial: true) { _, shows in
            if shows { model.draft.fillMissingTimes() }
        }
    }

    /// 내비게이션 바 우측 "저장". 불러오기 전에는 없고, 읽기 전용 · 삭제 중에는 비활성 (double-op 방지), 저장 중에는 인디케이터.
    private var saveAction: NavigationBarTrailing? {
        guard model.phase == .ready else { return nil }
        return .text("저장", isEnabled: model.canEdit && !model.deleting, isLoading: model.saving) {
            titleFocused = false
            if model.isSeriesEdit { saveScopeAlert = true } else { save(nil) }
        }
    }

    /// 내비게이션 제목. 새 일정은 "일정 추가", 기존 일정은 편집 가능 여부와 무관하게 "일정 상세" (#510).
    private var navigationTitle: String {
        if !model.editing { return "일정 추가" }
        return "일정 상세"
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

    /// 신규 일정이면 push 전환이 끝난 뒤 제목 칸에 포커스를 준다 (#607). 수정 화면은 건드리지 않는다.
    /// 전환 도중 키보드가 올라오면 애니메이션이 끊기므로 ``titleAutofocusDelay`` 만큼 기다린다.
    private func autofocusTitleIfCreating() async {
        guard !model.editing else { return }
        do { try await Task.sleep(for: Self.titleAutofocusDelay) } catch { return }
        titleFocused = true
    }

    /// 저장 · 삭제 완료 → 메인 캘린더 재조회 후 닫기.
    private func finish() {
        mainModel?.refreshSchedules()
        router.pop()
    }

    /// 신규 진입 시 제목 자동 포커스 지연 — push 전환 (~0.35초) 이 끝난 뒤 키보드가 올라오도록 (#607).
    private static let titleAutofocusDelay: Duration = .milliseconds(450)

    // MARK: - 날짜 · 시각 바인딩 (#472)

    /// 날짜 선택 하한.
    private static let minDate = CalendarDate(year: 1900, month: 1, day: 1).date
    /// 날짜 선택 상한 — 올해 + 100년 말일.
    private static var maxDate: Date { CalendarDate(year: CalendarDate.today.year + 100, month: 12, day: 31).date }

    /// 시각 피커가 쓰는 기준일 (날짜 부분은 의미 없음, 시 · 분만 읽는다).
    private var timeReferenceDay: Date { Calendar.current.startOfDay(for: .now) }

    /// 시작일. 종료일보다 뒤로 옮기면 종료일도 따라가고, 반복 규칙 · 반복 종료일도 새 시작일에 맞춘다 (#504).
    private var startDateBinding: Binding<Date> {
        Binding(
            get: { model.draft.startDate.date },
            set: { model.moveStartDate(to: CalendarDate($0)) }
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

    // MARK: - 반복 · 알림 바인딩 (#504)

    /// 반복 종류 메뉴 바인딩.
    private var repeatKindBinding: Binding<RepeatKind> {
        Binding(get: { model.draft.repeat.kind }, set: { model.selectRepeat($0) })
    }

    /// 반복 종료 날짜. 고르면 이후 종류 · 시작일이 바뀌어도 유지한다.
    private var repeatEndBinding: Binding<Date> {
        Binding(
            get: { model.draft.clampedRepeatEnd(model.draft.repeatEndDate ?? model.draft.startDate).date },
            set: { model.selectRepeatEnd(CalendarDate($0)) }
        )
    }

    /// 반복 종료 날짜 선택 범위.
    private var repeatEndDateRange: ClosedRange<Date> {
        let range = model.draft.repeatEndRange
        return range.lowerBound.date...range.upperBound.date
    }

    /// 시간 있는 일정의 알림 (시작 몇 분 전) 메뉴 바인딩.
    private var reminderOffsetBinding: Binding<ReminderOffset> {
        Binding(
            get: { model.draft.reminderOffset },
            set: { model.draft.selectReminder($0) }
        )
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

/// iOS 기본 메뉴 피커 (`Picker` `.menu`, #504). 값 + `⌃⌄` 를 탭하면 시스템 팝업 메뉴가 뜨고, 고른 항목에 체크가 붙는다.
///
/// iOS 캘린더 · 설정의 「반복」 · 「알림」 행과 같은 모양. 라벨은 행이 그리므로 숨기고 접근성 라벨로만 쓴다.
private struct FormMenuPicker<Option: Hashable>: View {
    let title: String
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    /// - Parameters:
    ///   - title: 접근성 라벨.
    ///   - options: 메뉴 항목 (표시 순서).
    ///   - selection: 선택 바인딩.
    ///   - label: 항목 표시 문자열.
    init(_ title: String, options: [Option], selection: Binding<Option>, label: @escaping (Option) -> String) {
        self.title = title
        self.options = options
        _selection = selection
        self.label = label
    }

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options, id: \.self) { Text(label($0)).tag($0) }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .tint(LinkerColor.textSecondary)
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// 매주 반복 요일 (다중 선택) 행. 마지막 남은 요일은 끌 수 없다 — 요일 없는 매주는 저장되지 않는다.
private struct WeekdayChipsRow: View {
    let selection: Set<Weekday>
    let onChange: (Set<Weekday>) -> Void

    /// - Parameters:
    ///   - selection: 선택된 요일.
    ///   - onChange: 바뀐 요일 집합.
    init(selection: Set<Weekday>, onChange: @escaping (Set<Weekday>) -> Void) {
        self.selection = selection
        self.onChange = onChange
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Weekday.allCases, id: \.self) { day in
                let selected = selection.contains(day)
                Button {
                    var next = selection
                    if selected { next.remove(day) } else { next.insert(day) }
                    guard !next.isEmpty else { return }
                    onChange(next)
                } label: {
                    Text(day.koreanShort)
                        .font(.linker(15, weight: .medium))
                        .foregroundStyle(selected ? LinkerColor.surfaceCard : LinkerColor.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(selected ? LinkerColor.textPrimary : LinkerColor.surfaceGray, in: .circle)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(day.koreanShort)요일")
                .accessibilityAddTraits(selected ? .isSelected : [])
                if day != Weekday.allCases.last { Spacer(minLength: 0) }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// 라벨 · iOS 기본 compact 피커 행 (#472). 피커가 탭 영역 · 값 표시를 맡는다.
private struct FormPickerRow<Picker: View>: View {
    let label: String
    @ViewBuilder let picker: () -> Picker

    var body: some View {
        HStack {
            Text(label)
                .font(.linker(17))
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

import SwiftUI

/// 기념일 추가 · 수정 시트 (Kotlin `AddAnniversarySheet` + 수정 모드).
///
/// 상단 ✕ · 타이틀, 제목 입력 카드, 날짜 · 매년 반복 카드, 하단 "저장". 제목이 비면 저장할 수 없다.
struct AnniversaryEditorSheet: View {
    /// 추가 / 수정 대상.
    let target: AnniversaryEditorTarget
    /// 저장 · 삭제 진행 중.
    let busy: Bool
    /// 저장 탭 — 앞뒤 공백을 뺀 제목으로 확정된 입력값.
    let onConfirm: (AnniversaryDraft) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: AnniversaryDraft
    @State private var datePickerShown = false
    @FocusState private var titleFocused: Bool

    /// - Parameters:
    ///   - target: 추가 / 수정 대상. 수정이면 기존 값으로 채운다.
    ///   - busy: 저장 · 삭제 진행 중.
    ///   - onConfirm: 저장 탭 콜백.
    init(target: AnniversaryEditorTarget, busy: Bool, onConfirm: @escaping (AnniversaryDraft) -> Void) {
        self.target = target
        self.busy = busy
        self.onConfirm = onConfirm
        switch target {
        case .new:
            _draft = State(initialValue: AnniversaryDraft(title: "", date: .today(), repeatYearly: true))
        case let .edit(item):
            _draft = State(initialValue: AnniversaryDraft(
                title: item.title,
                date: CalendarDay(isoString: item.date) ?? .today(),
                repeatYearly: item.repeatYearly
            ))
        }
    }

    private var trimmedTitle: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canSave: Bool { !trimmedTitle.isEmpty && !busy }

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                Text(target == .new ? "기념일 추가" : "기념일 수정")
                    .font(.pretendard(17, weight: .semibold))
                    .foregroundStyle(LinkerColor.textPrimary)
                HStack {
                    CircleCloseButton { dismiss() }
                    Spacer()
                }
            }
            .frame(height: 44)

            AppInputCard(label: "제목", text: $draft.title, placeholder: "예: 처음 만난 날", labelWidth: 72)
                .focused($titleFocused)
                .submitLabel(.done)
                .onChange(of: draft.title) { _, title in
                    // DB VARCHAR(60) 초과는 서버가 거부하므로 입력 단계에서 자른다.
                    if title.count > AnniversariesRepository.titleMaxLength {
                        draft.title = String(title.prefix(AnniversariesRepository.titleMaxLength))
                    }
                }

            VStack(spacing: 0) {
                Button {
                    titleFocused = false
                    datePickerShown = true
                } label: {
                    HStack(spacing: 6) {
                        Text("날짜")
                            .font(.pretendard(17))
                            .foregroundStyle(LinkerColor.textPrimary)
                        Spacer()
                        Text(anniversaryDateText(draft.date))
                            .font(.pretendard(17))
                            .foregroundStyle(LinkerColor.textSecondary)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LinkerColor.chevron)
                    }
                    .frame(height: 52)
                    .padding(.horizontal, 16)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)

                Rectangle()
                    .fill(LinkerColor.separator)
                    .frame(height: 0.5)
                    .padding(.leading, 16)

                HStack {
                    Text("매년 반복")
                        .font(.pretendard(17))
                        .foregroundStyle(LinkerColor.textPrimary)
                    Spacer()
                    AppSwitch(isOn: $draft.repeatYearly, accessibilityLabel: "매년 반복")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 14))

            Spacer(minLength: 0)

            PrimaryButton(busy ? "저장 중…" : "저장") {
                guard canSave else { return }
                onConfirm(AnniversaryDraft(title: trimmedTitle, date: draft.date, repeatYearly: draft.repeatYearly))
            }
            .disabled(!canSave)
        }
        .padding(16)
        .onAppear { if target == .new { titleFocused = true } }
        .yearMonthDayPickerSheet(
            isPresented: $datePickerShown,
            date: draft.date.startOfDay(),
            in: Self.dateRange(),
            onConfirm: { draft.date = CalendarDay(date: $0) }
        )
    }

    /// 선택 범위: 1900-01-01 ~ (올해 + 100)-12-31 (Kotlin 과 같음).
    private static func dateRange() -> ClosedRange<Date> {
        let today = CalendarDay.today()
        return CalendarDay(year: 1900, month: 1, day: 1).startOfDay()...CalendarDay(year: today.year + 100, month: 12, day: 31).startOfDay()
    }
}

#if DEBUG
#Preview("Add") {
    AnniversaryEditorSheet(target: .new, busy: false) { _ in }
        .background(LinkerColor.surfaceGray)
}
#endif

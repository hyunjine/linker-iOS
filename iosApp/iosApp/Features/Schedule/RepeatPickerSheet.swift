import SwiftUI

/// 일정 반복 규칙 선택 시트 본문. Kotlin `RepeatPickerSheet.kt` 이식 (Figma "일정 반복 기능").
///
/// 5개 옵션 (안 함 · 매일 · 매주 · 매월 · 매년) → 선택에 따른 세부 설정 (요일 · 날짜 · 월) → 종료 날짜 휠 → "완료".
/// 드래그 다운 · 스크림은 취소, "완료" 만 확정한다. 반복 없음이면 종료일은 nil 로 넘어간다.
///
/// 종료일 기본값은 시작일 자체다 — 예전에 1년 뒤로 두었다가 연도 휠을 못 보고 저장해 365개 시리즈가 생긴 사고가 있어
/// 명시적으로 고르지 않으면 1건짜리 시리즈만 생기게 한다.
struct RepeatPickerSheet: View {
    /// 기본값 산정 기준 (일정 시작일). 종료일 최소값이기도 하다.
    let anchorDate: CalendarDate
    /// "완료" — (규칙, 종료일).
    let onConfirm: (RepeatRule, CalendarDate?) -> Void

    @State private var rule: RepeatRule
    @State private var endDate: Date

    /// - Parameters:
    ///   - current: 지금 규칙.
    ///   - currentEndDate: 지금 종료일. nil 이면 시작일.
    ///   - anchorDate: 일정 시작일.
    ///   - onConfirm: 확정 콜백.
    init(current: RepeatRule, currentEndDate: CalendarDate?, anchorDate: CalendarDate, onConfirm: @escaping (RepeatRule, CalendarDate?) -> Void) {
        self.anchorDate = anchorDate
        self.onConfirm = onConfirm
        _rule = State(initialValue: current)
        _endDate = State(initialValue: max(currentEndDate ?? anchorDate, anchorDate).date)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(RepeatKind.allCases, id: \.self) { kind in
                        OptionRow(label: kind.label, selected: rule.kind == kind) {
                            rule = kind.rule(from: rule, anchor: anchorDate)
                        }
                    }
                    subConfig
                    if rule != .none {
                        SectionDivider()
                        SubHeader(text: "종료 날짜")
                        // 최대 10년 뒤 — 전개 상한 (1000) 안에서 충분한 범위.
                        DateWheelPicker(
                            date: $endDate,
                            mode: .date,
                            minimum: anchorDate.date,
                            maximum: CalendarDate(year: anchorDate.year + 10, month: 12, day: 31).date
                        )
                        .frame(height: 216)
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollBounceBehavior(.basedOnSize)

            PrimaryButton("완료") {
                onConfirm(rule, rule == .none ? nil : max(CalendarDate(endDate), anchorDate))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder
    private var subConfig: some View {
        switch rule {
        case .none, .daily:
            EmptyView()
        case let .weekly(days):
            SectionDivider()
            SubHeader(text: "반복 요일")
            HStack {
                ForEach(Weekday.allCases, id: \.self) { day in
                    ChoiceChip(label: day.koreanShort, selected: days.contains(day), shape: .circle, width: 40) {
                        var next = days
                        if next.contains(day) { next.remove(day) } else { next.insert(day) }
                        rule = .weekly(next)
                    }
                    if day != .saturday { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 4)
            .padding(.bottom, 12)
        case let .monthly(day):
            SectionDivider()
            SubHeader(text: "반복 날짜")
            DayGrid(selected: day) { rule = .monthly(day: $0) }
        case let .yearly(month, day):
            SectionDivider()
            SubHeader(text: "반복 월")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(1...12, id: \.self) { m in
                    ChoiceChip(label: "\(m)월", selected: m == month, shape: .rounded, width: nil) {
                        rule = .yearly(month: m, day: day)
                    }
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 4)
            .padding(.bottom, 8)
            SubHeader(text: "반복 일")
            DayGrid(selected: day) { rule = .yearly(month: month, day: $0) }
        }
    }
}

/// 옵션 한 행. 선택된 행은 우측 체크.
private struct OptionRow: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(label)
                    .linkerFont(.body)
                    .foregroundStyle(LinkerColor.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(LinkerColor.textPrimary)
                        .accessibilityLabel("선택됨")
                }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 14)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: selected)
    }
}

private struct SectionDivider: View {
    var body: some View {
        Rectangle()
            .fill(LinkerColor.separatorGrouped)
            .frame(height: 1)
            .padding(.horizontal, 30)
    }
}

private struct SubHeader: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.pretendard(13, weight: .medium))
            .foregroundStyle(LinkerColor.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 30)
            .padding(.top, 16)
            .padding(.bottom, 12)
    }
}

/// 1 ... 31 일 선택 grid (7열).
private struct DayGrid: View {
    let selected: Int
    let onSelect: (Int) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
            ForEach(1...31, id: \.self) { d in
                ChoiceChip(label: "\(d)", selected: d == selected, shape: .rounded, width: nil) { onSelect(d) }
            }
        }
        .padding(.horizontal, 30)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }
}

/// 선택 chip — 선택 시 진한 배경 + 흰 글자, 아니면 흰 배경 + 옅은 테두리.
private struct ChoiceChip: View {
    enum ChipShape { case circle, rounded }

    let label: String
    let selected: Bool
    let shape: ChipShape
    /// 고정 폭. nil 이면 칸을 채운다.
    let width: CGFloat?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.pretendard(15, weight: .medium))
                .foregroundStyle(selected ? Color.white : LinkerColor.textPrimary)
                .frame(width: width, height: 40)
                .frame(maxWidth: width == nil ? .infinity : nil)
                .background { background }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var background: some View {
        switch shape {
        case .circle:
            Circle().fill(selected ? LinkerColor.textPrimary : LinkerColor.surfaceCard)
                .overlay { if !selected { Circle().strokeBorder(LinkerColor.separatorGrouped) } }
        case .rounded:
            RoundedRectangle(cornerRadius: 10).fill(selected ? LinkerColor.textPrimary : LinkerColor.surfaceCard)
                .overlay { if !selected { RoundedRectangle(cornerRadius: 10).strokeBorder(LinkerColor.separatorGrouped) } }
        }
    }
}

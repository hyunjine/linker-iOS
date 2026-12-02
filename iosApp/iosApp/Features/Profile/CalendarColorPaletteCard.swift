import SwiftUI

/// 캘린더 색 프리셋 8개 + 커스텀 스와치를 한 줄로 고르는 흰 카드. 프로필 설정 · 편집 ("내 캘린더 색상") 과
/// 커플 관리 ("공동 캘린더 색상") 가 함께 쓴다. Kotlin `ColorPickerCard` · `UsCalendarColorSection` 의 스와치 행 이식.
struct CalendarColorPaletteCard: View {
    /// 현재 색 id (프리셋 id 또는 `#RRGGBB`).
    let selectedID: String
    /// 카드 모서리 반경 (프로필 12 · 커플 16).
    var cornerRadius: CGFloat = 12
    /// 카드 세로 안쪽 여백 (프로필 10 · 커플 12).
    var verticalPadding: CGFloat = 10
    /// 프리셋 선택.
    let onSelect: (String) -> Void
    /// 커스텀 (무지개) 스와치 탭 — 보통 커스텀 색상 시트를 연다.
    let onCustom: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(LinkerColor.calendarPresets.enumerated()), id: \.offset) { index, preset in
                if index > 0 { Spacer(minLength: 0) }
                CalendarColorSwatch(color: preset.color, selected: preset.id == selectedID) {
                    onSelect(preset.id)
                }
            }
            Spacer(minLength: 0)
            CustomColorSwatch(
                ringColor: LinkerColor.isCustomHexColorId(selectedID) ? LinkerColor.calendarColor(for: selectedID) : nil,
                action: onCustom
            )
        }
        .padding(.horizontal, 20)
        .padding(.vertical, verticalPadding)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: cornerRadius))
    }
}

/// 프리셋 색 스와치. 선택되면 2pt 색 링 + 안쪽 22pt 원, 아니면 28pt 원 (Compose `ColorSwatch`).
private struct CalendarColorSwatch: View {
    let color: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if selected {
                    Circle().strokeBorder(color, lineWidth: 2)
                    Circle().fill(color).frame(width: 22, height: 22)
                } else {
                    Circle().fill(color).frame(width: 28, height: 28)
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview {
    VStack(spacing: 16) {
        CalendarColorPaletteCard(selectedID: "blue", onSelect: { _ in }, onCustom: {})
        CalendarColorPaletteCard(selectedID: "#123456", cornerRadius: 16, verticalPadding: 12, onSelect: { _ in }, onCustom: {})
    }
    .padding(16)
    .background(LinkerColor.surfaceGray)
}

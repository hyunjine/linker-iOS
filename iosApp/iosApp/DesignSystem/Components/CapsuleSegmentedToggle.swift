import SwiftUI

/// 캡슐 모양 세그먼트 토글. 회색 트랙 위에 고른 항목만 흰 pill + 그림자로 띄운다.
///
/// Figma `DayView / Toggle` (505:2468) — 높이 34 (트랙 안쪽 여백 3 + 세그먼트 상하 6), 글자 13.
/// 고른 항목은 Semibold · 기본 글자색, 나머지는 Medium · 보조 글자색.
///
/// ```swift
/// CapsuleSegmentedToggle(options: DayDetailViewMode.allCases, selection: $mode) { $0.label }
/// ```
struct CapsuleSegmentedToggle<Option: Hashable>: View {
    /// 표시할 항목 (왼쪽부터).
    let options: [Option]
    /// 고른 항목.
    @Binding var selection: Option
    /// 항목 라벨.
    let label: (Option) -> String

    @Namespace private var pill

    /// - Parameters:
    ///   - options: 표시할 항목 (왼쪽부터).
    ///   - selection: 고른 항목.
    ///   - label: 항목 라벨.
    init(options: [Option], selection: Binding<Option>, label: @escaping (Option) -> String) {
        self.options = options
        self._selection = selection
        self.label = label
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { segment($0) }
        }
        .padding(3)
        .background(LinkerColor.segmentTrack, in: .capsule)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func segment(_ option: Option) -> some View {
        let isSelected = option == selection
        return Button {
            guard !isSelected else { return }
            withAnimation(.snappy(duration: 0.25)) { selection = option }
        } label: {
            Text(label(option))
                .font(.linker(13, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? LinkerColor.textPrimary : LinkerColor.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(LinkerColor.surfaceCard)
                            .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var selection = "목록"
    CapsuleSegmentedToggle(options: ["목록", "타임라인"], selection: $selection) { $0 }
        .padding()
}

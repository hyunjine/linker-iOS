import SwiftUI

/// 탭 후 `onSelect` 발화 전 체크 표시가 보이도록 두는 시간. iOS Reminders / Settings 감각.
private let selectionRevealDelay: Duration = .milliseconds(300)

/// iOS 스타일 단일 선택 리스트 (Compose `ListBottomSheet` 의 시트 본문). CTA 없이 탭으로 확정.
///
/// 탭하면 체크가 즉시 이동하고 300ms 뒤 `onSelect` 가 불린다. 그 사이 다른 행 탭은 무시해 중복 선택을 막는다.
/// 보통은 직접 쓰지 않고 `.listBottomSheet(...)` 로 띄운다.
struct ListSheetContent<Option: Hashable>: View {
    /// 표시할 항목 (위 → 아래).
    let options: [Option]
    /// 현재 선택된 항목. `nil` 이면 체크 없음.
    let selection: Option?
    /// 항목 → 표시 문자열.
    let label: (Option) -> String
    /// 지연 후 확정 콜백.
    let onSelect: (Option) -> Void

    @State private var pending: Option?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button {
                    guard pending == nil else { return }
                    pending = option
                } label: {
                    HStack(spacing: 10) {
                        Text(label(option))
                            .linkerFont(.body)
                            .foregroundStyle(LinkerColor.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if option == (pending ?? selection) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(LinkerColor.textPrimary)
                                .accessibilityLabel("선택됨")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 20)
        .sensoryFeedback(.selection, trigger: pending)
        .task(id: pending) {
            guard let target = pending else { return }
            try? await Task.sleep(for: selectionRevealDelay)
            onSelect(target)
        }
    }
}

extension View {
    /// 단일 선택 리스트 바텀시트 (Compose `ListBottomSheet`).
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩. 선택이 확정되면 자동으로 `false` 가 된다.
    ///   - options: 표시할 항목 (위 → 아래).
    ///   - selection: 현재 선택된 항목.
    ///   - label: 항목 → 표시 문자열.
    ///   - onSelect: 행 탭 300ms 뒤 호출. 시트 닫기는 이 modifier 가 처리한다.
    /// - Returns: 시트가 붙은 뷰.
    func listBottomSheet<Option: Hashable>(
        isPresented: Binding<Bool>,
        options: [Option],
        selection: Option?,
        label: @escaping (Option) -> String,
        onSelect: @escaping (Option) -> Void
    ) -> some View {
        appBottomSheet(isPresented: isPresented) {
            ListSheetContent(options: options, selection: selection, label: label) { option in
                onSelect(option)
                isPresented.wrappedValue = false
            }
        }
    }
}

#Preview("ListBottomSheet") {
    @Previewable @State var shown = true
    @Previewable @State var sort = "최신순"
    Button("정렬: \(sort)") { shown = true }
        .listBottomSheet(
            isPresented: $shown,
            options: ["최신순", "오래된순", "이름순"],
            selection: sort,
            label: { $0 },
            onSelect: { sort = $0 }
        )
}

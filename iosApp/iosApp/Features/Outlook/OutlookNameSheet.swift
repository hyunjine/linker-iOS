import SwiftUI

extension View {
    /// 팀 캘린더에 쓰는 내 이름을 입력받는 시트 (#242). `재택(양현진) 09:00-18:00` 의 괄호 안 이름과 같아야
    /// 내 재택으로 가져온다. 빈 값은 저장할 수 없다. Kotlin `OutlookNameSheet.kt` 이식.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부. ✕ · 바깥 스와이프 · 저장 시 false.
    ///   - initial: 열릴 때 표시할 값 (저장된 이름 또는 빈 문자열).
    ///   - onConfirm: 저장. trim 된 이름 전달.
    /// - Returns: 시트가 붙은 뷰.
    func outlookNameSheet(isPresented: Binding<Bool>, initial: String, onConfirm: @escaping (String) -> Void) -> some View {
        appBottomSheet(isPresented: isPresented, background: LinkerColor.surfaceGray, showsDragIndicator: false) {
            OutlookNameSheetContent(
                initial: initial,
                onCancel: { isPresented.wrappedValue = false },
                onConfirm: { name in
                    isPresented.wrappedValue = false
                    onConfirm(name)
                }
            )
        }
    }
}

/// ``SwiftUI/View/outlookNameSheet(isPresented:initial:onConfirm:)`` 의 내용.
struct OutlookNameSheetContent: View {
    /// ✕ 탭.
    let onCancel: () -> Void
    /// 저장 탭 · 키보드 완료. trim 된 이름.
    let onConfirm: (String) -> Void

    @State private var value: String
    @FocusState private var focused: Bool

    /// - Parameters:
    ///   - initial: 처음 표시할 값.
    ///   - onCancel: ✕ 탭.
    ///   - onConfirm: 저장.
    init(initial: String, onCancel: @escaping () -> Void, onConfirm: @escaping (String) -> Void) {
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _value = State(initialValue: initial)
    }

    private var trimmed: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canConfirm: Bool { !trimmed.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetToolbar(
                title: "팀 캘린더 이름",
                confirmStyle: .checkmark,
                confirmEnabled: canConfirm,
                onCancel: onCancel,
                onConfirm: { onConfirm(trimmed) }
            )
            AppInputCard(label: "이름", text: $value, placeholder: "양현진")
                .submitLabel(.done)
                .onSubmit { if canConfirm { onConfirm(trimmed) } }
                .focused($focused)
            Text("TeamAIVN 캘린더의 \"재택(이름) 09:00-18:00\" 에서 괄호 안 이름과 똑같이 입력해 주세요.")
                .font(.linker(13))
                .foregroundStyle(LinkerColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
        }
        .padding(16)
        .onAppear { focused = true }
    }
}

#Preview("OutlookNameSheet") {
    @Previewable @State var shown = true
    Button("시트 열기") { shown = true }
        .outlookNameSheet(isPresented: $shown, initial: "") { _ in }
}

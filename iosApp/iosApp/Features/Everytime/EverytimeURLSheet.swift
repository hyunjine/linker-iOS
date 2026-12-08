import SwiftUI

/// 본인 에브리타임 공유 URL 입력 시트 내용 (#306). Kotlin `EverytimeUrlSheet` 이식.
///
/// - 유효한 URL / identifier: 저장 가능 ("확인됨: @abc" 파란 안내).
/// - 빈 문자열: 저장하면 identifier 를 NULL 로 되돌려 공유 취소.
/// - 형식 오류: 저장 비활성 + 빨간 안내.
///
/// 파싱 · 저장은 상위 (화면 모델) 몫 — `onConfirm` 은 trim 한 원문을 넘긴다.
struct EverytimeURLSheet: View {
    /// ✕ · 바깥 dismiss 시.
    let onCancel: () -> Void
    /// ✓ 버튼 · 키보드 return 시. trim 된 문자열.
    let onConfirm: (String) -> Void

    @State private var value: String
    @FocusState private var focused: Bool

    /// - Parameters:
    ///   - initial: 처음 채울 값 (편집이면 기존 공유 URL, 최초 등록이면 빈 문자열).
    ///   - onCancel: 닫기 콜백.
    ///   - onConfirm: 저장 콜백.
    init(initial: String, onCancel: @escaping () -> Void, onConfirm: @escaping (String) -> Void) {
        _value = State(initialValue: initial)
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    private var trimmed: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var parsed: String? { EverytimeURL.parseIdentifier(trimmed) }
    private var canConfirm: Bool { trimmed.isEmpty || parsed != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            SheetToolbar(
                title: "에브리타임 URL",
                confirmStyle: .checkmark,
                confirmEnabled: canConfirm,
                onCancel: onCancel,
                onConfirm: { onConfirm(trimmed) }
            )
            AppInputCard(label: "URL", text: $value, placeholder: "https://everytime.kr/@…")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .focused($focused)
                .onSubmit { if canConfirm { onConfirm(trimmed) } }
            Text(hint.text)
                .font(.linker(13))
                .foregroundStyle(hint.color)
                .padding(.horizontal, 4)
        }
        .padding(16)
        .onAppear { focused = true }
    }

    private var hint: (text: String, color: Color) {
        if trimmed.isEmpty { return ("URL 을 지우면 시간표 공유가 취소돼요.", LinkerColor.textSecondary) }
        if let parsed { return ("확인됨: @\(parsed)", LinkerColor.primaryBlue) }
        return ("올바른 에브리타임 URL 이 아니에요. 예: https://everytime.kr/@abc123", LinkerColor.destructiveRed)
    }
}

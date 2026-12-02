#if DEBUG
import SwiftUI

/// DEBUG 빌드 전용 email / password 테스트 로그인 시트. Kotlin `DebugLoginSheet.kt` 이식.
/// Release 빌드에는 컴파일되지 않는다.
///
/// Kotlin 은 제출 즉시 시트를 닫아 실패 사유가 다시 열어야 보였다. 여기서는 로그인 중에는 시트를 유지하고,
/// 성공하면 닫고 실패하면 사유를 바로 보여준다.
struct DebugLoginSheet: View {
    /// 로그인 상태 (게이트가 소유).
    let model: LoginModel
    /// 시트 닫기.
    let onDismiss: () -> Void

    // 매번 타이핑하지 않도록 Kotlin 과 같은 테스트 계정을 미리 채운다. Debug 빌드에서만 도달한다.
    @State private var email = "test1@linker.com"
    @State private var password = "1234"

    private var canSubmit: Bool {
        !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty && model.inFlight == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("[DEBUG] 테스트 로그인")
                .font(.pretendard(16, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.username)
                .textFieldStyle(.roundedBorder)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .textFieldStyle(.roundedBorder)
                .submitLabel(.go)
                .onSubmit(submit)
            if let error = model.debugError {
                Text(error)
                    .font(.pretendard(12))
                    .foregroundStyle(LinkerColor.destructiveRed)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("취소", action: onDismiss)
                Button(action: submit) {
                    if model.inFlight == .email { ProgressView() } else { Text("로그인") }
                }
                .disabled(!canSubmit)
            }
            .font(.pretendard(15, weight: .medium))
            .tint(LinkerColor.primaryBlue)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private func submit() {
        guard canSubmit else { return }
        Task {
            if await model.signInWithEmail(email, password: password) {
                onDismiss()
            }
        }
    }
}
#endif

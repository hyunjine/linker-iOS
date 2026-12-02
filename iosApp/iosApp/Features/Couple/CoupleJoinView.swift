import SwiftUI

/// 상대 초대코드 입력 · 커플 합류 화면. 내 커플은 만들지 않는다. Kotlin `CoupleJoinRoute` · `CoupleJoinScreen` 이식.
///
/// 합류에 성공하면 커플 연결 화면까지 걷어내고 메인으로 돌아가며, 메인이 파트너 · 일정을 다시 보도록 알린다.
struct CoupleJoinView: View {
    @Environment(AppRouter.self) private var router

    @State private var model = CoupleJoinModel()
    @State private var partnerCode = ""

    private var trimmedCode: String { partnerCode.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canLink: Bool { !model.linking && !trimmedCode.isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                CoupleDescriptionText("상대가 공유한 초대코드를 입력해\n두 계정을 연결합니다.")
                SectionLabel("상대방 초대코드", horizontalPadding: 20)
                    .padding(.top, 24)
                AppInputCard(label: "초대코드", text: $partnerCode, placeholder: "ABC123")
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .onSubmit(link)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
        }
        .scrollsToTopOnTitleTap()
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(model.linking ? "연결 중…" : "연결하기", action: link)
                .disabled(!canLink)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "코드로 연결")
    }

    private func link() {
        guard canLink else { return }
        let code = trimmedCode
        Task {
            guard await model.link(code: code) else { return }
            NotificationCenter.default.post(name: .linkerCoupleDidChange, object: nil)
            // 메인에서 진입한 흐름 (메인 → 커플 연결 → 코드 입력) — 스택을 비워 메인으로. 다른 단계면 홈으로.
            if router.phase == .main { router.popToRoot() } else { router.goHome() }
        }
    }
}

#Preview {
    NavigationStack { CoupleJoinView() }
        .environment(AppRouter())
}

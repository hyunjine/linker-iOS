import SwiftUI
import UIKit

/// 내 초대코드 발급 · 복사 · 공유 화면. 이미 파트너가 있으면 안내만 보여준다. Kotlin `CoupleInviteCodeRoute` · `CoupleInviteCodeScreen` 이식.
///
/// 이 화면에 들어오는 것만으로 `create_my_couple` 이 커플을 만들 수 있어, 나갈 때 메인이 커플 상태를 다시 보도록 알린다.
struct CoupleInviteCodeView: View {
    @State private var model: CoupleInviteCodeModel
    @State private var copyCount = 0

    /// - Parameter model: 화면 모델. 기본은 새 모델 (미리보기에서 상태를 지정한 모델을 넣는다).
    init(model: CoupleInviteCodeModel = CoupleInviteCodeModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            switch model.state {
            case .paired:
                pairedContent
            case .loading:
                codeContent(code: nil)
            case let .solo(code):
                codeContent(code: code)
            }
        }
        .scrollsToTopOnTitleTap()
        .scrollBounceBehavior(.basedOnSize)
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "내 초대코드")
        .task { await model.load() }
        .onDisappear {
            NotificationCenter.default.post(name: .linkerCoupleDidChange, object: nil)
        }
        .sensoryFeedback(.success, trigger: copyCount)
    }

    // MARK: - 코드

    /// - Parameter code: 초대코드. nil 이면 조회 중 ("…").
    private func codeContent(code: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            CoupleDescriptionText("아래 코드를 상대에게 공유하면\n상대가 입력해 연결할 수 있습니다.")
            SectionLabel("내 초대코드", horizontalPadding: 20)
                .padding(.top, 24)
            VStack(spacing: 0) {
                Button {
                    guard let code else { return }
                    UIPasteboard.general.string = code
                    copyCount += 1
                    print("[Couple] 클립보드 복사")
                } label: {
                    CodeCardRow(label: "내 초대코드", trailing: code ?? "…")
                }
                .buttonStyle(.plain)

                LinkerColor.separator
                    .frame(height: 0.5)
                    .padding(.leading, 16)

                if let code {
                    ShareLink(item: "링커 초대코드: \(code)") {
                        CodeCardRow(label: "공유하기", trailing: nil)
                    }
                    .buttonStyle(.plain)
                } else {
                    CodeCardRow(label: "공유하기", trailing: nil)
                }
            }
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
    }

    // MARK: - 이미 연결됨

    private var pairedContent: some View {
        VStack(spacing: 8) {
            Text("이미 파트너와 연결됨")
                .font(.linker(17, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            Text("새 초대코드는 파트너 연결이 해제된 후에만 발급받을 수 있습니다.")
                .linkerFont(.footnote)
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 16)
        .padding(.top, 24)
    }
}

/// 초대코드 카드 한 줄 (라벨 · 값 · `›`). 높이 52.
private struct CodeCardRow: View {
    let label: String
    /// 우측 값. nil 이면 값 · 셰브론 없음.
    let trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .foregroundStyle(LinkerColor.textPrimary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .foregroundStyle(LinkerColor.textSecondary)
                Text("›")
                    .font(.linker(22, weight: .medium))
                    .foregroundStyle(LinkerColor.chevron)
            }
        }
        .font(.linker(17))
        .padding(.horizontal, 16)
        .frame(height: 52)
        .contentShape(.rect)
    }
}

#if DEBUG
#Preview("Solo") {
    let model = CoupleInviteCodeModel()
    model.setPreviewState(.solo(code: "AB12CD"))
    return NavigationStack { CoupleInviteCodeView(model: model) }
}
#endif

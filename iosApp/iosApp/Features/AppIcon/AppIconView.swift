import PhotosUI
import SwiftUI

/// 앱 아이콘 변경 화면 (#588). 더보기 → 「앱 아이콘 변경」.
///
/// iOS 는 실행 중에 임의 이미지로 아이콘을 바꿀 수 없어, 올린 이미지로 저장소의 아이콘을 교체하는 PR 을
/// `release` 에 만들고 머지한다 (Edge Function `upload-app-icon`). 새 TestFlight 빌드를 설치하면 **모든 사용자**의
/// 아이콘이 바뀐다 — 화면 안내와 업로드 전 확인 알림으로 알린다.
///
/// - 현재 아이콘 (`AppLogo` — 빌드마다 AppIcon 에서 복사되는 사본) 미리보기
/// - PhotosPicker 로 사진 선택 → 가운데 정사각 크롭 · 1024 · 불투명 PNG 변환 → 아이콘 모양 마스크 미리보기
/// - 미리보기 카드 아래 「기본 아이콘으로 되돌리기」 링크 (#597) — 새 아이콘을 기본 아이콘 (`DefaultAppIcon`) 으로 고른다
/// - 권장 규격 안내 · 업로드 버튼 · 진행 / 성공 / 실패 (서버 메시지) 표시
struct AppIconView: View {
    @State private var model: AppIconModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var confirmUpload = false

    /// - Parameter model: 화면 모델. 기본은 실제 업로드 모델 (프리뷰 주입용).
    init(model: AppIconModel = AppIconModel()) {
        _model = State(initialValue: model)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 12) {
                    MoreSection("미리보기") {
                        MoreCard { previewCard }
                    }
                    restoreDefaultLink
                }
                MoreSection("권장 규격") {
                    MoreCard { guideline }
                }
                noticeText
                statusView
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
        }
        .scrollsToTopOnTitleTap()
        .background(LinkerColor.surfaceGray)
        .linkerNavigationBar(title: "앱 아이콘 변경")
        .safeAreaInset(edge: .bottom) { bottomBar }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                await model.select(data)
            }
        }
        .appAlert(
            "앱 아이콘을 바꿀까요?",
            isPresented: $confirmUpload,
            message: "모든 사용자의 앱 아이콘이 다음 빌드부터 바뀝니다.\n새 TestFlight 빌드를 설치하면 반영돼요.",
            actions: [
                AlertAction("취소", style: .cancel),
                AlertAction("업로드") { Task { await model.upload() } },
            ]
        )
    }

    // MARK: - 미리보기

    private var previewCard: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                iconColumn(title: "현재") {
                    AppIconShape(size: 96) { Image("AppLogo").resizable().scaledToFill() }
                }
                Image(systemName: "arrow.right")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(LinkerColor.chevron)
                    .frame(height: 96)
                iconColumn(title: "새 아이콘") {
                    if model.selection == .defaultIcon {
                        // 앱 번들의 v2.0.0 원본 사본. `AppLogo` 는 업로드로 바뀌어 기본 아이콘을 보여 주지 못한다.
                        AppIconShape(size: 96) { Image("DefaultAppIcon").resizable().scaledToFill() }
                            .accessibilityIdentifier("appIconDefaultPreview")
                    } else if let image = model.previewImage {
                        AppIconShape(size: 96) { Image(uiImage: image).resizable().scaledToFill() }
                            .accessibilityIdentifier("appIconNewPreview")
                    } else {
                        placeholderIcon
                    }
                }
            }
            .padding(.vertical, 20)
            .padding(.horizontal, 16)
            MoreCardDivider()
            pickerButton
        }
    }

    /// 사진 선택 버튼 — 고른 뒤엔 「다른 사진 선택」. 변환 · 업로드 중엔 막는다.
    private var pickerButton: some View {
        // PhotosPicker 라벨 클로저는 nonisolated 라 MainActor 모델 값을 밖에서 읽어 넘긴다.
        let preparing = model.phase == .preparing
        let hasPreview = model.previewImage != nil
        return PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
            HStack(spacing: 6) {
                if preparing {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "photo.on.rectangle")
                }
                Text(hasPreview ? "다른 사진 선택" : "사진 선택")
            }
            .font(.linker(16, weight: .medium))
            .foregroundStyle(LinkerColor.primaryBlue)
            .frame(maxWidth: .infinity)
            .padding(16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(model.phase == .uploading || model.phase == .preparing)
    }

    /// 「기본 아이콘으로 되돌리기」 텍스트 링크 (#597). 지금이 기본 아이콘이어도 항상 보인다 — 그때는 서버가 409
    /// `icon_unchanged` 로 알려 준다. 사진 변환 · 업로드 중엔 막는다.
    private var restoreDefaultLink: some View {
        Button {
            // 같은 사진을 다시 골라도 onChange 가 불리도록 선택을 비운다.
            pickerItem = nil
            model.selectDefault()
        } label: {
            Text("기본 아이콘으로 되돌리기")
                .font(.linker(13))
                .underline()
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .disabled(!model.canSelectDefault)
        .accessibilityIdentifier("appIconRestoreDefault")
    }

    /// 아이콘 한 칸 — 아이콘 + 아래 라벨.
    ///
    /// - Parameters:
    ///   - title: 아이콘 아래 라벨.
    ///   - icon: 아이콘 뷰.
    /// - Returns: 세로 묶음.
    private func iconColumn(title: String, @ViewBuilder icon: () -> some View) -> some View {
        VStack(spacing: 8) {
            icon()
            Text(title)
                .font(.linker(13, weight: .medium))
                .foregroundStyle(LinkerColor.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var placeholderIcon: some View {
        AppIconShape(size: 96) {
            ZStack {
                LinkerColor.avatarPlaceholderBg
                Image(systemName: "photo")
                    .font(.system(size: 28))
                    .foregroundStyle(LinkerColor.avatarPlaceholderFg)
            }
        }
    }

    // MARK: - 안내

    private var guideline: some View {
        VStack(alignment: .leading, spacing: 10) {
            guideRow("1024 × 1024 px 정사각형 PNG 가 가장 좋아요.")
            guideRow("정사각형이 아니면 가운데를 기준으로 잘라요.")
            guideRow("투명 배경은 쓸 수 없어요. 투명한 부분은 흰색으로 채워져요.")
            guideRow("모서리가 둥글게 잘리니 중요한 내용은 가운데에 두세요.")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 안내 한 줄 (점 + 문장).
    ///
    /// - Parameter text: 안내 문장.
    /// - Returns: 한 줄 뷰.
    private func guideRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(LinkerColor.textSecondary)
                .frame(width: 4, height: 4)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 4 }
            Text(text)
                .font(.linker(14))
                .foregroundStyle(LinkerColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var noticeText: some View {
        Text("업로드하면 새 TestFlight 빌드가 만들어지고, 그 빌드를 설치한 **모든 사용자**의 앱 아이콘이 바뀌어요. 빌드 처리까지 시간이 걸릴 수 있고, 아이콘은 30분에 한 번만 바꿀 수 있어요.")
            .font(.linker(12))
            .foregroundStyle(LinkerColor.textSecondary)
            .padding(.horizontal, 4)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 상태

    @ViewBuilder
    private var statusView: some View {
        if let message = model.errorMessage {
            Label(message, systemImage: "exclamationmark.circle.fill")
                .font(.linker(14, weight: .medium))
                .foregroundStyle(LinkerColor.destructiveRed)
                .padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("appIconError")
        } else if case let .uploaded(number) = model.phase {
            Label("업로드했어요 (PR #\(number)). 새 빌드가 TestFlight 에 올라오면 설치해 주세요.", systemImage: "checkmark.circle.fill")
                .font(.linker(14, weight: .medium))
                .foregroundStyle(LinkerColor.statusOkGreen)
                .padding(.horizontal, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var bottomBar: some View {
        PrimaryButton(model.phase == .uploading ? "업로드 중…" : "업로드") { confirmUpload = true }
            .disabled(!model.canUpload)
            .overlay(alignment: .leading) {
                if model.phase == .uploading {
                    ProgressView().tint(LinkerColor.onPrimary).padding(.leading, 20)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
    }
}

/// iOS 홈 화면 아이콘 모양 (연속 곡률 라운드 사각형, 반경 ≈ 변의 22.37%) 으로 자른 미리보기.
private struct AppIconShape<Content: View>: View {
    /// 한 변 pt.
    let size: CGFloat
    @ViewBuilder let content: () -> Content

    /// - Parameters:
    ///   - size: 한 변 pt.
    ///   - content: 안에 채울 이미지.
    init(size: CGFloat, @ViewBuilder content: @escaping () -> Content) {
        self.size = size
        self.content = content
    }

    var body: some View {
        content()
            .frame(width: size, height: size)
            .clipShape(.rect(cornerRadius: size * 0.2237, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.2237, style: .continuous)
                    .strokeBorder(LinkerColor.cardDivider, lineWidth: 0.5)
            }
    }
}

#if DEBUG
#Preview("선택 전") {
    NavigationStack { AppIconView(model: .preview(phase: .empty)) }
}

#Preview("기본 아이콘 선택") {
    NavigationStack { AppIconView(model: .preview(phase: .ready, selection: .defaultIcon)) }
}

#Preview("실패") {
    NavigationStack {
        AppIconView(model: .preview(
            phase: .ready,
            image: UIImage(systemName: "star.fill"),
            errorMessage: "서버에 GitHub 토큰 (GITHUB_ICON_TOKEN) 이 아직 설정되지 않았어요. 관리자에게 알려 주세요."
        ))
    }
}
#endif

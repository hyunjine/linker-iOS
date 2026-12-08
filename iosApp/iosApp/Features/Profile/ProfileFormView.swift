import PhotosUI
import SwiftUI

/// 프로필 폼 제출 값.
struct ProfileFormValues {
    /// 닉네임 (앞뒤 공백 제거).
    let nickname: String
    /// 생년월일.
    let birthDate: Date
    /// 캘린더 색 id (프리셋 id 또는 `#RRGGBB`).
    let colorID: String
    /// 사용자가 새로 고른 사진. nil 이면 사진 변경 없음 (기본 아바타 · 기존 사진 유지).
    let pickedImage: UIImage?
}

/// 프로필 설정 · 편집 공용 폼 (Kotlin `ProfileSetupScreen`). 사진 · 닉네임 · 생년월일 · 캘린더 색을 고르고 하단 CTA 로 제출한다.
///
/// 편집 상태는 이 화면이 소유한다 (Compose 의 uncontrolled 패턴과 같음) — 상위는 [onSubmit] 으로 최종 값만 받는다.
/// 상위가 초기값을 바꾸려면 `.id(_:)` 로 화면을 새로 만든다.
///
/// 닉네임은 시트 없이 행에서 바로 편집한다 (#549). 키보드 완료 · 바깥 탭 · 스크롤 · CTA 탭으로 편집이 끝나면
/// `NicknameInput.commit` 규칙대로 확정하고, 서버 저장은 지금처럼 하단 CTA 가 한다.
struct ProfileFormView: View {
    /// 하단 CTA 라벨 (온보딩 "다음" · 편집 "저장").
    let submitText: String
    /// 저장 진행 중이면 CTA 라벨이 "저장 중…" 으로 바뀌고 탭을 무시한다.
    let saving: Bool
    /// 외부에서 넘어온 기본 아바타 (provider `avatar_url` · 기존 `profile_image_url`). 사용자가 고른 사진이 우선.
    let defaultAvatarURL: URL?
    /// CTA 탭.
    let onSubmit: (ProfileFormValues) -> Void

    @State private var nickname: String
    @State private var birthDate: Date
    @State private var colorID: String
    @State private var pickedImage: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var photoPickerShown = false
    @State private var nicknameBeforeEdit = ""
    @State private var nicknameRevertHintShown = false
    @FocusState private var nicknameFocused: Bool
    @State private var viewportHeight: CGFloat = 0
    @State private var customColorSheetShown = false

    /// - Parameters:
    ///   - nickname: 닉네임 초기값.
    ///   - birthDate: 생년월일 초기값.
    ///   - colorID: 캘린더 색 초기값.
    ///   - defaultAvatarURL: 기본 아바타 URL.
    ///   - submitText: CTA 라벨.
    ///   - saving: 저장 진행 중 여부.
    ///   - onSubmit: CTA 탭 콜백.
    init(
        nickname: String,
        birthDate: Date,
        colorID: String,
        defaultAvatarURL: URL?,
        submitText: String,
        saving: Bool,
        onSubmit: @escaping (ProfileFormValues) -> Void
    ) {
        _nickname = State(initialValue: nickname)
        _birthDate = State(initialValue: birthDate)
        _colorID = State(initialValue: colorID)
        self.defaultAvatarURL = defaultAvatarURL
        self.submitText = submitText
        self.saving = saving
        self.onSubmit = onSubmit
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                photoSection
                infoCard
                    .padding(.horizontal, 16)
                SectionLabel("내 캘린더 색상")
                    .padding(.top, 20)
                CalendarColorPaletteCard(selectedID: colorID) { colorID = $0 } onCustom: {
                    customColorSheetShown = true
                }
                .simultaneousGesture(TapGesture().onEnded { nicknameFocused = false })
                .padding(.horizontal, 16)
                .padding(.top, 11)
            }
            // 콘텐츠 아래 빈 화면까지 탭 영역이 되도록 최소 높이를 화면 높이로 (#549).
            .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: .top)
            // 카드 바깥 여백 탭이 닉네임 행으로 넘어가지 않게 (#486). 여백 탭은 닉네임 편집을 끝낸다 (#549).
            .absorbsStrayTaps { nicknameFocused = false }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
        .scrollsToTopOnTitleTap()
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(saving ? "저장 중…" : submitText) {
                guard !saving else { return }
                // 편집 중에 누르면 포커스 해제를 기다리지 않고 입력값을 먼저 확정한다.
                if nicknameFocused {
                    commitNickname()
                    nicknameFocused = false
                }
                onSubmit(ProfileFormValues(
                    nickname: nickname.trimmingCharacters(in: .whitespacesAndNewlines),
                    birthDate: birthDate,
                    colorID: colorID,
                    pickedImage: pickedImage
                ))
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(LinkerColor.surfaceGray)
        .photosPicker(isPresented: $photoPickerShown, selection: $pickerItem, matching: .images)
        .task(id: pickerItem) { await loadPickedImage() }
        .onChange(of: nicknameFocused) { _, focused in
            if focused {
                nicknameBeforeEdit = nickname
                nicknameRevertHintShown = false
            } else {
                commitNickname()
            }
        }
        .onChange(of: nickname) { _, value in
            let limited = NicknameInput.limited(value)
            if limited != value { nickname = limited }
        }
        .task(id: nicknameRevertHintShown) {
            guard nicknameRevertHintShown else { return }
            try? await Task.sleep(for: .seconds(3))
            nicknameRevertHintShown = false
        }
        .customColorSheet(
            isPresented: $customColorSheetShown,
            initialHex: LinkerColor.calendarColor(for: colorID).rgbHexString()
        ) { colorID = $0 }
    }

    // MARK: - 사진

    private var photoSection: some View {
        VStack(spacing: 12) {
            Button {
                photoPickerShown = true
            } label: {
                avatar
                    .frame(width: 100, height: 100)
                    .background(LinkerColor.avatarPlaceholderBg)
                    .clipShape(.circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("프로필 사진")

            Button("사진 변경") { photoPickerShown = true }
                .font(.linker(15))
                .foregroundStyle(LinkerColor.primaryBlue)
                .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .simultaneousGesture(TapGesture().onEnded { nicknameFocused = false })
    }

    /// 표시 우선순위: 방금 고른 사진 > 기본 아바타 URL > 👤 자리표시.
    @ViewBuilder
    private var avatar: some View {
        if let pickedImage {
            Image(uiImage: pickedImage)
                .resizable()
                .scaledToFill()
        } else if let defaultAvatarURL {
            AsyncImage(url: defaultAvatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Color.clear
            }
        } else {
            Text("👤")
                .font(.linker(56))
                .foregroundStyle(LinkerColor.avatarPlaceholderFg)
        }
    }

    /// 사진첩에서 고른 항목을 이미지로 읽는다. 실패하면 이전 사진을 유지한다.
    private func loadPickedImage() async {
        guard let pickerItem else { return }
        do {
            if let data = try await pickerItem.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                pickedImage = image
            }
        } catch {
            print("[Profile] 사진 읽기 실패: \(error)")
        }
    }

    // MARK: - 닉네임 · 생년월일

    private var infoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            infoRows
            if nicknameRevertHintShown {
                Text("닉네임은 비워 둘 수 없어 이전 닉네임으로 되돌렸어요")
                    .linkerFont(.caption)
                    .foregroundStyle(LinkerColor.destructiveRed)
                    .padding(.horizontal, 16)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: nicknameRevertHintShown)
    }

    private var infoRows: some View {
        VStack(spacing: 0) {
            NicknameRow(text: $nickname, focused: $nicknameFocused)
            LinkerColor.separator
                .frame(height: 0.5)
                .padding(.leading, 16)
            // iOS 기본 compact 피커 (#472) — 탭하면 시스템 달력 팝업. 미래 날짜는 고를 수 없다.
            HStack(spacing: 6) {
                Text("생년월일")
                    .font(.linker(17))
                    .foregroundStyle(LinkerColor.textPrimary)
                Spacer(minLength: 12)
                AppDatePicker("생년월일", selection: $birthDate, in: ProfileFormatting.minBirthDate...Date.now)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .simultaneousGesture(TapGesture().onEnded { nicknameFocused = false })
        }
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
    }

    /// 편집이 끝난 닉네임을 확정한다. 비었으면 이전 값으로 되돌리고 안내 문구를 잠깐 보여 준다.
    private func commitNickname() {
        switch NicknameInput.commit(draft: nickname, previous: nicknameBeforeEdit) {
        case let .accepted(value):
            nickname = value
        case let .revertedEmpty(previous):
            nickname = previous
            nicknameRevertHintShown = true
            AccessibilityNotification.Announcement("닉네임은 비워 둘 수 없어 이전 닉네임으로 되돌렸어요").post()
        }
    }
}

/// 닉네임 행 (#549). 높이 52, 라벨 · 오른쪽 정렬 값.
///
/// - 평소: 회색 값 + `›`. 행 어디를 눌러도 편집을 시작한다.
/// - 편집 중: `›` 대신 지우기 (ⓧ) 버튼, 값은 진한 글자 + 파랑 커서. 비었으면 "닉네임 입력" placeholder.
/// - 값을 확정하는 건 상위 (`ProfileFormView.commitNickname`) 몫 — 이 행은 입력과 포커스만 다룬다.
private struct NicknameRow: View {
    /// 닉네임 입력 바인딩.
    @Binding var text: String
    /// 편집 중 여부 (포커스).
    var focused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 6) {
            Text("닉네임")
                .foregroundStyle(LinkerColor.textPrimary)
                .accessibilityHidden(true)
            Spacer(minLength: 12)
            TextField(
                "닉네임",
                text: $text,
                prompt: Text("닉네임 입력").foregroundStyle(LinkerColor.placeholderText)
            )
            .multilineTextAlignment(.trailing)
            .foregroundStyle(focused.wrappedValue ? LinkerColor.textPrimary : LinkerColor.textSecondary)
            .tint(LinkerColor.primaryBlue)
            .lineLimit(1)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused(focused)
            .onSubmit { focused.wrappedValue = false }
            .accessibilityLabel("닉네임")
            .accessibilityHint("최대 \(NicknameInput.maxLength)자")
            trailing
        }
        .font(.linker(17))
        .padding(.horizontal, 16)
        .frame(height: 52)
        .contentShape(.rect)
        .onTapGesture { focused.wrappedValue = true }
    }

    /// 편집 중이면 지우기 버튼 (값이 있을 때만), 아니면 `›`.
    @ViewBuilder
    private var trailing: some View {
        if focused.wrappedValue {
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(LinkerColor.textFieldClear)
                        .frame(width: 28, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("닉네임 지우기")
            }
        } else {
            Text("›")
                .font(.linker(22))
                .foregroundStyle(LinkerColor.chevron)
                .accessibilityHidden(true)
        }
    }
}

#Preview {
    NavigationStack {
        ProfileFormView(
            nickname: "현진",
            birthDate: ProfileFormatting.defaultBirthDate,
            colorID: "blue",
            defaultAvatarURL: nil,
            submitText: "다음",
            saving: false
        ) { _ in }
        .linkerNavigationBar(title: "프로필 편집")
    }
}

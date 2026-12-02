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
    @State private var nicknameSheetShown = false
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
                .padding(.horizontal, 16)
                .padding(.top, 11)
            }
            // 카드 바깥 여백 탭이 닉네임 행으로 넘어가지 않게 (#486).
            .absorbsStrayTaps()
        }
        .scrollsToTopOnTitleTap()
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(saving ? "저장 중…" : submitText) {
                guard !saving else { return }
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
        .appBottomSheet(isPresented: $nicknameSheetShown, background: LinkerColor.surfaceGray, showsDragIndicator: false) {
            NicknameEditSheet(initial: nickname) {
                nicknameSheetShown = false
            } onConfirm: { newValue in
                nickname = newValue
                nicknameSheetShown = false
            }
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
                .font(.pretendard(15))
                .foregroundStyle(LinkerColor.primaryBlue)
                .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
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
                .font(.pretendard(56))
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
        VStack(spacing: 0) {
            InfoRow(label: "닉네임", value: nickname) { nicknameSheetShown = true }
            LinkerColor.separator
                .frame(height: 0.5)
                .padding(.leading, 16)
            // iOS 기본 compact 피커 (#472) — 탭하면 시스템 달력 팝업. 미래 날짜는 고를 수 없다.
            HStack(spacing: 6) {
                Text("생년월일")
                    .font(.pretendard(17))
                    .foregroundStyle(LinkerColor.textPrimary)
                Spacer(minLength: 12)
                AppDatePicker("생년월일", selection: $birthDate, in: ProfileFormatting.minBirthDate...Date.now)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
        }
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
    }
}

/// 정보 카드 한 줄 (라벨 · 값 · `›`). 높이 52.
private struct InfoRow: View {
    let label: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label)
                    .foregroundStyle(LinkerColor.textPrimary)
                Spacer(minLength: 12)
                Text(value)
                    .foregroundStyle(LinkerColor.textSecondary)
                    .lineLimit(1)
                Text("›")
                    .font(.pretendard(22))
                    .foregroundStyle(LinkerColor.chevron)
            }
            .font(.pretendard(17))
            .padding(.horizontal, 16)
            .frame(height: 52)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// 닉네임 편집 시트 본문 (Kotlin `NicknameEditSheet`). ✕ / 타이틀 / 저장 툴바 + 입력 카드, 열리면 바로 키보드.
private struct NicknameEditSheet: View {
    let initial: String
    let onCancel: () -> Void
    let onConfirm: (String) -> Void

    @State private var value = ""
    @FocusState private var focused: Bool

    private var trimmed: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 24) {
            SheetToolbar(title: "닉네임", confirmEnabled: !trimmed.isEmpty, onCancel: onCancel) {
                if !trimmed.isEmpty { onConfirm(trimmed) }
            }
            AppInputCard(label: "닉네임", text: $value)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit { if !trimmed.isEmpty { onConfirm(trimmed) } }
        }
        .padding(16)
        .onAppear {
            value = initial
            focused = true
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

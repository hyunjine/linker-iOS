import SwiftUI
import UIKit

/// 라벨 + 텍스트필드 카드 (Compose `AppInputCard`). 흰 카드 위 좌측 고정 폭 라벨 + 우측 입력, 17pt · 파랑 커서.
///
/// 키보드 옵션은 네이티브 modifier 를 바깥에서 붙인다 (환경으로 안쪽 `TextField` 에 전달됨):
/// ```swift
/// AppInputCard(label: "초대코드", text: $code)
///     .textInputAutocapitalization(.characters)   // capitalization
///     .keyboardType(.asciiCapable)                  // keyboardType
///     .submitLabel(.done)                           // imeAction
///     .onSubmit { submit() }                        // onImeAction
///     .focused($focus, equals: .code)               // focusRequester
/// ```
/// 편집 시 커서는 iOS 기본대로 텍스트 끝에 놓인다 (Compose `initialCursorAtEnd = true` 와 같음).
struct AppInputCard: View {
    /// 좌측 라벨 (예: "닉네임").
    let label: String
    /// 입력 값 바인딩.
    @Binding var text: String
    /// 값이 비었을 때 회색 힌트.
    var placeholder: String?
    /// 라벨 고정 폭 (기본 100pt).
    var labelWidth: CGFloat = 100

    var body: some View {
        HStack(spacing: 0) {
            Text(label)
                .font(.linker(17))
                .foregroundStyle(LinkerColor.textPrimary)
                .frame(width: labelWidth, alignment: .leading)
            TextField(
                "",
                text: $text,
                prompt: placeholder.map { Text($0).foregroundStyle(LinkerColor.textSecondary) }
            )
            .font(.linker(17))
            .foregroundStyle(LinkerColor.textPrimary)
            .tint(LinkerColor.primaryBlue)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 17)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
    }
}

/// 앱 공통 스위치 (Compose `AppSwitch`). 네이티브 `Toggle` 에 앱 파랑 틴트 + selection 햅틱.
///
/// Compose 쪽은 Material 스위치의 thumb 확대 애니메이션을 피하려 UISwitch 를 직접 그렸지만,
/// iOS 에서는 네이티브 스위치 (iOS 26 글래스 thumb) 를 그대로 쓴다.
struct AppSwitch: View {
    /// on/off 바인딩.
    @Binding var isOn: Bool
    /// VoiceOver 라벨 (화면에는 안 보임).
    var accessibilityLabel: String = ""

    var body: some View {
        Toggle(accessibilityLabel, isOn: $isOn)
            .labelsHidden()
            .tint(LinkerColor.primaryBlue)
            .sensoryFeedback(.selection, trigger: isOn)
    }
}

/// iOS 스타일 세그먼트 컨트롤 (Compose `SegmentedControl`). 네이티브 `Picker(.segmented)` 래퍼.
///
/// iOS 26 네이티브 세그먼트가 Compose 쪽이 그리던 "capsule 트랙 + 흰 pill 슬라이드" 그대로다.
struct AppSegmentedControl<Option: Hashable>: View {
    /// 항목 (좌 → 우, 균등 폭).
    let options: [Option]
    /// 선택 바인딩.
    @Binding var selection: Option
    /// 항목 → 표시 문자열.
    let label: (Option) -> String

    /// - Parameters:
    ///   - options: 항목 (좌 → 우).
    ///   - selection: 선택 바인딩.
    ///   - label: 항목 → 표시 문자열.
    init(_ options: [Option], selection: Binding<Option>, label: @escaping (Option) -> String) {
        self.options = options
        self._selection = selection
        self.label = label
    }

    var body: some View {
        Picker("", selection: $selection) {
            ForEach(options, id: \.self) { option in
                Text(label(option)).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

/// 카드 위 섹션 라벨 (Compose `SectionLabel`). 13pt 회색.
struct SectionLabel: View {
    /// 라벨 문자열.
    let text: String
    /// 좌우 인셋 (기본 32pt — 카드 16pt 인셋 + 카드 내부 16pt 정렬).
    var horizontalPadding: CGFloat = 32

    /// - Parameters:
    ///   - text: 라벨 문자열.
    ///   - horizontalPadding: 좌우 인셋.
    init(_ text: String, horizontalPadding: CGFloat = 32) {
        self.text = text
        self.horizontalPadding = horizontalPadding
    }

    var body: some View {
        Text(text)
            .linkerFont(.caption)
            .foregroundStyle(LinkerColor.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, horizontalPadding)
    }
}

#Preview("Form controls") {
    @Previewable @State var nickname = "현진"
    @Previewable @State var code = ""
    @Previewable @State var on = true
    @Previewable @State var tab = "월"
    VStack(spacing: 12) {
        SectionLabel("프로필")
        AppInputCard(label: "닉네임", text: $nickname, placeholder: "닉네임")
        AppInputCard(label: "초대코드", text: $code, placeholder: "ABC123")
        AppSwitch(isOn: $on)
        AppSegmentedControl(["월", "주", "일"], selection: $tab) { $0 }
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(LinkerColor.surfaceGray)
}

extension View {
    /// 폼 컨테이너의 빈 영역 (카드 사이 여백 · 섹션 라벨 줄) 이 탭을 직접 받게 한다.
    ///
    /// SwiftUI 는 손가락 접촉 반경으로 히트 테스트해서, 터치 지점에 탭을 받을 뷰가 없으면 반경 안의 가장 가까운
    /// `Button` 으로 탭을 넘긴다. 그래서 카드 위 · 아래 여백을 눌러도 근처 행 버튼이 눌린다 (#486).
    /// 컨테이너 뒤에 빈 탭 영역을 깔면 여백 터치는 여기서 끝나고, 행 버튼은 보이는 카드 안에서만 반응한다.
    ///
    /// - Parameter onTap: 빈 영역을 탭했을 때 할 일 (예: 키보드 내리기). 기본은 아무것도 안 함.
    func absorbsStrayTaps(onTap: @escaping () -> Void = {}) -> some View {
        background {
            Color.clear
                .contentShape(.rect)
                .onTapGesture(perform: onTap)
                .accessibilityHidden(true)
        }
    }

    /// 이 뷰 안을 탭하면 키보드를 내린다. 안쪽 버튼 · 토글 · 피커 · 세그먼트의 탭은 그대로 동작한다 (동시 인식).
    ///
    /// 카드 안 라벨 · 여백처럼 탭을 받을 뷰가 없는 곳을 눌러도 키보드가 내려가게 할 때 쓴다.
    /// 카드 사이 여백 · 배경은 ``absorbsStrayTaps(onTap:)`` 에 ``Keyboard/dismiss()`` 를 넘겨 처리한다.
    /// 텍스트필드를 품은 컨테이너에는 붙이지 않는다 — 필드를 탭해도 곧바로 포커스가 풀린다.
    ///
    /// - Returns: 탭 시 키보드를 내리는 뷰.
    func dismissesKeyboardOnTap() -> some View {
        simultaneousGesture(TapGesture().onEnded { Keyboard.dismiss() })
    }
}

/// 소프트웨어 키보드 제어.
@MainActor
enum Keyboard {
    /// 지금 포커스된 텍스트 입력의 first responder 를 해제해 키보드를 내린다. `@FocusState` 도 함께 풀린다.
    static func dismiss() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

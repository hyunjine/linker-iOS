import SwiftUI

// Compose 의 `Modifier.liquidGlass` (반투명 흰 그라디언트 + 사선 rim 으로 유리를 흉내낸 hack) 는
// iOS 26 네이티브 Liquid Glass (`.buttonStyle(.glass)` · `.glassEffect`) 로 대체한다.

/// 화면 하단 CTA 로 쓰는 주 액션 버튼 (Compose `PrimaryButton`).
///
/// Figma 네이티브 키트 `Button - Liquid Glass - Text` (Size=Large · Style=Glass Prominent) 대응 (#498).
/// iOS 26 `.glassProminent` + `.controlSize(.large)` + 캡슐 모양 네이티브 버튼을 앱 파랑 (``LinkerColor/primaryBlue``)
/// 으로 틴트하고, 폭은 가득 채운다. 비활성은 호출부의 `.disabled(_:)` 로 시스템 비활성 (회색 글래스) 이 된다.
struct PrimaryButton: View {
    /// 버튼 라벨.
    let title: String
    /// 탭 콜백.
    let action: () -> Void

    /// - Parameters:
    ///   - title: 버튼 라벨.
    ///   - action: 탭 콜백.
    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.linker(17, weight: .medium))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(LinkerColor.primaryBlue)
    }
}

/// 파괴적 액션 (삭제 등) 용 전체 폭 글래스 버튼.
///
/// Figma 네이티브 키트 `Button - Liquid Glass - Text` (Size=Large · Style=Glass · 빨간 라벨) 대응 (#498).
/// `Button(role: .destructive)` + `.glass` + `.controlSize(.large)` + 캡슐. `.glass` 스타일은 role 만으로 라벨을
/// 빨갛게 칠하지 않아 ``LinkerColor/destructiveRed`` 를 직접 입히고, 비활성일 때는 회색 (``LinkerColor/textSecondary``) 으로 둔다.
/// 로딩 중에는 라벨 자리를 유지한 채 인디케이터를 겹쳐 그려 높이가 튀지 않는다.
struct DestructiveButton: View {
    /// 버튼 라벨.
    let title: String
    /// `true` 면 라벨 대신 인디케이터를 표시한다. 탭 차단은 호출부의 `.disabled(_:)` 로 한다.
    var loading: Bool = false
    /// 탭 콜백.
    let action: () -> Void

    /// 상위 `.disabled(_:)` 반영. 비활성이면 라벨을 회색으로.
    @Environment(\.isEnabled) private var isEnabled

    /// - Parameters:
    ///   - title: 버튼 라벨.
    ///   - loading: `true` 면 라벨 대신 인디케이터.
    ///   - action: 탭 콜백.
    init(_ title: String, loading: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.loading = loading
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            Text(title)
                .font(.linker(17, weight: .medium))
                .foregroundStyle(isEnabled ? LinkerColor.destructiveRed : LinkerColor.textSecondary)
                .opacity(loading ? 0 : 1)
                .overlay {
                    if loading { ProgressView().tint(LinkerColor.destructiveRed).controlSize(.small) }
                }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}

/// 리퀴드 글래스 원형 아이콘 버튼. ``BackCircleButton`` · ``CircleCloseButton`` 의 공통 기반.
///
/// iOS 26 `.buttonStyle(.glass)` + `.buttonBorderShape(.circle)` 네이티브 구현.
struct GlassCircleButton: View {
    /// SF Symbol 이름.
    let systemImage: String
    /// VoiceOver 라벨.
    let accessibilityLabel: String
    /// 원 지름.
    var diameter: CGFloat = 44
    /// 글리프 색. 어두운 배경 (전체화면 사진 등) 위에서는 밝은 색을 넘긴다.
    var glyphColor: Color = LinkerColor.textPrimary
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: diameter * 0.4, weight: .semibold))
                .foregroundStyle(glyphColor)
                // .glass 버튼 기본 패딩을 빼고 지름을 정확히 맞춘다.
                .frame(width: diameter - 14, height: diameter - 14)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// iOS 26 리퀴드 글래스 원형 뒤로가기 버튼 (Compose `BackCircleButton`).
///
/// `NavigationStack` 안의 화면이면 시스템 back 버튼이 같은 모양으로 자동 표시되므로 이 버튼은 필요 없다.
/// 내비게이션 스택 밖 (풀스크린 커버 · 커스텀 상단 바) 에서만 쓴다.
struct BackCircleButton: View {
    /// 원 지름 (기본 44pt).
    var diameter: CGFloat = 44
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        GlassCircleButton(systemImage: "chevron.left", accessibilityLabel: "뒤로가기", diameter: diameter, action: action)
    }
}

/// ✕ 원형 dismiss 버튼 (Compose `CircleCloseButton`). 편집 시트 좌측 · 모달 닫기.
struct CircleCloseButton: View {
    /// 원 지름 (기본 44pt).
    var diameter: CGFloat = 44
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        GlassCircleButton(systemImage: "xmark", accessibilityLabel: "닫기", diameter: diameter, action: action)
    }
}

/// ✓ 원형 확정 버튼. 편집 시트 우측 — 좌측 ``CircleCloseButton`` 과 짝을 이룬다 (#550).
///
/// Figma iOS 키트 `_Buttons - Top - Sheets` (State=Preferred, 􀆅 checkmark) 대응.
/// 활성일 때는 iOS 26 `.glassProminent` 파란 (``LinkerColor/primaryBlue``) 원 + 흰 체크,
/// 비활성일 때는 ``NavigationBarTrailing`` 의 Disabled 와 같이 일반 글래스 + 시스템 회색 글리프로 둔다.
/// 저장 중에는 파랑을 유지한 채 체크 자리에 인디케이터를 겹쳐 그리고 탭을 무시한다.
struct ConfirmCircleButton: View {
    /// VoiceOver 라벨 (기본 "저장").
    var accessibilityLabel: String = "저장"
    /// 활성 여부. `false` 면 일반 글래스 + 회색 체크, 탭 무시.
    var enabled: Bool = true
    /// `true` 면 체크 대신 인디케이터를 표시하고 탭을 무시한다.
    var loading: Bool = false
    /// 원 지름 (기본 44pt).
    var diameter: CGFloat = 44
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        if enabled {
            // `.disabled` 는 파랑을 회색으로 바꿔서, 저장 중에는 히트 테스트로만 막는다.
            button
                .buttonStyle(.glassProminent)
                .tint(LinkerColor.primaryBlue)
                .allowsHitTesting(!loading)
        } else {
            button
                .buttonStyle(.glass)
                .disabled(true)
        }
    }

    /// 버튼 본체. 스타일은 ``body`` 에서 상태별로 입힌다.
    private var button: some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(.system(size: diameter * 0.4, weight: .semibold))
                .opacity(loading ? 0 : 1)
                .overlay {
                    if loading { ProgressView().controlSize(.small).tint(LinkerColor.onPrimary) }
                }
                // 글래스 버튼 기본 패딩을 빼고 지름을 ``GlassCircleButton`` 과 똑같이 맞춘다.
                .frame(width: diameter - 14, height: diameter - 14)
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// 파란 캡슐 primary pill (Compose `SaveActionPill`). 시트 · 편집 화면 우상단 "저장".
///
/// 로딩 중에는 라벨 자리를 유지한 채 인디케이터를 겹쳐 그려 폭이 튀지 않는다 (#269).
struct SaveActionPill: View {
    /// 버튼 라벨 ("저장" · "완료" 등).
    let label: String
    /// 활성 여부. `false` 면 반투명 + 탭 무시.
    var enabled: Bool = true
    /// `true` 면 라벨 대신 인디케이터를 표시하고 탭을 무시한다.
    var loading: Bool = false
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.linker(15, weight: .semibold))
                .foregroundStyle(LinkerColor.onPrimary)
                .opacity(loading ? 0 : 1)
                .overlay {
                    if loading {
                        ProgressView().tint(LinkerColor.onPrimary).controlSize(.small)
                    }
                }
                .frame(minHeight: 22)
        }
        // 내비게이션 바 `ToolbarItem` 안에서는 iOS 26 이 `.glassProminent` 등 시스템 버튼 스타일을
        // 툴바 스타일로 덮어써 파란 배경이 사라진다 (#485). 커스텀 스타일로 캡슐을 직접 그린다.
        .buttonStyle(SaveActionPillStyle())
        // `.disabled` 는 틴트를 회색으로 바꾼다. Compose 처럼 파랑 50% 톤을 유지하려고
        // 투명도 + 히트 테스트로 비활성을 표현한다.
        .opacity(enabled ? 1 : 0.5)
        .allowsHitTesting(enabled && !loading)
    }
}

/// ``SaveActionPill`` 전용 버튼 스타일. 파랑 (``LinkerColor/primaryBlue``) 캡슐 위에 라벨을 얹고,
/// 누르는 동안 살짝 줄어들며 어두워진다. 툴바 안팎 어디서나 같은 모양으로 그려진다.
private struct SaveActionPillStyle: ButtonStyle {
    /// - Parameter configuration: 라벨 · 눌림 상태.
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(LinkerColor.primaryBlue, in: .capsule)
            .contentShape(.capsule)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

#Preview("Buttons") {
    VStack(spacing: 24) {
        HStack(spacing: 16) {
            BackCircleButton {}
            CircleCloseButton {}
            ConfirmCircleButton {}
            ConfirmCircleButton(enabled: false) {}
        }
        HStack(spacing: 16) {
            SaveActionPill(label: "저장") {}
            SaveActionPill(label: "저장", enabled: false) {}
            SaveActionPill(label: "저장", loading: true) {}
        }
        PrimaryButton("완료") {}
        PrimaryButton("완료") {}.disabled(true)
        DestructiveButton("일정 삭제") {}
        DestructiveButton("일정 삭제", loading: true) {}
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(LinkerColor.previewGlassBackground)
}

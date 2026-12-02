import SwiftUI

// Compose 의 `Modifier.liquidGlass` (반투명 흰 그라디언트 + 사선 rim 으로 유리를 흉내낸 hack) 는
// iOS 26 네이티브 Liquid Glass (`.buttonStyle(.glass)` · `.glassEffect`) 로 대체한다.

/// 화면 하단 CTA 로 쓰는 주 액션 버튼 (Compose `PrimaryButton`).
///
/// iOS 26 `.glassProminent` 버튼 스타일을 앱 파랑 (``LinkerColor/primaryBlue``) 으로 틴트하고, 폭은 가득 채운다.
/// 높이 52pt · 모서리 16pt 로 기존 앱의 시각 규격을 유지한다.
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
                .font(.pretendard(17, weight: .semibold))
                .foregroundStyle(LinkerColor.onPrimary)
                .frame(maxWidth: .infinity, minHeight: 24)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.roundedRectangle(radius: 16))
        .controlSize(.large)
        .tint(LinkerColor.primaryBlue)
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
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: diameter * 0.4, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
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

/// 리퀴드 글래스 primary pill (Compose `SaveActionPill`). 시트 · 편집 화면 우상단 "저장".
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
                .font(.pretendard(15, weight: .semibold))
                .foregroundStyle(LinkerColor.onPrimary)
                .opacity(loading ? 0 : 1)
                .overlay {
                    if loading {
                        ProgressView().tint(LinkerColor.onPrimary).controlSize(.small)
                    }
                }
                .frame(minHeight: 22)
        }
        .buttonStyle(.glassProminent)
        .buttonBorderShape(.capsule)
        .tint(LinkerColor.primaryBlue)
        // `.disabled` 는 glassProminent 틴트를 회색으로 바꾼다. Compose 처럼 파랑 50% 톤을 유지하려고
        // 투명도 + 히트 테스트로 비활성을 표현한다.
        .opacity(enabled ? 1 : 0.5)
        .allowsHitTesting(enabled && !loading)
    }
}

#Preview("Buttons") {
    VStack(spacing: 24) {
        HStack(spacing: 16) {
            BackCircleButton {}
            CircleCloseButton {}
            SaveActionPill(label: "저장") {}
            SaveActionPill(label: "저장", enabled: false) {}
            SaveActionPill(label: "저장", loading: true) {}
        }
        PrimaryButton("완료") {}
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(LinkerColor.previewGlassBackground)
}

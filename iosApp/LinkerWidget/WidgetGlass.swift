import WidgetKit
import SwiftUI

// MARK: - 글래스 배경 (#529)

/// 홈 화면 위젯 기본(Full color) 모드용 「틴트 글래스」 흉내 배경.
///
/// WidgetKit 은 배경화면을 블러할 수 없어 진짜 Liquid Glass 를 그릴 수 없다. 대신
/// - 좌상단 → 우하단 푸른 그라디언트 (살짝 투명해 배경화면이 은은히 비침)
/// - 위에서 아래로 사라지는 흰 sheen
/// - 위젯 모서리를 따라가는 1pt 안쪽 테두리 하이라이트
/// 를 겹쳐 Figma Widget Concepts 「Final — 틴트 글래스 위젯」 의 Tinted 프레임 톤을 근사한다.
///
/// `containerBackground(for: .widget)` 안에서만 쓴다. Tinted(accented) · Clear 렌더링 모드에서는
/// 시스템이 이 배경을 통째로 제거하고 실제 글래스를 입힌다 (`containerBackgroundRemovable` 기본값 유지).
/// 라이트 · 다크 외관에 따라 그라디언트 밝기만 바뀐다.
struct WidgetGlassBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            LinearGradient(
                colors: isDark
                    ? [LinkerColor.widgetGlassDarkTop, LinkerColor.widgetGlassDarkBottom]
                    : [LinkerColor.widgetGlassLightTop, LinkerColor.widgetGlassLightBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing,
            )
            LinearGradient(
                colors: [LinkerColor.widgetGlassSheen, .clear],
                startPoint: .top,
                endPoint: .center,
            )
            ContainerRelativeShape()
                .strokeBorder(
                    LinearGradient(
                        colors: [LinkerColor.widgetGlassEdgeHighlight, LinkerColor.widgetGlassEdgeFade],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing,
                    ),
                    lineWidth: 1,
                )
        }
    }
}

// MARK: - 글래스 위 컨텐츠

/// 글래스 배경 위 컨텐츠의 색 톤을 맞추는 modifier.
///
/// Full color 모드에서는 시스템 외관과 상관없이 컨텐츠를 다크 color scheme 으로 렌더해
/// `.primary` 가 흰색이 되도록 한다 (Figma 틴트 글래스의 흰 글자). 보조 글자는 ``GlassSecondaryStyle``.
/// Tinted · Clear 모드에서는 시스템이 색을 다시 입히므로 손대지 않는다.
private struct WidgetGlassContent: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        if renderingMode == .fullColor {
            content.environment(\.colorScheme, .dark)
        } else {
            content
        }
    }
}

/// 글래스 위 보조 글자 스타일.
///
/// 시스템 `.secondary` (다크 기준 흰색 약 55%) 는 글래스 그라디언트 위에서 대비가 부족해,
/// Full color 모드에서는 `LinkerColor.widgetGlassTextSecondary` (흰색 75%) 로 바꾼다.
/// Tinted · Clear · 잠금화면(vibrant) 에서는 시스템 `.secondary` 그대로.
struct GlassSecondaryStyle: ShapeStyle {
    /// 현재 위젯 렌더링 모드에 맞는 실제 스타일을 고른다.
    ///
    /// - Parameter environment: 위젯 렌더링 모드를 담은 환경값.
    /// - Returns: Full color 면 흰색 75%, 그 외엔 시스템 secondary.
    func resolve(in environment: EnvironmentValues) -> some ShapeStyle {
        environment.widgetRenderingMode == .fullColor
            ? AnyShapeStyle(LinkerColor.widgetGlassTextSecondary)
            : AnyShapeStyle(.secondary)
    }
}

extension ShapeStyle where Self == GlassSecondaryStyle {
    /// 글래스 위 보조 글자 (``GlassSecondaryStyle``).
    static var glassSecondary: GlassSecondaryStyle { GlassSecondaryStyle() }
}

extension View {
    /// 홈 화면 위젯에 글래스 배경과 글래스용 컨텐츠 톤을 함께 적용한다.
    ///
    /// `containerBackground(for: .widget)` 에 ``WidgetGlassBackground`` 를 깔고,
    /// Full color 모드에서만 컨텐츠를 흰 글자 톤으로 바꾼다.
    /// `photoFileName` 이 있으면 글래스 그라디언트 대신 사진 + 어두운 scrim (``WidgetPhotoBackground``, #339) 을 깐다 —
    /// 글자는 같은 흰 톤이라 그대로 읽힌다. Tinted · Clear 모드에선 시스템이 배경을 걷어내므로 사진도 함께 빠진다.
    ///
    /// - Parameter photoFileName: App Group `widget-photos/` 의 배경 사진 파일 이름. nil 이면 글래스.
    func widgetGlassStyle(photoFileName: String? = nil) -> some View {
        modifier(WidgetGlassContent())
            .containerBackground(for: .widget) {
                if let photoFileName {
                    WidgetPhotoBackground(fileName: photoFileName)
                } else {
                    WidgetGlassBackground()
                }
            }
    }
}

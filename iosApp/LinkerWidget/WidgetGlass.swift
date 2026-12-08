import WidgetKit
import SwiftUI

// MARK: - 글래스 배경 (#529, #556)

/// 홈 화면 위젯 기본(Full color) 모드용 글래스 배경.
///
/// WidgetKit 은 배경화면을 블러할 수 없어 진짜 Liquid Glass 를 그릴 수 없다. 틴트 그라디언트(#529)는
/// 보라빛이 돌아, 틴트 없이 `LinkerColor.widgetGlassBackground` (흰색 70%) 한 장만 깐다 (#556).
/// 라이트 · 다크 외관 모두 같은 흰 면이라 컨텐츠는 항상 어두운 글자 톤 (``WidgetGlassContent``).
///
/// `containerBackground(for: .widget)` 안에서만 쓴다. Tinted(accented) · Clear 렌더링 모드에서는
/// 시스템이 이 배경을 통째로 제거하고 실제 글래스를 입힌다 (`containerBackgroundRemovable` 기본값 유지).
struct WidgetGlassBackground: View {
    var body: some View {
        LinkerColor.widgetGlassBackground
    }
}

// MARK: - 글래스 위 컨텐츠

/// 글래스 배경 위 컨텐츠의 색 톤을 맞추는 modifier.
///
/// Full color 모드에서는 시스템 외관과 상관없이 컨텐츠를 라이트 color scheme 으로 렌더해
/// `.primary` 가 검정이 되도록 한다 — 흰색 70% 글래스 위에서 읽히는 어두운 글자 (#556).
/// 보조 글자는 ``GlassSecondaryStyle``. Tinted · Clear 모드에서는 시스템이 색을 다시 입히므로 손대지 않는다.
private struct WidgetGlassContent: ViewModifier {
    @Environment(\.widgetRenderingMode) private var renderingMode

    func body(content: Content) -> some View {
        if renderingMode == .fullColor {
            content.environment(\.colorScheme, .light)
        } else {
            content
        }
    }
}

/// 글래스 위 보조 글자 스타일.
///
/// 시스템 `.secondary` 는 반투명 흰 면 뒤로 어두운 배경화면이 비칠 때 대비가 부족해,
/// Full color 모드에서는 `LinkerColor.widgetGlassTextSecondary` (검정 70%) 로 바꾼다 (#556).
/// Tinted · Clear · 잠금화면(vibrant) 에서는 시스템 `.secondary` 그대로.
struct GlassSecondaryStyle: ShapeStyle {
    /// 현재 위젯 렌더링 모드에 맞는 실제 스타일을 고른다.
    ///
    /// - Parameter environment: 위젯 렌더링 모드를 담은 환경값.
    /// - Returns: Full color 면 검정 70%, 그 외엔 시스템 secondary.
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
    /// 홈 화면 위젯에 흰색 70% 글래스 배경과 글래스용 컨텐츠 톤 (어두운 글자) 을 함께 적용한다.
    ///
    /// `containerBackground(for: .widget)` 에 ``WidgetGlassBackground`` 를 깔고,
    /// Full color 모드에서만 컨텐츠를 라이트 톤으로 고정한다.
    /// 디데이 · 오늘 일정 · split · 캘린더 홈 위젯이 모두 같은 배경을 쓴다 (#556).
    func widgetGlassStyle() -> some View {
        modifier(WidgetGlassContent())
            .containerBackground(for: .widget) {
                WidgetGlassBackground()
            }
    }
}

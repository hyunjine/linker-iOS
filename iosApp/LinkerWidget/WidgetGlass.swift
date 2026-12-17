import WidgetKit
import SwiftUI

// MARK: - 글래스 배경 (#529, #556, #579)

/// 홈 화면 위젯 기본(Full color) 모드용 글래스 배경.
///
/// WidgetKit 은 배경화면을 블러할 수 없어 진짜 Liquid Glass 를 그릴 수 없다. 틴트 그라디언트(#529)는
/// 보라빛이 돌아, 틴트 없는 `LinkerColor.widgetGlassBackground` 한 장만 깐다 (#556).
/// 이 색은 홈 화면 외관을 따르는 동적 색이다 (#579) — 라이트는 흰색 70% (흰 면 + 어두운 글자),
/// 다크는 `#1C1C1E` (어두운 면 + 밝은 글자). 글자 톤은 시스템 color scheme 을 그대로 따른다.
///
/// `containerBackground(for: .widget)` 안에서만 쓴다. Tinted(accented) · Clear 렌더링 모드에서는
/// 시스템이 이 배경을 통째로 제거하고 실제 글래스를 입힌다 (`containerBackgroundRemovable` 기본값 유지).
struct WidgetGlassBackground: View {
    var body: some View {
        LinkerColor.widgetGlassBackground
    }
}

// MARK: - 글래스 위 컨텐츠

/// 글래스 위 보조 글자 스타일.
///
/// 시스템 `.secondary` 는 반투명 면 뒤로 배경화면이 비칠 때 대비가 부족해, Full color 모드에서는
/// `LinkerColor.widgetGlassTextSecondary` (라이트 검정 70% · 다크 흰색 60%) 로 바꾼다 (#556, #579).
/// Tinted · Clear · 잠금화면(vibrant) 에서는 시스템 `.secondary` 그대로.
struct GlassSecondaryStyle: ShapeStyle {
    /// 현재 위젯 렌더링 모드에 맞는 실제 스타일을 고른다.
    ///
    /// - Parameter environment: 위젯 렌더링 모드를 담은 환경값.
    /// - Returns: Full color 면 글래스 보조 글자 색, 그 외엔 시스템 secondary.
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
    /// 홈 화면 위젯에 글래스 배경 (``WidgetGlassBackground``) 을 깐다.
    ///
    /// 배경 · 보조 글자 색이 라이트 / 다크 동적 색이라, 컨텐츠는 시스템 color scheme 을 그대로 따른다 —
    /// 라이트는 흰 면 + 어두운 `.primary`, 다크는 `#1C1C1E` 면 + 밝은 `.primary` (#579).
    /// 디데이 · 오늘 일정 · split · 캘린더 · 「우리 사진」 빈 상태 홈 위젯이 모두 같은 배경을 쓴다 (#556).
    func widgetGlassStyle() -> some View {
        containerBackground(for: .widget) {
            WidgetGlassBackground()
        }
    }
}

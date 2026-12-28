import SwiftUI

// Figma `Navigation Bar / Title` (Design System 427:2455) 의 SwiftUI 이식 (#494).
//
// ┌──────────────────────────────────────────────────────────────┐
// │ (‹)            ( 타이틀 pill )            (저장) · (+) · 없음 │
// └──────────────────────────────────────────────────────────────┘
//
// - 네이티브 iOS 26 내비게이션 바 (`.toolbar`) 위에 얹는다. 시스템 글래스 · 전환 애니메이션을 그대로 쓴다.
//   바 배경 · 상단 스크롤 엣지 효과 (블러) 는 끈다 — 각 버튼 · pill 의 글래스만 남긴다 (#508).
// - Leading: 기본은 시스템 back (44pt 글래스 원 + chevron.left, 스와이프 뒤로가기 유지).
//   비활성 (`Leading State=Disabled`) · 커스텀 동작이 필요할 때만 같은 모양의 툴바 버튼으로 바꾼다.
// - Centre: `.principal` 자리에 직접 그린 글래스 pill. 툴바는 principal 버튼에 글래스를 입히지 않아 `.glassEffect` 로 그린다.
//   탭하면 화면 스크롤이 맨 위로 간다 (``View/scrollsToTopOnTitleTap()`` 로 opt-in).
// - Trailing: ``NavigationBarTrailing`` — Text / Icon × Prominent / Glass / Destructive × Enabled / Disabled.
//   Destructive 는 빨간 배경이 아니라 일반 글래스 + 빨간 글리프 (``DestructiveButton`` 과 같은 결정, #599).
//   Figma 의 Disabled 는 "파랑 없는 일반 글래스 + 회색 라벨" = iOS 26 시스템 비활성 툴바 버튼 모양이라,
//   비활성일 때는 prominent 를 빼고 시스템 `.disabled` 에 맡긴다.

/// 내비게이션 바 우측 액션 (Figma `Trailing Style` × `Button Style` × `Button State`). 없으면 `nil` (= `Trailing Style=None`).
struct NavigationBarTrailing {
    /// 버튼 내용 (Figma `Trailing Style`).
    enum Content {
        /// 텍스트 pill ("저장" · "편집").
        case text(String)
        /// 44pt 원형 SF Symbol 버튼.
        ///
        /// - Parameters:
        ///   - systemImage: SF Symbol 이름.
        ///   - accessibilityLabel: VoiceOver 라벨.
        case icon(systemImage: String, accessibilityLabel: String)
    }

    /// 버튼 모양 (Figma `Button Style`).
    enum Style {
        /// 파란 글래스 + 흰 라벨 (`.glassProminent`).
        case prominent
        /// 일반 글래스 + 짙은 글리프.
        case glass
        /// 일반 글래스 + 빨간 글리프 (``LinkerColor/destructiveRed``). 삭제 등 파괴적 액션 (#599).
        /// 빨간 배경으로 칠하지 않는다. 비활성 · 로딩 중에는 시스템 비활성 (회색) 모양이 된다.
        case destructive
    }

    /// 버튼 내용.
    let content: Content
    /// 버튼 모양.
    let style: Style
    /// 활성 여부 (Figma `Button State`). `false` 면 일반 글래스 + 회색 라벨, 탭 무시.
    let isEnabled: Bool
    /// `true` 면 라벨 자리에 인디케이터를 겹쳐 그리고 탭을 무시한다. 모양 (파랑) 은 유지한다 (#269).
    let isLoading: Bool
    /// 탭 콜백.
    let action: () -> Void

    /// 텍스트 버튼.
    ///
    /// - Parameters:
    ///   - label: 라벨 ("저장" · "편집").
    ///   - style: 버튼 모양. 기본 prominent.
    ///   - isEnabled: 활성 여부.
    ///   - isLoading: 저장 중 인디케이터 표시 여부.
    ///   - action: 탭 콜백.
    /// - Returns: 우측 액션.
    static func text(
        _ label: String,
        style: Style = .prominent,
        isEnabled: Bool = true,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> NavigationBarTrailing {
        NavigationBarTrailing(content: .text(label), style: style, isEnabled: isEnabled, isLoading: isLoading, action: action)
    }

    /// 원형 아이콘 버튼.
    ///
    /// - Parameters:
    ///   - systemImage: SF Symbol 이름.
    ///   - accessibilityLabel: VoiceOver 라벨.
    ///   - style: 버튼 모양. 기본 glass.
    ///   - isEnabled: 활성 여부.
    ///   - isLoading: 진행 중 인디케이터 표시 여부 (예: 삭제 중, #599). 켜져 있으면 탭을 무시한다.
    ///   - action: 탭 콜백.
    /// - Returns: 우측 액션.
    static func icon(
        _ systemImage: String,
        accessibilityLabel: String,
        style: Style = .glass,
        isEnabled: Bool = true,
        isLoading: Bool = false,
        action: @escaping () -> Void
    ) -> NavigationBarTrailing {
        NavigationBarTrailing(
            content: .icon(systemImage: systemImage, accessibilityLabel: accessibilityLabel),
            style: style,
            isEnabled: isEnabled,
            isLoading: isLoading,
            action: action
        )
    }
}

extension View {
    /// Figma `Navigation Bar / Title` 내비게이션 바를 붙인다. `NavigationStack` 안의 화면에 쓴다.
    ///
    /// 타이틀을 탭하면 이 화면 안에서 ``scrollsToTopOnTitleTap()`` 을 붙인 스크롤 뷰가 맨 위로 간다.
    ///
    /// ```swift
    /// ScrollView { … }
    ///     .scrollsToTopOnTitleTap()
    ///     .linkerNavigationBar(title: "일정 추가", trailing: .text("저장", isEnabled: canSave) { save() })
    /// ```
    ///
    /// - Parameters:
    ///   - title: 중앙 타이틀. 길면 말줄임.
    ///   - leadingEnabled: 뒤로가기 활성 여부 (Figma `Leading State`). `false` 면 회색 글리프 + 탭 · 스와이프 뒤로가기 무시.
    ///   - onBack: 뒤로가기 동작을 바꿀 때만 넘긴다 (예: 온보딩 루트의 로그아웃). nil 이면 시스템 back (pop).
    ///   - trailing: 우측 액션. nil 이면 없음.
    ///   - secondaryTrailing: ``trailing`` 왼쪽에 따로 떨어진 글래스로 놓는 두 번째 우측 액션 (#613). nil 이면 없음.
    ///   - onTitleTap: 타이틀 탭 시 맨 위로 스크롤에 더해 실행할 동작.
    /// - Returns: 내비게이션 바가 설정된 뷰.
    func linkerNavigationBar(
        title: String,
        leadingEnabled: Bool = true,
        onBack: (() -> Void)? = nil,
        trailing: NavigationBarTrailing? = nil,
        secondaryTrailing: NavigationBarTrailing? = nil,
        onTitleTap: (() -> Void)? = nil
    ) -> some View {
        modifier(
            LinkerNavigationBarModifier(
                title: title,
                leadingEnabled: leadingEnabled,
                onBack: onBack,
                trailing: trailing,
                secondaryTrailing: secondaryTrailing,
                onTitleTap: onTitleTap
            )
        )
    }

    /// 이 스크롤 뷰가 내비게이션 바 타이틀 탭 (``linkerNavigationBar(title:leadingEnabled:onBack:trailing:secondaryTrailing:onTitleTap:)``) 에
    /// 맨 위로 스크롤되게 한다. `ScrollView` 에 바로 붙인다.
    ///
    /// 상태 바 탭 (UIKit `scrollsToTop`) 과는 별개로 동작해 서로 간섭하지 않는다.
    ///
    /// - Returns: 타이틀 탭에 반응하는 스크롤 뷰.
    func scrollsToTopOnTitleTap() -> some View {
        modifier(ScrollsToTopOnTitleTap())
    }
}

extension EnvironmentValues {
    /// 내비게이션 바 타이틀 탭 횟수. 값이 바뀔 때마다 ``View/scrollsToTopOnTitleTap()`` 스크롤 뷰가 맨 위로 간다.
    @Entry var navigationTitleTapCount = 0
}

/// ``View/linkerNavigationBar(title:leadingEnabled:onBack:trailing:secondaryTrailing:onTitleTap:)`` 본체.
private struct LinkerNavigationBarModifier: ViewModifier {
    /// 중앙 타이틀.
    let title: String
    /// 뒤로가기 활성 여부.
    let leadingEnabled: Bool
    /// 커스텀 뒤로가기 동작.
    let onBack: (() -> Void)?
    /// 우측 액션.
    let trailing: NavigationBarTrailing?
    /// 우측 액션 왼쪽의 두 번째 액션.
    let secondaryTrailing: NavigationBarTrailing?
    /// 타이틀 탭 추가 동작.
    let onTitleTap: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    /// 타이틀 탭 횟수 — 하위 스크롤 뷰에 environment 로 내려 맨 위로 스크롤을 트리거한다.
    @State private var titleTapCount = 0

    /// 시스템 back 대신 직접 그린 back 을 쓸지. 시스템 back 은 비활성 상태 · 커스텀 동작을 지원하지 않는다.
    private var usesCustomBack: Bool { !leadingEnabled || onBack != nil }

    /// - Parameter content: 화면 본문.
    func body(content: Content) -> some View {
        content
            .environment(\.navigationTitleTapCount, titleTapCount)
            // 시스템 back 의 길게 누르기 메뉴 · 접근성에 쓰이는 제목. 화면에는 principal pill 이 대신 보인다.
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            // 바 자체 배경은 모든 스크롤 위치에서 투명 (#508). back · 타이틀 pill · trailing 이 각자 글래스를 가져
            // 스크롤 엣지 블러 · 툴바 배경이 겹치면 이중 배경이 된다. 하위 스크롤 뷰 전체에 environment 로 전파된다.
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .navigationBarBackButtonHidden(usesCustomBack)
            .toolbar {
                if usesCustomBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("뒤로가기", systemImage: "chevron.left") {
                            if let onBack { onBack() } else { dismiss() }
                        }
                        .disabled(!leadingEnabled)
                    }
                }
                ToolbarItem(placement: .principal) {
                    NavigationBarTitlePill(title: title) {
                        titleTapCount += 1
                        onTitleTap?()
                    }
                }
                // 툴바 기본 글래스 대신 pill 이 직접 글래스를 그린다.
                .sharedBackgroundVisibility(.hidden)
                if let secondaryTrailing {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationBarTrailingButton(trailing: secondaryTrailing)
                    }
                    // 이웃한 툴바 버튼은 한 글래스로 묶이므로 사이를 떼어 각자 원형 글래스가 되게 한다.
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                }
                if let trailing {
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationBarTrailingButton(trailing: trailing)
                    }
                }
            }
    }
}

/// 중앙 글래스 pill 타이틀 (Figma `Title`: SF 17 Medium, 좌우 20pt, 높이 44pt).
private struct NavigationBarTitlePill: View {
    /// 타이틀.
    let title: String
    /// 탭 콜백.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(LinkerColor.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityLabel(title)
        .accessibilityHint("맨 위로 스크롤")
    }
}

/// 우측 액션 버튼. 툴바가 Button 을 직접 받아야 시스템 글래스 · 비활성 모양이 입혀진다.
private struct NavigationBarTrailingButton: View {
    /// 우측 액션.
    let trailing: NavigationBarTrailing

    var body: some View {
        if trailing.style == .prominent && trailing.isEnabled {
            // 저장 중에도 파랑을 유지해야 해서 `.disabled` 대신 히트 테스트로 막는다 (`.disabled` 는 회색이 된다).
            button
                .buttonStyle(.glassProminent)
                .tint(LinkerColor.primaryBlue)
                .allowsHitTesting(!trailing.isLoading)
        } else if trailing.style == .destructive && trailing.isEnabled && !trailing.isLoading {
            // 일반 글래스는 그대로 두고 글리프만 빨갛게 (#599). 비활성 · 로딩은 아래 시스템 비활성 모양 (회색) 으로.
            button
                .tint(LinkerColor.destructiveRed)
        } else {
            button
                .disabled(!trailing.isEnabled || trailing.isLoading)
        }
    }

    /// 버튼 본체. 스타일은 ``body`` 에서 상태별로 입힌다.
    private var button: some View {
        Button(action: trailing.action) {
            switch trailing.content {
            case let .text(label):
                Text(label)
                    .opacity(trailing.isLoading ? 0 : 1)
                    .overlay {
                        if trailing.isLoading {
                            ProgressView().controlSize(.small).tint(LinkerColor.onPrimary)
                        }
                    }
            case let .icon(systemImage, accessibilityLabel):
                Image(systemName: systemImage)
                    .opacity(trailing.isLoading ? 0 : 1)
                    .overlay {
                        if trailing.isLoading { ProgressView().controlSize(.small) }
                    }
                    .accessibilityLabel(accessibilityLabel)
            }
        }
    }
}

/// ``View/scrollsToTopOnTitleTap()`` 본체. 타이틀 탭 횟수가 바뀌면 `ScrollPosition` 을 맨 위로 옮긴다.
private struct ScrollsToTopOnTitleTap: ViewModifier {
    @Environment(\.navigationTitleTapCount) private var titleTapCount
    @State private var position = ScrollPosition(edge: .top)

    /// - Parameter content: 스크롤 뷰.
    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: titleTapCount) {
                withAnimation(.smooth) { position.scrollTo(edge: .top) }
            }
    }
}

#if DEBUG
#Preview("Navigation bar — Text prominent") {
    NavigationStack {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(0..<30, id: \.self) { Text("행 \($0)").frame(maxWidth: .infinity, minHeight: 44) }
            }
        }
        .scrollsToTopOnTitleTap()
        .linkerNavigationBar(title: "일정 추가", trailing: .text("저장") {})
    }
}

#Preview("Navigation bar — Disabled") {
    NavigationStack {
        Color.clear
            .linkerNavigationBar(title: "에브리타임 시간표", leadingEnabled: false, trailing: .text("편집", isEnabled: false) {})
    }
}

#Preview("Navigation bar — Icon glass") {
    NavigationStack {
        Color.clear
            .linkerNavigationBar(title: "사진첩", trailing: .icon("plus", accessibilityLabel: "사진 추가") {})
    }
}

#Preview("Navigation bar — Two icons") {
    NavigationStack {
        Color.clear
            .linkerNavigationBar(
                title: "사진첩",
                trailing: .icon("plus", accessibilityLabel: "사진 추가") {},
                secondaryTrailing: .icon("map", accessibilityLabel: "사진 지도") {}
            )
    }
}

#Preview("Navigation bar — Icon destructive") {
    NavigationStack {
        Color.clear
            .linkerNavigationBar(title: "사진", trailing: .icon("trash", accessibilityLabel: "사진 삭제", style: .destructive) {})
    }
}
#endif

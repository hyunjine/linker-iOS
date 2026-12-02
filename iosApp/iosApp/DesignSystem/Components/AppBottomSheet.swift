import SwiftUI

/// 바텀시트 높이 규칙.
enum AppSheetSizing {
    /// 콘텐츠 높이에 딱 맞춘다 (Compose `skipPartiallyExpanded = true` 와 같은 "처음부터 다 펼친" 감각).
    case fitContent
    /// 네이티브 detent 집합을 그대로 쓴다 (예: `[.medium, .large]`).
    case detents(Set<PresentationDetent>)
}

extension View {
    /// 앱 공통 바텀시트 (Compose `AppBottomSheet`). 네이티브 `.sheet` + `presentationDetents` 래퍼.
    ///
    /// 드래그 다운 · 스크림 탭 dismiss 와 애니메이션은 시스템에 맡긴다. iOS 26 에서는 부분 높이 시트가
    /// 화면 가장자리에서 떠 있는 Liquid Glass 시트로 그려진다.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩. 사용자가 닫으면 `false` 로 바뀐다.
    ///   - sizing: 높이 규칙. 기본 ``AppSheetSizing/fitContent``.
    ///   - background: 시트 배경. 기본 흰 카드 (기존 앱 톤). `nil` 이면 시스템 (iOS 26 Liquid Glass) 배경. 편집 시트는 ``LinkerColor/surfaceGray``.
    ///   - showsDragIndicator: 상단 드래그 핸들 표시 여부. 자체 ✕/저장 툴바가 있는 편집 시트는 `false`.
    ///   - onDismiss: 시트가 닫힌 뒤 호출 (확정 · 취소 구분 없이).
    ///   - content: 시트 콘텐츠.
    /// - Returns: 시트가 붙은 뷰.
    func appBottomSheet<Content: View>(
        isPresented: Binding<Bool>,
        sizing: AppSheetSizing = .fitContent,
        background: Color? = LinkerColor.surfaceCard,
        showsDragIndicator: Bool = true,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        sheet(isPresented: isPresented, onDismiss: onDismiss) {
            AppSheetContainer(sizing: sizing, background: background, showsDragIndicator: showsDragIndicator, content: content)
        }
    }

    /// `item` 기반 앱 공통 바텀시트. `item` 이 `nil` 이 아니면 표시된다.
    ///
    /// - Parameters:
    ///   - item: 표시할 항목 바인딩. 닫히면 `nil` 로 바뀐다.
    ///   - sizing: 높이 규칙. 기본 ``AppSheetSizing/fitContent``.
    ///   - background: 시트 배경. 기본 흰 카드, `nil` 이면 시스템 (Liquid Glass) 배경.
    ///   - showsDragIndicator: 상단 드래그 핸들 표시 여부.
    ///   - onDismiss: 시트가 닫힌 뒤 호출.
    ///   - content: 항목을 받아 시트 콘텐츠를 만든다.
    /// - Returns: 시트가 붙은 뷰.
    func appBottomSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        sizing: AppSheetSizing = .fitContent,
        background: Color? = LinkerColor.surfaceCard,
        showsDragIndicator: Bool = true,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        sheet(item: item, onDismiss: onDismiss) { value in
            AppSheetContainer(sizing: sizing, background: background, showsDragIndicator: showsDragIndicator) {
                content(value)
            }
        }
    }
}

/// 시트 안 콘텐츠를 감싸 높이 · 배경 · 드래그 핸들을 적용한다.
private struct AppSheetContainer<Content: View>: View {
    let sizing: AppSheetSizing
    let background: Color?
    let showsDragIndicator: Bool
    @ViewBuilder let content: () -> Content

    /// fitContent 일 때 측정한 콘텐츠 높이. 측정 전에는 medium 으로 시작해 깜빡임 없이 맞춰진다.
    @State private var measuredHeight: CGFloat?

    var body: some View {
        content()
            .padding(.top, showsDragIndicator ? 20 : 0)
            .fixedSize(horizontal: false, vertical: sizing.isFitContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredHeight = $0 }
            .frame(maxHeight: sizing.isFitContent ? nil : .infinity, alignment: .top)
            .presentationDetents(detents)
            .presentationDragIndicator(showsDragIndicator ? .visible : .hidden)
            .modifier(SheetBackground(color: background))
    }

    private var detents: Set<PresentationDetent> {
        switch sizing {
        case .fitContent: [measuredHeight.map { .height($0) } ?? .medium]
        case .detents(let set): set
        }
    }
}

private struct SheetBackground: ViewModifier {
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            // iOS 26 부분 높이 시트는 presentationBackground 만으로는 Liquid Glass 가 비쳐 뒤 콘텐츠가 번진다.
            // 콘텐츠 뒤에도 같은 색을 깔아 기존 앱의 불투명 흰 시트를 유지한다.
            content
                .frame(maxWidth: .infinity)
                .background(color, ignoresSafeAreaEdges: .all)
                .presentationBackground(color)
        } else {
            content
        }
    }
}

private extension AppSheetSizing {
    var isFitContent: Bool {
        if case .fitContent = self { true } else { false }
    }
}

#Preview("AppBottomSheet") {
    @Previewable @State var shown = true
    Button("시트 열기") { shown = true }
        .appBottomSheet(isPresented: $shown) {
            VStack(alignment: .leading, spacing: 12) {
                Text("기본 상태").linkerFont(.headline)
                Text("샘플 내용 줄 1").font(.pretendard(15)).foregroundStyle(LinkerColor.textSecondary)
                Text("샘플 내용 줄 2").font(.pretendard(15)).foregroundStyle(LinkerColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
}

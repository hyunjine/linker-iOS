import SwiftUI

/// 좌측에서 밀려 나오는 드로워 (Compose `AppDrawer` = Material `ModalNavigationDrawer`).
///
/// SwiftUI 에는 네이티브 사이드 드로워가 없어 직접 구현한다. 스크림 탭 · 왼쪽 스와이프로 닫힌다.
/// 시트는 흰 카드 + 우측 모서리만 20pt 라운드, 폭 315pt (화면이 더 좁으면 화면 폭 - 56pt).
struct AppDrawer<Main: View, Drawer: View>: View {
    /// 열림 여부 바인딩.
    @Binding var isOpen: Bool
    /// 드로워 시트 안에 그릴 콘텐츠.
    @ViewBuilder let drawer: () -> Drawer
    /// 드로워가 위에 겹쳐질 메인 콘텐츠.
    @ViewBuilder let content: () -> Main

    /// 드래그 중 왼쪽으로 끌린 거리 (음수).
    @GestureState private var dragOffset: CGFloat = 0

    /// - Parameters:
    ///   - isOpen: 열림 여부 바인딩.
    ///   - drawer: 드로워 시트 콘텐츠.
    ///   - content: 메인 콘텐츠.
    init(isOpen: Binding<Bool>, @ViewBuilder drawer: @escaping () -> Drawer, @ViewBuilder content: @escaping () -> Main) {
        self._isOpen = isOpen
        self.drawer = drawer
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            let width = min(315, proxy.size.width - 56)
            let offset = isOpen ? min(0, dragOffset) : -width
            let progress = 1 + offset / width

            ZStack(alignment: .leading) {
                content()

                LinkerColor.scrim
                    .opacity(progress)
                    .ignoresSafeArea()
                    .allowsHitTesting(isOpen)
                    .onTapGesture { isOpen = false }

                drawer()
                    .frame(width: width, alignment: .topLeading)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .background {
                        UnevenRoundedRectangle(bottomTrailingRadius: 20, topTrailingRadius: 20)
                            .fill(LinkerColor.surfaceCard)
                            .ignoresSafeArea()
                    }
                    .offset(x: offset)
                    .accessibilityHidden(!isOpen)
            }
            .gesture(
                DragGesture(minimumDistance: 12)
                    .updating($dragOffset) { value, state, _ in
                        if isOpen { state = value.translation.width }
                    }
                    .onEnded { value in
                        if isOpen, value.predictedEndTranslation.width < -width / 2 { isOpen = false }
                    },
                isEnabled: isOpen
            )
            .animation(.smooth(duration: 0.3), value: isOpen)
        }
    }
}

#Preview("AppDrawer") {
    @Previewable @State var open = true
    AppDrawer(isOpen: $open) {
        VStack(alignment: .leading, spacing: 0) {
            Text("샘플 드로워").linkerFont(.headline).padding(.bottom, 16)
            ForEach(1...4, id: \.self) { i in
                Text("메뉴 항목 \(i)").font(.pretendard(15)).frame(height: 44)
            }
        }
        .padding(20)
    } content: {
        Button("드로워 열기") { open = true }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinkerColor.surfaceGray)
    }
}

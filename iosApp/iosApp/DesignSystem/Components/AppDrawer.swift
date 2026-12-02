import SwiftUI
import UIKit

/// 좌측에서 밀려 나오는 드로워 (Compose `AppDrawer` = Material `ModalNavigationDrawer`).
///
/// SwiftUI 에는 네이티브 사이드 드로워가 없어 직접 구현한다. 스크림 탭 · 왼쪽 드래그로 닫힌다.
/// 시트는 흰 카드 + 우측 모서리만 20pt 라운드, 폭 315pt (화면이 더 좁으면 화면 폭 - 56pt).
///
/// 드래그 닫기는 Material `ModalNavigationDrawer` 와 같은 느낌으로 맞춘다 (#484).
/// - 열린 상태에서 시트 · 스크림 어디서든 왼쪽으로 끌면 손가락을 따라 시트가 움직이고 스크림이 옅어진다.
/// - 폭의 절반 이상 끌었거나 왼쪽 속도가 400pt/s 이상이면 닫히고, 아니면 다시 열린 위치로 돌아간다.
/// - 시트 안 `ScrollView` 의 팬이 SwiftUI 제스처를 막으므로 UIKit 팬 (`DrawerClosePan`) 으로 인식한다.
///   왼쪽 가로 드래그로 시작할 때만 시작해 세로 스크롤 · 버튼 탭은 그대로 둔다.
/// - 닫힌 상태에서는 팬을 끄므로 메인 (캘린더 월 페이징 등) 제스처와 겹치지 않는다.
struct AppDrawer<Main: View, Drawer: View>: View {
    /// 열림 여부 바인딩.
    @Binding var isOpen: Bool
    /// 드로워 시트 안에 그릴 콘텐츠.
    @ViewBuilder let drawer: () -> Drawer
    /// 드로워가 위에 겹쳐질 메인 콘텐츠.
    @ViewBuilder let content: () -> Main

    /// 드래그 중 왼쪽으로 끌린 거리 (음수가 닫는 방향).
    @State private var dragOffset: CGFloat = 0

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
            let offset = isOpen ? max(-width, min(0, dragOffset)) : -width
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
                DrawerClosePan(isEnabled: isOpen) { translation in
                    dragOffset = translation
                } onEnd: { translation, velocity in
                    let shouldClose = translation < -width * Self.positionalThreshold
                        || velocity < -Self.velocityThreshold
                    withAnimation(.smooth(duration: 0.3)) {
                        if shouldClose { isOpen = false }
                        dragOffset = 0
                    }
                }
            )
            .animation(.smooth(duration: 0.3), value: isOpen)
        }
    }

    /// 닫힘 판정 거리 비율 (Material `DrawerPositionalThreshold` = 0.5).
    private static var positionalThreshold: CGFloat { 0.5 }
    /// 닫힘 판정 속도 pt/s (Material `DrawerVelocityThreshold` = 400dp/s).
    private static var velocityThreshold: CGFloat { 400 }
}

/// 열린 드로어를 왼쪽으로 끌어 닫는 UIKit 팬 제스처.
///
/// 왼쪽 가로 방향으로 움직이기 시작할 때만 시작하고, 시작하면 그 아래 `UIScrollView` 팬은
/// 이 제스처가 실패할 때까지 기다리게 해 (세로 드래그면 즉시 실패) 스크롤과 동시에 움직이지 않는다.
private struct DrawerClosePan: UIGestureRecognizerRepresentable {
    /// 팬 활성 여부 (드로어가 열려 있을 때만 true).
    let isEnabled: Bool
    /// 드래그 중 가로 이동량 (pt) 전달.
    let onChange: (CGFloat) -> Void
    /// 손을 뗐거나 취소됐을 때 가로 이동량 · 가로 속도 (pt/s) 전달.
    let onEnd: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let dx = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .began, .changed:
            onChange(dx)
        case .ended:
            onEnd(dx, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed:
            onEnd(0, 0)
        default:
            break
        }
    }

    /// 시작 조건 · 스크롤 뷰와의 우선순위를 정하는 delegate.
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            // 왼쪽 + 가로 우세일 때만 (세로 스크롤 · 오른쪽 드래그는 양보).
            return v.x < 0 && abs(v.x) > abs(v.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // 드로어 안 ScrollView 팬은 이 팬이 실패 (= 세로 드래그) 한 뒤에만 시작.
            otherGestureRecognizer.view is UIScrollView && otherGestureRecognizer is UIPanGestureRecognizer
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

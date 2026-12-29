import SwiftUI

// 메인 캘린더를 위로 끌어 올려 오늘로 이동하는 제스처 (#617).

/// 끌어 올린 거리로 「놓으면 오늘로 이동」 여부를 정하는 순수 상태.
///
/// 손가락이 닿아 있는 동안만 판정한다. 튕겨 돌아오는 움직임이나 빠르게 튕긴 관성은 세지 않는다.
struct PullUpGesture: Equatable {
    /// 놓으면 이동하는 문턱 — 내용이 실제로 밀려 올라간 거리 (pt). 고무줄 저항 때문에 손가락은 이보다 더 움직인다.
    static let threshold: CGFloat = 64
    /// 문턱을 넘은 뒤 이만큼 되돌리면 취소. 문턱 근처의 손떨림으로 안내 · 햅틱이 반복되지 않게 한다.
    static let cancelSlack: CGFloat = 12

    /// 손가락으로 끌고 있는지.
    private(set) var isDragging = false
    /// 지금 놓으면 이동하는지. 놓은 뒤에도 제자리로 돌아올 때까지 유지해 사라지는 동안 안내 문구가 바뀌지 않는다.
    private(set) var isArmed = false

    /// 끌기 시작.
    mutating func begin() {
        isDragging = true
        isArmed = false
    }

    /// 거리가 바뀌었다. 손을 뗀 뒤에는 제자리로 돌아왔을 때 초기화만 한다.
    ///
    /// - Parameter distance: 위로 밀려 올라간 거리 (pt). 아래로 당기면 음수.
    mutating func update(distance: CGFloat) {
        guard isDragging else {
            if distance <= 0 { isArmed = false }
            return
        }
        isArmed = distance >= (isArmed ? Self.threshold - Self.cancelSlack : Self.threshold)
    }

    /// 손을 뗐다.
    ///
    /// - Parameter distance: 손을 뗀 순간의 거리 (pt).
    /// - Returns: 오늘로 이동해야 하면 true.
    mutating func end(distance: CGFloat) -> Bool {
        guard isDragging else { return false }
        update(distance: distance)
        isDragging = false
        return isArmed
    }

    /// 안내가 드러난 정도 (0...1).
    ///
    /// - Parameter distance: 위로 밀려 올라간 거리 (pt).
    static func progress(distance: CGFloat) -> CGFloat {
        min(1, max(0, distance / threshold))
    }
}

/// 오늘로 갈 때 달을 옮기는 방식.
enum TodayTransition: Equatable {
    /// 이미 이번 달 — 오늘 칸만 강조.
    case highlight
    /// 가까운 달 — 옆으로 넘겨 이동.
    case slide
    /// 먼 달 · 동작 줄이기 — 흐려졌다가 이번 달로 나타난다. 수백 달을 훑으며 끊기지 않는다.
    case fade

    /// 옆으로 넘겨 가는 최대 개월 수.
    static let maxSlideMonths = 3

    /// - Parameters:
    ///   - months: 보이는 달에서 이번 달까지의 개월 수 (음수 가능).
    ///   - reduceMotion: 동작 줄이기 설정.
    init(months: Int, reduceMotion: Bool) {
        if months == 0 {
            self = .highlight
        } else if abs(months) <= Self.maxSlideMonths, !reduceMotion {
            self = .slide
        } else {
            self = .fade
        }
    }
}

extension View {
    /// 세로 `ScrollView` 를 위로 끌어 올렸다 놓으면 `action` 을 부른다. 내용이 화면보다 길지 않은 스크롤뷰에 쓴다.
    ///
    /// - Parameter action: 문턱을 넘긴 채 손을 뗐을 때.
    func pullUpToToday(perform action: @escaping () -> Void) -> some View {
        modifier(PullUpToTodayModifier(action: action))
    }
}

/// 거리 상태를 여기 가둬, 끄는 동안 캘린더 본문이 매 프레임 다시 계산되지 않게 한다.
private struct PullUpToTodayModifier: ViewModifier {
    let action: () -> Void

    @State private var gesture = PullUpGesture()
    @State private var distance: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self, of: Self.distance) { _, new in
                distance = max(0, new)
                gesture.update(distance: new)
            }
            .onScrollPhaseChange { old, new, context in
                if new == .interacting {
                    gesture.begin()
                } else if old == .interacting, gesture.end(distance: Self.distance(context.geometry)) {
                    action()
                }
            }
            .overlay(alignment: .bottom) {
                PullUpHint(isArmed: gesture.isArmed, progress: PullUpGesture.progress(distance: distance))
            }
            .sensoryFeedback(trigger: gesture.isArmed) { _, armed in armed ? .impact : nil }
    }

    /// 쉬는 위치에서 위로 밀려 올라간 거리. 새로고침 중 위 inset 이 늘어도 쉬는 위치가 0 이다.
    private static func distance(_ geometry: ScrollGeometry) -> CGFloat {
        geometry.contentOffset.y + geometry.contentInsets.top
    }
}

/// 끌어 올릴 때 아래쪽 빈 자리에 나타나는 글래스 안내.
private struct PullUpHint: View {
    /// 지금 놓으면 이동하는지.
    let isArmed: Bool
    /// 드러난 정도 (0...1).
    let progress: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isArmed ? "calendar" : "arrow.up")
                .contentTransition(reduceMotion ? .opacity : .symbolEffect(.replace))
            Text(isArmed ? "놓으면 오늘로 이동" : "올려서 오늘로 이동")
        }
        .font(.linker(13, weight: .semibold))
        .foregroundStyle(isArmed ? LinkerColor.primaryBlue : LinkerColor.textPrimary)
        .padding(.horizontal, 14)
        .frame(height: 36)
        .glassEffect(.regular, in: .capsule)
        .animation(.snappy(duration: 0.2), value: isArmed)
        .scaleEffect(reduceMotion ? 1 : 0.85 + 0.15 * progress)
        .opacity(progress)
        .padding(.bottom, 8)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

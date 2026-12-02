import SwiftUI
import UIKit

/// 스켈레톤 최소 노출 시간 (#406). 조회가 빨라도 스켈레톤이 깜빡이듯 사라지지 않도록.
let skeletonMinDuration: Duration = .milliseconds(800)

/// shimmer 한 번이 화면을 가로지르는 주기 (#408).
private let shimmerPeriod: TimeInterval = 1.3
/// shimmer 빛 띠의 폭 (화면 폭 대비).
private let shimmerBandRatio: CGFloat = 0.45
/// 빛 띠 기울기 — 띠 폭 대비 세로 이동량.
private let shimmerTilt: CGFloat = 0.35

/// 로딩 스켈레톤의 텍스트 한 줄 자리 (Compose `SkeletonBar`). 양 끝이 둥근 막대.
struct SkeletonBar: View {
    /// 막대 폭.
    let width: CGFloat
    /// 막대 높이. 모서리 반경은 높이의 절반.
    let height: CGFloat
    /// 채움 색. 기본 ``LinkerColor/skeletonFill``, 카드 밖 라벨 자리는 ``LinkerColor/skeletonLabel``.
    var color: Color = LinkerColor.skeletonFill

    var body: some View {
        Capsule()
            .fill(color)
            .frame(width: width, height: height)
            .skeletonShimmer()
    }
}

/// 로딩 스켈레톤의 이미지 · 뱃지 · 컨트롤 자리 (Compose `SkeletonBox`). 크기는 `.frame` 으로 지정.
struct SkeletonBox<S: Shape>: View {
    /// 모양.
    let shape: S
    /// 채움 색. 기본 ``LinkerColor/skeletonFill``.
    var color: Color = LinkerColor.skeletonFill

    /// - Parameters:
    ///   - shape: 모양 (예: `Circle()`, `.rect(cornerRadius: 12)`).
    ///   - color: 채움 색.
    init(_ shape: S, color: Color = LinkerColor.skeletonFill) {
        self.shape = shape
        self.color = color
    }

    var body: some View {
        shape
            .fill(color)
            .skeletonShimmer()
    }
}

extension View {
    /// 빛 띠가 좌 → 우로 지나가는 shimmer 를 덧씌운다 (#408).
    ///
    /// 띠 위치는 화면 (global) 좌표 기준이고 진행도는 현재 시각에서 계산하므로, 화면의 모든 스켈레톤 블록이
    /// 따로 그려져도 빛이 한 줄로 이어져 지나간다. 모양은 원본 뷰의 알파로 마스킹된다.
    ///
    /// - Returns: shimmer 가 적용된 뷰.
    func skeletonShimmer() -> some View {
        modifier(SkeletonShimmerModifier())
    }
}

private struct SkeletonShimmerModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if !reduceMotion {
                GeometryReader { proxy in
                    let frame = proxy.frame(in: .global)
                    TimelineView(.animation) { context in
                        shimmer(frame: frame, date: context.date)
                    }
                }
                .mask(content)
                .allowsHitTesting(false)
            }
        }
    }

    private func shimmer(frame: CGRect, date: Date) -> some View {
        let screenWidth = Self.screenWidth
        let phase = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: shimmerPeriod) / shimmerPeriod
        let band = screenWidth * shimmerBandRatio
        // 띠 중심이 화면 왼쪽 밖 (-band) 에서 오른쪽 밖 (width + band) 까지 이동. 화면 좌표를 블록 로컬 UnitPoint 로 옮긴다.
        let center = -band + CGFloat(phase) * (screenWidth + band * 2)
        let w = max(frame.width, 1)
        let h = max(frame.height, 1)
        let start = UnitPoint(x: (center - band / 2 - frame.minX) / w, y: (0 - frame.minY) / h)
        let end = UnitPoint(x: (center + band / 2 - frame.minX) / w, y: (band * shimmerTilt - frame.minY) / h)
        return LinearGradient(
            colors: [.clear, LinkerColor.skeletonShimmer, .clear],
            startPoint: start,
            endPoint: end
        )
    }

    /// 현재 창 폭. 띠 폭 · 이동 거리 기준.
    @MainActor private static var screenWidth: CGFloat {
        let scene = UIApplication.shared.connectedScenes.first { $0 is UIWindowScene } as? UIWindowScene
        return scene?.screen.bounds.width ?? 402
    }
}

/// `operation` 을 실행하되, 걸린 시간이 `minDuration` 보다 짧으면 남은 만큼 기다린 뒤 결과를 돌려준다 (#406).
///
/// 스켈레톤을 띄운 로딩에서 결과 반영 직전에 감싸 최소 노출 시간을 보장한다. 에러는 그대로 전파한다.
///
/// ```swift
/// let items = try await withSkeletonMinDuration { try await repository.fetch() }
/// ```
///
/// - Parameters:
///   - minDuration: 최소 소요 시간. 기본 ``skeletonMinDuration`` (0.8초).
///   - operation: 실제 조회.
/// - Returns: `operation` 의 결과.
func withSkeletonMinDuration<T>(
    _ minDuration: Duration = skeletonMinDuration,
    operation: () async throws -> T
) async rethrows -> T {
    let clock = ContinuousClock()
    let start = clock.now
    let result = try await operation()
    let remaining = minDuration - (clock.now - start)
    if remaining > .zero {
        try? await Task.sleep(for: remaining)
    }
    return result
}

#Preview("Skeleton") {
    VStack(alignment: .leading, spacing: 12) {
        SkeletonBar(width: 80, height: 12, color: LinkerColor.skeletonLabel)
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 12) {
                    SkeletonBox(Circle()).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonBar(width: 160, height: 14)
                        SkeletonBar(width: 100, height: 12)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
    }
    .padding(16)
    .frame(maxHeight: .infinity)
    .background(LinkerColor.surfaceGray)
}

import SwiftUI

/// 시간축 — 0시 ~ 24시 눈금선 + 「오전 9시 / 오후 2시」 라벨 (Figma 507:2200 `Timeline (scroll)`).
///
/// 콘텐츠 좌표 (``TimelineCanvasGeometry``) 로 절대 배치한다. 빈 날은 흐리게 (선 60% · 라벨 50%).
struct TimelineAxisView: View {
    /// 캔버스 좌표.
    let geometry: TimelineCanvasGeometry
    /// 빈 날 흐린 표시.
    var isFaint = false
    /// 지금 배지와 겹쳐 숨길 시 (없으면 nil).
    var hiddenHour: Int?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(0...24, id: \.self) { hour in
                let y = TimelineCanvasGeometry.y(hour: hour)
                Rectangle()
                    .fill(LinkerColor.timelineGridLine)
                    .frame(width: geometry.gridWidth, height: 1)
                    .opacity(isFaint ? 0.6 : 1)
                    .offset(x: TimelineCanvasGeometry.gridLeadingX, y: y)
                Text(TimelineFormat.hourLabel(hour))
                    .font(.linker(11, weight: .medium))
                    .foregroundStyle(LinkerColor.timelineHourLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(
                        width: TimelineCanvasGeometry.labelWidth,
                        height: TimelineCanvasGeometry.labelHeight,
                        alignment: .trailing
                    )
                    .opacity(hour == hiddenHour ? 0 : (isFaint ? 0.5 : 1))
                    .offset(
                        x: TimelineCanvasGeometry.labelTrailingX - TimelineCanvasGeometry.labelWidth,
                        y: y - 7
                    )
            }
        }
        .frame(width: geometry.width, height: TimelineCanvasGeometry.contentHeight, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// 지금 시각 빨간 선 + 「15:20」 배지 (Figma `Now` 517:2398).
struct TimelineNowLine: View {
    /// 캔버스 좌표.
    let geometry: TimelineCanvasGeometry
    /// 지금 분 (그 날 0시 기준).
    let minute: Int

    /// 배지 왼쪽 x (Figma 12 + 16).
    static let badgeLeadingX: CGFloat = 28
    /// 배지 높이.
    static let badgeHeight: CGFloat = 14

    var body: some View {
        let y = TimelineCanvasGeometry.y(minute: minute)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(LinkerColor.timelineNow)
                .frame(width: geometry.gridWidth, height: 1.5)
                .offset(x: TimelineCanvasGeometry.gridLeadingX, y: y - 0.75)
            Text(TimelineFormat.nowBadge(minute))
                .font(.linker(10, weight: .semibold))
                .foregroundStyle(LinkerColor.timelineNowText)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 5)
                .frame(height: Self.badgeHeight)
                .background(LinkerColor.timelineNow, in: .rect(cornerRadius: 7))
                .offset(x: Self.badgeLeadingX, y: y - Self.badgeHeight / 2)
        }
        .frame(width: geometry.width, height: TimelineCanvasGeometry.contentHeight, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("지금 \(TimelineFormat.time(minute))")
    }

    /// 배지와 겹쳐 가릴 시간축 라벨의 시. 라벨 가운데가 지금 선에서 12pt 안이면 숨긴다.
    ///
    /// - Parameter minute: 지금 분.
    /// - Returns: 숨길 시, 없으면 nil.
    static func collidingHour(minute: Int) -> Int? {
        let nearest = Int((Double(minute) / 60).rounded())
        let distance = abs(CGFloat(minute - nearest * 60)) * TimelineMetrics.hourHeight / 60
        return distance < 12 ? nearest : nil
    }
}

/// 빈 날 「일정 없는 하루」 카드 (Figma `Empty State` 513:2992).
struct TimelineEmptyCard: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "clock")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(LinkerColor.textSecondary)
                .frame(width: 36, height: 36)
            Text("일정 없는 하루")
                .font(.linker(17, weight: .semibold))
                .foregroundStyle(LinkerColor.timelineTitle)
            Text("빈 시간을 길게 눌러 바로 일정을 만들어요")
                .font(.linker(14))
                .foregroundStyle(LinkerColor.timelineHourLabel)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 20))
        .shadow(color: LinkerColor.timelineCardShadow, radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}

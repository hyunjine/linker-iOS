import SwiftUI

/// 날짜 상세 타임라인 화면 (#544 · #546).
///
/// 항목을 ``TimelineLayout/layout(_:)`` 으로 배치하고 ``TimelineCanvas`` 를 세로 스크롤로 보여 준다.
///
/// 처음 스크롤 위치 (``TimelineCanvasGeometry/initialScrollOffset(viewportHeight:nowMinute:)``):
/// - 기본은 오전 9시 선이 맨 위 (Figma 507:2200).
/// - 보는 날이 오늘이고 지금 선이 그 화면 밖 (9시 전이거나 화면 아래쪽 1시간 안쪽보다 늦음) 이면,
///   지금 선이 화면 위에서 1/3 지점에 오도록 옮긴다. 날짜가 바뀌면 다시 맞춘다.
///
/// 빈 날 (블록 없음) 은 시간축을 흐리게 그리고 「일정 없는 하루」 카드를 화면에 고정해 띄운다.
struct DayTimelineView: View {
    let date: Date
    let items: [TimelineItem]
    /// 지금 시각 (오늘이면 현재 시각 선을 그린다). 테스트 · 프리뷰에서 고정할 수 있게 주입.
    let now: Date
    var onSelect: (TimelineItem) -> Void = { _ in }
    /// 작성자 색. 시트에서 `model.ownerColors` 를 넘긴다 (기본: 프로필 로드 전 팔레트).
    var ownerColors: OwnerColors = .default
    /// 오늘 판정 · 지금 분 계산에 쓰는 달력.
    var calendar: Calendar = .current
    /// 처음 보일 때 되살릴 스크롤 위치 (#563). nil 이면 위 처음 위치 규칙을 따른다.
    var restoredOffset: CGFloat?
    /// 세로 스크롤 위치가 바뀔 때. 시트가 잠시 내려갈 때 위치를 기억하는 데 쓴다 (#563).
    var onOffsetChange: (CGFloat) -> Void = { _ in }

    @State private var scrollPosition = ScrollPosition(edge: .top)

    /// 오늘이면 지금 분 (0시 기준), 아니면 nil.
    private var nowMinute: Int? {
        Self.nowMinute(date: date, now: now, calendar: calendar)
    }

    var body: some View {
        let blocks = TimelineLayout.layout(items).blocks
        GeometryReader { proxy in
            ScrollView(.vertical) {
                TimelineCanvas(
                    blocks: blocks,
                    nowMinute: nowMinute,
                    ownerColors: ownerColors,
                    width: proxy.size.width,
                    onSelect: onSelect
                )
            }
            .scrollPosition($scrollPosition)
            .overlay(alignment: .topLeading) {
                if blocks.isEmpty {
                    TimelineEmptyOverlay(viewport: proxy.size)
                }
            }
            .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { _, offset in
                onOffsetChange(offset)
            }
            .onAppear {
                if let restoredOffset {
                    scrollPosition.scrollTo(y: restoredOffset)
                } else {
                    scrollToInitial(viewportHeight: proxy.size.height)
                }
            }
            .onChange(of: date) { scrollToInitial(viewportHeight: proxy.size.height) }
        }
    }

    private func scrollToInitial(viewportHeight: CGFloat) {
        scrollPosition.scrollTo(
            y: TimelineCanvasGeometry.initialScrollOffset(viewportHeight: viewportHeight, nowMinute: nowMinute)
        )
    }

    /// 보는 날이 오늘이면 지금 분.
    ///
    /// - Parameters:
    ///   - date: 보는 날.
    ///   - now: 지금.
    ///   - calendar: 달력.
    /// - Returns: 0...1439, 오늘이 아니면 nil.
    static func nowMinute(date: Date, now: Date, calendar: Calendar) -> Int? {
        guard calendar.isDate(date, inSameDayAs: now) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// 빈 날 「일정 없는 하루」 카드를 스크롤과 상관없이 화면 (뷰포트) 에 고정해 놓는다.
/// 가로는 눈금선 가운데, 세로는 Figma 508:2655 처럼 위에서 200pt (화면이 낮으면 가운데).
struct TimelineEmptyOverlay: View {
    /// 스크롤 뷰 크기.
    let viewport: CGSize

    /// Figma 카드 윗변 y.
    static let preferredTop: CGFloat = 200
    /// Figma 카드 높이 (세로 가운데 계산용 근사).
    static let cardHeight: CGFloat = 126

    /// 카드 윗변 y.
    ///
    /// - Parameter viewportHeight: 뷰포트 높이.
    /// - Returns: y.
    static func top(viewportHeight: CGFloat) -> CGFloat {
        min(preferredTop, max(0, (viewportHeight - cardHeight) / 2))
    }

    var body: some View {
        let geometry = TimelineCanvasGeometry(width: viewport.width)
        TimelineEmptyCard()
            .frame(width: geometry.gridWidth)
            .offset(x: TimelineCanvasGeometry.gridLeadingX, y: Self.top(viewportHeight: viewport.height))
            .allowsHitTesting(false)
    }
}

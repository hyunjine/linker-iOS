#if DEBUG
import SwiftUI

/// 타임라인 프리뷰 · 렌더 테스트용 샘플 (#546). Figma 507:2200 (기본) · 508:2256 (겹침 많은 날) · 508:2655 (빈 날) 의
/// 블록 위치를 레이아웃 엔진 없이 손으로 옮긴 값이다. 엔진 좌표계 (0시 = 0, 1시간 = 48pt) 기준.
enum TimelinePreviewSamples {

    /// Figma 샘플 작성자 색.
    static let ownerColors = OwnerColors(
        me: LinkerColor.timelineSampleMe,
        partner: LinkerColor.timelineSamplePartner,
        us: LinkerColor.timelineSampleUs
    )

    /// Figma 타임라인 뷰포트 크기 (시트 안 `Timeline (scroll)`).
    static let viewport = CGSize(width: 402, height: 680)

    /// 기본 화면 지금 시각 (오후 3:20).
    static let mainNowMinute = 15 * 60 + 20

    // MARK: 블록 생성

    private static func y(_ minute: Int) -> CGFloat { CGFloat(minute) * TimelineMetrics.hourHeight / 60 }

    private static func event(
        _ id: String, _ title: String, _ owner: TimelineOwner, _ start: Int, _ end: Int?
    ) -> TimelineItem {
        TimelineItem(id: id, kind: .event, title: title, owner: owner, startMinute: start, endMinute: end)
    }

    private static func todo(_ id: String, _ title: String, _ owner: TimelineOwner, _ minute: Int) -> TimelineItem {
        TimelineItem(id: id, kind: .todo, title: title, owner: owner, startMinute: minute, endMinute: nil)
    }

    /// 시간 길이 블록 (일정 regular · narrow).
    private static func duration(
        _ item: TimelineItem, style: TimelineBlock.Style = .regular,
        column: Int = 0, of count: Int = 1, sharesRow: Bool = false
    ) -> TimelineBlock {
        let end = item.endMinute ?? item.startMinute + 60
        return TimelineBlock(
            id: item.id, content: .item(item), style: style, lane: .main,
            top: y(item.startMinute), height: y(end) - y(item.startMinute),
            column: column, columnCount: count, sharesRowWithRightLane: sharesRow
        )
    }

    /// 30분 이하 일정 (시작에 윗변).
    private static func thinEvent(_ item: TimelineItem) -> TimelineBlock {
        TimelineBlock(
            id: item.id, content: .item(item), style: .thin, lane: .main,
            top: y(item.startMinute), height: TimelineMetrics.thinBlockHeight,
            column: 0, columnCount: 1, sharesRowWithRightLane: false
        )
    }

    /// main 칸 한 줄 할 일 · 묶음 (알림 시각에 세로 가운데).
    private static func thinTodo(_ id: String, _ content: TimelineBlock.Content, minute: Int) -> TimelineBlock {
        TimelineBlock(
            id: id, content: content, style: .thin, lane: .main,
            top: y(minute) - TimelineMetrics.thinBlockHeight / 2, height: TimelineMetrics.thinBlockHeight,
            column: 0, columnCount: 1, sharesRowWithRightLane: false
        )
    }

    /// 오른쪽 칸 할 일 · 묶음.
    private static func rightLane(_ id: String, _ content: TimelineBlock.Content, minute: Int) -> TimelineBlock {
        TimelineBlock(
            id: id, content: content, style: .narrow, lane: .right,
            top: y(minute) - TimelineMetrics.rightLaneBlockHeight / 2, height: TimelineMetrics.rightLaneBlockHeight,
            column: 0, columnCount: 1, sharesRowWithRightLane: false
        )
    }

    // MARK: Figma 507:2200 — 기본

    static let mainBlocks: [TimelineBlock] = {
        let flight = todo("t-flight", "항공권 예약하기", .me, 9 * 60 + 30)
        let gift = todo("t-gift", "선물 준비하기", .me, 12 * 60)
        let hotel = todo("t-hotel", "호텔 예약하기", .partner, 14 * 60 + 30)
        let ring = todo("t-ring", "커플링 찾기", .us, 17 * 60)
        return [
            thinTodo(flight.id, .item(flight), minute: flight.startMinute),
            duration(event("e-brunch", "브런치 데이트", .us, 10 * 60, nil)),
            thinTodo(gift.id, .item(gift), minute: gift.startMinute),
            duration(event("e-cafe", "카페 미팅", .me, 14 * 60, 16 * 60), sharesRow: true),
            rightLane(hotel.id, .item(hotel), minute: hotel.startMinute),
            thinTodo(ring.id, .item(ring), minute: ring.startMinute),
            duration(event("e-dinner", "저녁 약속", .partner, 19 * 60, 21 * 60)),
        ]
    }()

    // MARK: Figma 508:2256 — 겹침 많은 날

    /// 겹침 많은 날의 섞인 할 일 묶음 (main 칸) id.
    static let denseMixedGroupID = "group:t-cake"

    static let denseBlocks: [TimelineBlock] = {
        let gift = todo("t-gift", "선물 준비하기", .me, 12 * 60 + 30)
        let mixed = [todo("t-cake", "케이크 픽업", .partner, 17 * 60 + 30), todo("t-letter", "편지 쓰기", .me, 17 * 60 + 40)]
        let wine = [todo("t-wine", "와인 고르기", .me, 19 * 60 + 30), todo("t-candle", "케이크 초 챙기기", .partner, 19 * 60 + 40)]
        let restaurant = todo("t-restaurant", "레스토랑 예약 확인", .partner, 20 * 60 + 30)
        return [
            thinEvent(event("e-yoga", "아침 요가", .me, 9 * 60, 9 * 60 + 30)),
            duration(event("e-hospital", "병원 진료", .me, 10 * 60, 11 * 60 + 30), style: .narrow, column: 0, of: 3),
            duration(event("e-brunch", "브런치 데이트", .us, 10 * 60 + 30, 12 * 60), style: .narrow, column: 1, of: 3),
            duration(event("e-meeting", "팀 회의", .partner, 11 * 60, 12 * 60), style: .narrow, column: 2, of: 3),
            thinTodo(gift.id, .item(gift), minute: gift.startMinute),
            thinEvent(event("e-lunch", "점심 약속", .partner, 13 * 60, 13 * 60 + 30)),
            duration(event("e-cafe", "카페 미팅", .me, 14 * 60, 16 * 60), style: .narrow, column: 0, of: 2),
            duration(event("e-pilates", "필라테스", .partner, 15 * 60, 16 * 60 + 30), style: .narrow, column: 1, of: 2),
            thinTodo(denseMixedGroupID, .todoGroup(mixed), minute: mixed[0].startMinute),
            thinEvent(event("e-flower", "꽃 픽업", .me, 18 * 60 + 30, 19 * 60)),
            duration(event("e-anniversary", "기념일 저녁", .us, 19 * 60, 21 * 60), sharesRow: true),
            rightLane("group:t-wine", .todoGroup(wine), minute: wine[0].startMinute),
            rightLane(restaurant.id, .item(restaurant), minute: restaurant.startMinute),
        ]
    }()
}

/// 스크롤 없이 한 화면 (뷰포트) 을 그리는 정적 타임라인. ``DayTimelineView`` 와 같은 구성 (캔버스 + 빈 날 카드) 을
/// 고정 오프셋으로 잘라 보여 준다. `ImageRenderer` 로 PNG 를 뽑아 Figma 와 비교하는 데 쓴다.
struct TimelineViewportSnapshot: View {
    /// 블록.
    let blocks: [TimelineBlock]
    /// 지금 분 (오늘이 아니면 nil).
    var nowMinute: Int?
    /// 뷰포트 크기.
    var viewport: CGSize = TimelinePreviewSamples.viewport
    /// 처음부터 펼쳐 둘 묶음.
    var expandedGroupID: String?

    var body: some View {
        let offset = TimelineCanvasGeometry.initialScrollOffset(viewportHeight: viewport.height, nowMinute: nowMinute)
        ZStack(alignment: .topLeading) {
            TimelineCanvas(
                blocks: blocks,
                nowMinute: nowMinute,
                ownerColors: TimelinePreviewSamples.ownerColors,
                width: viewport.width,
                expandedGroupID: expandedGroupID,
                onSelect: { _ in }
            )
            .offset(y: -offset)
            if blocks.isEmpty {
                TimelineEmptyOverlay(viewport: viewport)
            }
        }
        .frame(width: viewport.width, height: viewport.height, alignment: .topLeading)
        .clipped()
        .background(Color.white)
    }
}

#Preview("기본 (507:2200)") {
    TimelineViewportSnapshot(blocks: TimelinePreviewSamples.mainBlocks, nowMinute: TimelinePreviewSamples.mainNowMinute)
}

#Preview("겹침 많은 날 (508:2256)") {
    TimelineViewportSnapshot(blocks: TimelinePreviewSamples.denseBlocks)
}

#Preview("할 일 묶음 펼침") {
    TimelineViewportSnapshot(
        blocks: TimelinePreviewSamples.denseBlocks,
        expandedGroupID: TimelinePreviewSamples.denseMixedGroupID
    )
}

#Preview("빈 날 (508:2655)") {
    TimelineViewportSnapshot(blocks: [])
}

#Preview("DayTimelineView · 스크롤") {
    DayTimelineView(date: .now, items: [], now: .now, ownerColors: TimelinePreviewSamples.ownerColors)
}
#endif

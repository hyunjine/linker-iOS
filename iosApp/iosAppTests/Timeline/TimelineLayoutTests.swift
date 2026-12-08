import CoreGraphics
import Testing
@testable import Linker

/// 날짜 상세 타임라인 레이아웃 엔진 규칙 (#545).
struct TimelineLayoutTests {

    // MARK: - 헬퍼

    /// 시각 (시, 분) → 0시 기준 분.
    private func m(_ hour: Int, _ minute: Int = 0) -> Int { hour * 60 + minute }

    /// 분 → y (1시간 48pt).
    private func y(_ minute: Int) -> CGFloat { CGFloat(minute) * 48 / 60 }

    private func event(_ id: String, _ start: Int, _ end: Int?, owner: TimelineOwner = .me) -> TimelineItem {
        TimelineItem(id: id, kind: .event, title: id, owner: owner, startMinute: start, endMinute: end)
    }

    private func todo(_ id: String, _ minute: Int, owner: TimelineOwner = .me) -> TimelineItem {
        TimelineItem(id: id, kind: .todo, title: id, owner: owner, startMinute: minute, endMinute: nil)
    }

    private func layout(_ items: [TimelineItem]) -> [TimelineBlock] {
        TimelineLayout.layout(items).blocks
    }

    private func block(_ id: String, in blocks: [TimelineBlock]) throws -> TimelineBlock {
        try #require(blocks.first { $0.id == id })
    }

    // MARK: - 빈 입력 · 기본 위치

    @Test func emptyInputHasNoBlocks() {
        #expect(layout([]).isEmpty)
    }

    @Test func eventTopAndHeightFollowMinutes() throws {
        let blocks = layout([event("a", m(10), m(11, 30))])
        let a = try block("a", in: blocks)
        #expect(a.top == y(m(10)))
        #expect(a.top == 480)
        #expect(a.height == 72)
        #expect(a.style == .regular)
        #expect(a.lane == .main)
        #expect(a.column == 0)
        #expect(a.columnCount == 1)
        #expect(a.sharesRowWithRightLane == false)
        #expect(a.content == .item(event("a", m(10), m(11, 30))))
    }

    @Test func eventWithoutEndIsOneHour() throws {
        let a = try block("a", in: layout([event("a", m(14), nil)]))
        #expect(a.top == y(m(14)))
        #expect(a.height == 48)
        #expect(a.style == .regular)
    }

    // MARK: - 30분 이하 일정 (thin)

    @Test func thirtyMinuteEventIsThinAlignedToStart() throws {
        let a = try block("a", in: layout([event("a", m(9), m(9, 30))]))
        #expect(a.style == .thin)
        #expect(a.top == y(m(9)))
        #expect(a.height == 22)
    }

    @Test func thirtyOneMinuteEventIsRegular() throws {
        let a = try block("a", in: layout([event("a", m(9), m(9, 31))]))
        #expect(a.style == .regular)
        #expect(a.height == y(31))
    }

    @Test func zeroLengthEventIsThin() throws {
        let a = try block("a", in: layout([event("a", m(9), m(9))]))
        #expect(a.style == .thin)
        #expect(a.height == 22)
    }

    @Test func endBeforeStartIsTreatedAsZeroLength() throws {
        let a = try block("a", in: layout([event("a", m(9), m(8))]))
        #expect(a.style == .thin)
        #expect(a.top == y(m(9)))
    }

    // MARK: - 겹침 열

    @Test func backToBackEventsDoNotOverlap() throws {
        let blocks = layout([event("a", m(10), m(11)), event("b", m(11), m(12))])
        for id in ["a", "b"] {
            let b = try block(id, in: blocks)
            #expect(b.column == 0)
            #expect(b.columnCount == 1)
            #expect(b.style == .regular)
        }
    }

    @Test func twoOverlappingEventsGetTwoNarrowColumns() throws {
        // Figma 508:2256 카페 미팅 14:00–16:00 · 필라테스 15:00–16:30.
        let blocks = layout([event("cafe", m(14), m(16)), event("pilates", m(15), m(16, 30))])
        let cafe = try block("cafe", in: blocks)
        let pilates = try block("pilates", in: blocks)
        #expect(cafe.column == 0)
        #expect(pilates.column == 1)
        #expect(cafe.columnCount == 2)
        #expect(pilates.columnCount == 2)
        #expect(cafe.style == .narrow)
        #expect(pilates.style == .narrow)
    }

    @Test func threeWayOverlapGetsThreeColumns() throws {
        // Figma 508:2256 병원 10:00–11:30 · 브런치 10:30–12:00 · 팀 회의 11:00–12:00.
        let blocks = layout([
            event("meeting", m(11), m(12)),
            event("brunch", m(10, 30), m(12)),
            event("hospital", m(10), m(11, 30)),
        ])
        #expect(try block("hospital", in: blocks).column == 0)
        #expect(try block("brunch", in: blocks).column == 1)
        #expect(try block("meeting", in: blocks).column == 2)
        #expect(blocks.allSatisfy { $0.columnCount == 3 && $0.style == .narrow })
    }

    @Test func freedColumnIsReusedInsideCluster() throws {
        // a 9–10, b 9:30–11, c 10–10:45. c 는 a 가 끝난 열 0 을 다시 쓴다.
        let blocks = layout([event("a", m(9), m(10)), event("b", m(9, 30), m(11)), event("c", m(10), m(10, 45))])
        #expect(try block("a", in: blocks).column == 0)
        #expect(try block("b", in: blocks).column == 1)
        #expect(try block("c", in: blocks).column == 0)
        #expect(blocks.allSatisfy { $0.columnCount == 2 })
    }

    @Test func columnCountIsPerCluster() throws {
        let blocks = layout([
            event("a", m(9), m(10)), event("b", m(9), m(10)),
            event("c", m(13), m(14)),
        ])
        #expect(try block("a", in: blocks).columnCount == 2)
        #expect(try block("b", in: blocks).columnCount == 2)
        let c = try block("c", in: blocks)
        #expect(c.columnCount == 1)
        #expect(c.style == .regular)
    }

    @Test func identicalTimesOrderedById() throws {
        let blocks = layout([event("z", m(9), m(10)), event("a", m(9), m(10)), event("m", m(9), m(10))])
        #expect(try block("a", in: blocks).column == 0)
        #expect(try block("m", in: blocks).column == 1)
        #expect(try block("z", in: blocks).column == 2)
        #expect(blocks.map(\.id) == ["a", "m", "z"])
    }

    @Test func shorterEventFirstWhenSameStart() throws {
        let blocks = layout([event("long", m(9), m(11)), event("short", m(9), m(10))])
        #expect(try block("short", in: blocks).column == 0)
        #expect(try block("long", in: blocks).column == 1)
    }

    @Test func thinEventOverlapsByVisualExtent() throws {
        // 9:00–9:15 (thin, 22pt = 27.5분) 와 9:20 시작 일정은 시각으로는 안 겹치지만 화면에선 겹친다.
        let blocks = layout([event("thin", m(9), m(9, 15)), event("next", m(9, 20), m(10, 30))])
        let thin = try block("thin", in: blocks)
        let next = try block("next", in: blocks)
        #expect(thin.columnCount == 2)
        #expect(next.columnCount == 2)
        #expect(thin.style == .thin)
        #expect(next.style == .narrow)
        #expect(thin.column != next.column)
    }

    @Test func thinEventFarEnoughDoesNotOverlap() throws {
        // thin 9:00 은 y 432...454, 9:30 일정은 456 부터.
        let blocks = layout([event("thin", m(9), m(9, 15)), event("next", m(9, 30), m(10, 30))])
        #expect(blocks.allSatisfy { $0.columnCount == 1 })
    }

    // MARK: - 할 일

    @Test func singleTodoIsThinCenteredOnTime() throws {
        // Figma 507:2200 「항공권 예약하기」 9:30 → 중심 y = 456.
        let t = try block("t", in: layout([todo("t", m(9, 30))]))
        #expect(t.style == .thin)
        #expect(t.lane == .main)
        #expect(t.height == 22)
        #expect(t.top + t.height / 2 == y(m(9, 30)))
        #expect(t.content == .item(todo("t", m(9, 30))))
    }

    @Test func todosWithinFifteenMinutesAreGrouped() throws {
        let blocks = layout([todo("b", m(17, 40), owner: .me), todo("a", m(17, 30), owner: .partner)])
        #expect(blocks.count == 1)
        let g = try block("group:a", in: blocks)
        #expect(g.style == .thin)
        #expect(g.lane == .main)
        #expect(g.top + g.height / 2 == y(m(17, 30)))
        #expect(g.content == .todoGroup([todo("a", m(17, 30), owner: .partner), todo("b", m(17, 40))]))
    }

    @Test func todosExactlyFifteenMinutesApartAreGrouped() {
        let blocks = layout([todo("a", m(8)), todo("b", m(8, 15))])
        #expect(blocks.map(\.id) == ["group:a"])
    }

    @Test func todosSixteenMinutesApartAreSeparate() {
        let blocks = layout([todo("a", m(8)), todo("b", m(8, 16))])
        #expect(blocks.map(\.id) == ["a", "b"])
    }

    @Test func groupWindowIsMeasuredFromFirstTodo() {
        // 8:00, 8:10, 8:20 — 이전 항목과는 10분씩이지만 첫 항목과 20분이라 8:20 은 새 묶음.
        let blocks = layout([todo("a", m(8)), todo("b", m(8, 10)), todo("c", m(8, 20))])
        #expect(blocks.map(\.id).sorted() == ["c", "group:a"])
        let group = blocks.first { $0.id == "group:a" }
        #expect(group?.content == .todoGroup([todo("a", m(8)), todo("b", m(8, 10))]))
    }

    @Test func todosAtIdenticalTimeGroupedInIdOrder() {
        let blocks = layout([todo("b", m(12)), todo("a", m(12))])
        #expect(blocks.map(\.id) == ["group:a"])
        #expect(blocks.first?.content == .todoGroup([todo("a", m(12)), todo("b", m(12))]))
    }

    @Test func manyTodosChunkIntoWindows() {
        // 10분 간격 12개: 0,10 | 20,30 | 40,50 | ... → 2개씩 6 묶음.
        let todos = (0..<12).map { todo(String(format: "t%02d", $0), m(6) + $0 * 10) }
        let blocks = layout(todos)
        #expect(blocks.count == 6)
        #expect(blocks.map(\.id) == ["group:t00", "group:t02", "group:t04", "group:t06", "group:t08", "group:t10"])
        #expect(blocks.allSatisfy { $0.lane == .main && $0.style == .thin })
    }

    // MARK: - 오른쪽 칸

    @Test func todoInsideEventGoesToRightLane() throws {
        // Figma 507:2200 카페 미팅 14:00–16:00 + 호텔 예약하기 14:30.
        let blocks = layout([event("cafe", m(14), m(16)), todo("hotel", m(14, 30))])
        let hotel = try block("hotel", in: blocks)
        #expect(hotel.lane == .right)
        #expect(hotel.style == .narrow)
        #expect(hotel.height == 36)
        #expect(hotel.top + hotel.height / 2 == y(m(14, 30)))
        #expect(hotel.sharesRowWithRightLane == false)
        let cafe = try block("cafe", in: blocks)
        #expect(cafe.sharesRowWithRightLane)
        #expect(cafe.style == .regular)
        #expect(cafe.columnCount == 1)
    }

    @Test func todoAtEventStartGoesToRightLane() throws {
        let blocks = layout([event("e", m(14), m(15)), todo("t", m(14))])
        #expect(try block("t", in: blocks).lane == .right)
    }

    @Test func todoAtEventEndStaysInMainLane() throws {
        // Figma 508:2256 「선물 준비하기」 12:30 vs 브런치 ~12:00 — 종료 시각은 일정 밖.
        let blocks = layout([event("e", m(11), m(12)), todo("t", m(12))])
        let t = try block("t", in: blocks)
        #expect(t.lane == .main)
        #expect(try block("e", in: blocks).sharesRowWithRightLane == false)
    }

    @Test func todoInsideNoEndEventUsesOneHour() throws {
        let blocks = layout([event("e", m(9), nil), todo("in", m(9, 59)), todo("out", m(10, 20))])
        #expect(try block("in", in: blocks).lane == .right)
        #expect(try block("out", in: blocks).lane == .main)
    }

    @Test func todoGroupInsideEventGoesToRightLane() throws {
        // Figma 508:2256 기념일 저녁 19:00–21:00 + 와인(7:30) · 케이크 초(7:40) 묶음 + 레스토랑(20:30).
        let blocks = layout([
            event("dinner", m(19), m(21)),
            todo("wine", m(19, 30)), todo("candle", m(19, 40)),
            todo("restaurant", m(20, 30)),
        ])
        let group = try block("group:wine", in: blocks)
        #expect(group.lane == .right)
        #expect(group.top + group.height / 2 == y(m(19, 30)))
        let restaurant = try block("restaurant", in: blocks)
        #expect(restaurant.lane == .right)
        #expect(restaurant.top + restaurant.height / 2 == y(m(20, 30)))
        #expect(try block("dinner", in: blocks).sharesRowWithRightLane)
    }

    @Test func rightLaneBlocksArePushedDown() throws {
        // 14:00 과 14:20 은 묶이지 않고(20분), 중앙 정렬하면 36pt 블록이 겹친다 → 둘째를 첫째 아래로.
        let blocks = layout([event("e", m(14), m(16)), todo("a", m(14)), todo("b", m(14, 20)), todo("c", m(14, 40))])
        let a = try block("a", in: blocks)
        let b = try block("b", in: blocks)
        let c = try block("c", in: blocks)
        #expect(a.top == y(m(14)) - 18)
        #expect(b.top == a.top + 36)
        #expect(c.top == b.top + 36)
    }

    @Test func rightLaneBlocksPulledUpAtEndOfDay() throws {
        let blocks = layout([event("e", m(23), m(24)), todo("a", m(23, 30)), todo("b", m(23, 50))])
        let a = try block("a", in: blocks)
        let b = try block("b", in: blocks)
        #expect(b.top + b.height == 1152)
        #expect(a.top + a.height <= b.top)
    }

    @Test func rightLaneOnlyNarrowsOverlappingMainBlocks() throws {
        let blocks = layout([
            event("morning", m(8), m(9)),
            event("cafe", m(14), m(16)),
            todo("hotel", m(14, 30)),
        ])
        #expect(try block("morning", in: blocks).sharesRowWithRightLane == false)
        #expect(try block("cafe", in: blocks).sharesRowWithRightLane)
    }

    @Test func wholeClusterSharesRowWithRightLane() throws {
        // 오른쪽 칸 블록이 a 와만 세로로 겹쳐도, 같은 겹침 묶음 b 도 열 폭을 맞춰야 하므로 함께 좁힌다.
        let blocks = layout([
            event("a", m(9), m(10)),
            event("b", m(9, 45), m(12)),
            todo("t", m(9, 10)),
        ])
        #expect(try block("t", in: blocks).lane == .right)
        #expect(try block("a", in: blocks).sharesRowWithRightLane)
        #expect(try block("b", in: blocks).sharesRowWithRightLane)
    }

    @Test func mainLaneTodoOverlappingEventVisuallyGetsColumn() throws {
        // 8:55 할 일은 9:00 일정 시간 밖 → main. 중앙 정렬로 화면상 9:00 일정과 겹치므로 열을 나눈다.
        let blocks = layout([event("e", m(9), m(10)), todo("t", m(8, 55))])
        let t = try block("t", in: blocks)
        let e = try block("e", in: blocks)
        #expect(t.lane == .main)
        #expect(t.style == .thin)
        #expect(e.style == .narrow)
        #expect(t.columnCount == 2)
        #expect(t.column != e.column)
    }

    // MARK: - 자정 경계

    @Test func eventFromPreviousDayStartsAtZero() throws {
        let a = try block("a", in: layout([event("a", -120, m(2))]))
        #expect(a.top == 0)
        #expect(a.height == y(m(2)))
    }

    @Test func eventIntoNextDayIsClampedAt1440() throws {
        let a = try block("a", in: layout([event("a", m(22), m(26))]))
        #expect(a.top == y(m(22)))
        #expect(a.top + a.height == 1152)
    }

    @Test func noEndEventNearMidnightIsClamped() throws {
        // 23:45 + 60분 → 24:00 에서 잘려 15분 → thin. 하루 아래로 넘치지 않게 끌어올린다.
        let a = try block("a", in: layout([event("a", m(23, 45), nil)]))
        #expect(a.style == .thin)
        #expect(a.top + a.height <= 1152)
    }

    @Test func todoAtMidnightStaysInsideDay() throws {
        let t = try block("t", in: layout([todo("t", 0)]))
        #expect(t.top == 0)
        let late = try block("late", in: layout([todo("late", m(23, 59))]))
        #expect(late.top + late.height == 1152)
    }

    // MARK: - 결정성

    @Test func outputIsIndependentOfInputOrder() {
        let items = [
            event("hospital", m(10), m(11, 30)),
            event("brunch", m(10, 30), m(12)),
            event("meeting", m(11), m(12)),
            event("cafe", m(14), m(16)),
            event("pilates", m(15), m(16, 30)),
            event("dinner", m(19), m(21)),
            todo("gift", m(12, 30)),
            todo("cake", m(17, 30)), todo("letter", m(17, 40)),
            todo("wine", m(19, 30)), todo("candle", m(19, 40)),
            todo("restaurant", m(20, 30)),
        ]
        let expected = TimelineLayout.layout(items)
        #expect(TimelineLayout.layout(items.reversed()) == expected)
        #expect(TimelineLayout.layout(items.sorted { $0.title > $1.title }) == expected)
    }

    @Test func blocksSortedByTopThenLane() {
        let blocks = layout([
            event("cafe", m(14), m(16)),
            todo("hotel", m(14, 30)),
            todo("air", m(9, 30)),
            event("brunch", m(10), m(11)),
        ])
        #expect(blocks.map(\.id) == ["air", "brunch", "cafe", "hotel"])
        #expect(zip(blocks, blocks.dropFirst()).allSatisfy { $0.top <= $1.top })
    }

    @Test func figma507FullDay() throws {
        // Figma 507:2200 기본 화면 재현.
        let blocks = layout([
            todo("air", m(9, 30)),
            event("brunch", m(10), m(11)),
            todo("gift", m(12)),
            event("cafe", m(14), m(16)),
            todo("hotel", m(14, 30)),
            todo("ring", m(17)),
            event("dinner", m(19), m(21)),
        ])
        #expect(blocks.count == 7)
        #expect(blocks.filter { $0.lane == .right }.map(\.id) == ["hotel"])
        #expect(blocks.filter(\.sharesRowWithRightLane).map(\.id) == ["cafe"])
        #expect(blocks.filter { $0.style == .thin }.map(\.id) == ["air", "gift", "ring"])
        #expect(blocks.allSatisfy { $0.columnCount == 1 })
    }
}

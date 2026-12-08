import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Linker

/// 타임라인 UI 표시 규칙 · 좌표 (#546).
struct TimelineFormatTests {

    @Test func timeUsesKoreanPeriod() {
        #expect(TimelineFormat.time(0) == "오전 12:00")
        #expect(TimelineFormat.time(9 * 60 + 30) == "오전 9:30")
        #expect(TimelineFormat.time(12 * 60) == "오후 12:00")
        #expect(TimelineFormat.time(19 * 60 + 5) == "오후 7:05")
        #expect(TimelineFormat.time(1440) == "오전 12:00")
    }

    @Test func hourLabels() {
        #expect(TimelineFormat.hourLabel(9) == "오전 9시")
        #expect(TimelineFormat.hourLabel(12) == "오후 12시")
        #expect(TimelineFormat.hourLabel(14) == "오후 2시")
        #expect(TimelineFormat.hourLabel(0) == "자정")
        #expect(TimelineFormat.hourLabel(24) == "자정")
    }

    @Test func ownerChipLabels() {
        #expect(TimelineFormat.ownerLabel(.me) == "나")
        #expect(TimelineFormat.ownerLabel(.partner) == "상대방")
        #expect(TimelineFormat.ownerLabel(.us) == "우리")
    }

    @Test func accessibilityLabelHasTimeTitleOwner() {
        let event = TimelineItem(id: "e", kind: .event, title: "카페 미팅", owner: .me, startMinute: 840, endMinute: 960)
        #expect(TimelineFormat.accessibilityLabel(event) == "일정, 오후 2:00부터 오후 4:00까지, 카페 미팅, 나")
        let todo = TimelineItem(id: "t", kind: .todo, title: "호텔 예약하기", owner: .partner, startMinute: 870, endMinute: nil)
        #expect(TimelineFormat.accessibilityLabel(todo) == "할 일, 오후 2:30, 호텔 예약하기, 상대방")
    }

    @Test func nowBadgeIs24Hour() {
        #expect(TimelineFormat.nowBadge(15 * 60 + 20) == "15:20")
    }
}

struct TimelineCanvasGeometryTests {

    private let geometry = TimelineCanvasGeometry(width: 402)

    /// Figma 좌표 = 캔버스 y − (오전 9시 스크롤 432pt).
    private func figmaFrame(_ block: TimelineBlock) -> CGRect {
        geometry.frame(for: block).offsetBy(dx: 0, dy: -432)
    }

    private func block(_ id: String, in blocks: [TimelineBlock]) -> TimelineBlock {
        blocks.first { $0.id == id }!
    }

    @Test func mainFrameMatchesFigma() {
        let blocks = TimelinePreviewSamples.mainBlocks
        #expect(figmaFrame(block("t-flight", in: blocks)) == CGRect(x: 70, y: 29, width: 310, height: 22))
        #expect(figmaFrame(block("e-brunch", in: blocks)) == CGRect(x: 70, y: 65, width: 310, height: 46))
        #expect(figmaFrame(block("e-cafe", in: blocks)) == CGRect(x: 70, y: 257, width: 188, height: 94))
        #expect(figmaFrame(block("t-hotel", in: blocks)) == CGRect(x: 262, y: 262, width: 118, height: 36))
    }

    @Test func denseFrameMatchesFigma() {
        let blocks = TimelinePreviewSamples.denseBlocks
        #expect(figmaFrame(block("e-yoga", in: blocks)) == CGRect(x: 70, y: 17, width: 310, height: 22))
        let hospital = figmaFrame(block("e-hospital", in: blocks))
        #expect(hospital.minX == 70 && hospital.minY == 65 && abs(hospital.width - 100.667) < 0.01 && hospital.height == 70)
        let meeting = figmaFrame(block("e-meeting", in: blocks))
        #expect(abs(meeting.minX - 279.333) < 0.01 && meeting.minY == 113 && meeting.height == 46)
        #expect(figmaFrame(block("e-pilates", in: blocks)) == CGRect(x: 227, y: 305, width: 153, height: 70))
        #expect(figmaFrame(block("group:t-cake", in: blocks)) == CGRect(x: 70, y: 413, width: 310, height: 22))
        #expect(figmaFrame(block("e-flower", in: blocks)) == CGRect(x: 70, y: 473, width: 310, height: 22))
        #expect(figmaFrame(block("e-anniversary", in: blocks)) == CGRect(x: 70, y: 497, width: 188, height: 94))
        #expect(figmaFrame(block("group:t-wine", in: blocks)) == CGRect(x: 262, y: 502, width: 118, height: 36))
        #expect(figmaFrame(block("t-restaurant", in: blocks)) == CGRect(x: 262, y: 550, width: 118, height: 36))
    }

    @Test func narrowOnlyWhenColumnIsNarrow() {
        let blocks = TimelinePreviewSamples.denseBlocks
        let hospital = block("e-hospital", in: blocks)
        let cafe = block("e-cafe", in: blocks)
        let hotel = block("t-restaurant", in: blocks)
        #expect(TimelineCanvas.renderStyle(hospital, width: geometry.frame(for: hospital).width) == .narrow)
        #expect(TimelineCanvas.renderStyle(cafe, width: geometry.frame(for: cafe).width) == .regular)
        #expect(TimelineCanvas.renderStyle(hotel, width: 118) == .narrow)
    }

    @Test func initialScrollPutsNineAtTop() {
        #expect(TimelineCanvasGeometry.initialScrollOffset(viewportHeight: 680, nowMinute: nil) == 432)
        // 지금 15:20 은 9시 화면 안 → 그대로.
        #expect(TimelineCanvasGeometry.initialScrollOffset(viewportHeight: 680, nowMinute: 920) == 432)
    }

    @Test func initialScrollFollowsNowWhenLater() {
        let offset = TimelineCanvasGeometry.initialScrollOffset(viewportHeight: 680, nowMinute: 22 * 60)
        let nowY = TimelineCanvasGeometry.y(minute: 22 * 60)
        #expect(nowY > offset && nowY < offset + 680 - TimelineMetrics.hourHeight)
    }

    @Test func initialScrollClampsAtEnd() {
        let offset = TimelineCanvasGeometry.initialScrollOffset(viewportHeight: 680, nowMinute: 23 * 60 + 59)
        #expect(offset == TimelineCanvasGeometry.contentHeight - 680)
    }

    @Test func mixedOwnersGroupIsGray() {
        let todos = [
            TimelineItem(id: "a", kind: .todo, title: "a", owner: .me, startMinute: 0, endMinute: nil),
            TimelineItem(id: "b", kind: .todo, title: "b", owner: .partner, startMinute: 5, endMinute: nil),
        ]
        #expect(TimelineCanvas.groupPalette(todos, colors: .default) == .mixed)
        #expect(TimelineCanvas.groupPalette([todos[0], todos[0]], colors: .default) == .owner(.me, colors: .default))
    }

    @Test func expandedCardFlipsAboveNearMidnight() {
        let blockFrame = CGRect(x: 262, y: TimelineCanvasGeometry.contentHeight - 40, width: 118, height: 36)
        let card = TimelineCanvas.expandedCardFrame(for: blockFrame, count: 2, geometry: geometry)
        #expect(card.maxY <= blockFrame.minY)
        #expect(card.maxX <= 70 + geometry.blockAreaWidth)
        #expect(card.width == TimelineTodoGroupExpandedCard.minWidth)
    }

    @Test func nowMinuteOnlyToday() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 8, day: 4, hour: 15, minute: 20))!
        let other = calendar.date(byAdding: .day, value: 1, to: now)!
        #expect(DayTimelineView.nowMinute(date: now, now: now, calendar: calendar) == 920)
        #expect(DayTimelineView.nowMinute(date: other, now: now, calendar: calendar) == nil)
    }
}

/// Figma 비교용 PNG 렌더. 환경 변수 `TIMELINE_RENDER_DIR` (xcodebuild 에서는 `TEST_RUNNER_TIMELINE_RENDER_DIR`)
/// 이 있을 때만 파일을 쓴다. 없으면 렌더가 되는지만 확인한다.
@MainActor
struct TimelineRenderTests {

    private var outputDir: URL? {
        ProcessInfo.processInfo.environment["TIMELINE_RENDER_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    private func render(_ view: some View, name: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try #require(renderer.uiImage)
        #expect(image.size.width > 0)
        if let outputDir {
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            try #require(image.pngData()).write(to: outputDir.appending(path: "\(name).png"))
        }
    }

    @Test func renderMain() throws {
        try render(
            TimelineViewportSnapshot(blocks: TimelinePreviewSamples.mainBlocks, nowMinute: TimelinePreviewSamples.mainNowMinute),
            name: "main"
        )
    }

    @Test func renderDense() throws {
        try render(TimelineViewportSnapshot(blocks: TimelinePreviewSamples.denseBlocks), name: "dense")
    }

    @Test func renderDenseExpanded() throws {
        try render(
            TimelineViewportSnapshot(
                blocks: TimelinePreviewSamples.denseBlocks,
                expandedGroupID: TimelinePreviewSamples.denseMixedGroupID
            ),
            name: "dense-expanded"
        )
    }

    @Test func renderEmpty() throws {
        try render(TimelineViewportSnapshot(blocks: []), name: "empty")
    }

    /// 실제 ``DayTimelineView`` (ScrollView) 를 창에 올려 처음 스크롤 위치까지 찍는다.
    /// 엔진이 스텁이면 빈 날 화면, 엔진이 있으면 그 결과가 찍힌다.
    @Test func renderLiveDayTimelineView() async throws {
        let now = Calendar.current.date(bySettingHour: 15, minute: 20, second: 0, of: .now)!
        let host = UIHostingController(
            rootView: DayTimelineView(date: now, items: [], now: now, ownerColors: TimelinePreviewSamples.ownerColors)
                .background(Color.white)
        )
        // 시트 안처럼 상태 바 safe area 없이 놓는다 (창 맨 위 safe area 만큼 콘텐츠가 밀리지 않게).
        host.safeAreaRegions = []
        let window = UIWindow(frame: CGRect(origin: .zero, size: TimelinePreviewSamples.viewport))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(800))
        host.view.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        #expect(image.size == TimelinePreviewSamples.viewport)
        if let outputDir {
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
            try #require(image.pngData()).write(to: outputDir.appending(path: "live-day-timeline.png"))
        }
        window.isHidden = true
    }
}

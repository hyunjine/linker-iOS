import Foundation
import Testing
@testable import Linker

/// 「오늘의 우리」 · 「함께한 날」 위젯 계산 (``WidgetGlance``) 테스트 (#519).
struct WidgetGlanceTests {

    // MARK: - 함께한 날

    @Test func togetherCountsAnchorAsDayOneAndFindsNextAnniversary() throws {
        let t = try #require(WidgetGlance.together(anchorISO: "2024-02-14", todayISO: "2026-12-03"))
        #expect(t.days == 1024)
        #expect(t.next?.label == "3주년")
        #expect(t.next.map { WidgetGlance.iso($0.date) } == "2027-02-14")
        #expect(t.daysUntilNext == 73)
        // 직전 기념일 1000일 (2026-11-09) → 3주년 (2027-02-14): 97일 중 24일 경과.
        #expect(abs(t.progress - 24.0 / 97.0) < 0.0001)
    }

    @Test func togetherOnAnchorDayIsDayOneWithProgressFromAnchor() throws {
        let t = try #require(WidgetGlance.together(anchorISO: "2026-12-03", todayISO: "2026-12-03"))
        #expect(t.days == 1)
        #expect(t.next?.label == "50일")
        #expect(t.daysUntilNext == 49)
        #expect(t.progress == 0)
    }

    @Test func togetherOnMilestoneDayIsDdayAndFullProgress() throws {
        // 100일 = 시작일 + 99일.
        let t = try #require(WidgetGlance.together(anchorISO: "2026-01-01", todayISO: "2026-04-10"))
        #expect(t.days == 100)
        #expect(t.next?.label == "100일")
        #expect(t.daysUntilNext == 0)
        #expect(t.progress == 1)
    }

    @Test func togetherRejectsFutureOrMalformedAnchor() {
        #expect(WidgetGlance.together(anchorISO: "2027-01-01", todayISO: "2026-12-03") == nil)
        #expect(WidgetGlance.together(anchorISO: "2026-02-30", todayISO: "2026-12-03") == nil)
        #expect(WidgetGlance.together(anchorISO: "", todayISO: "2026-12-03") == nil)
    }

    @Test func leapDayAnniversaryFallsOnFeb28() throws {
        let anchor = try #require(WidgetGlance.date("2024-02-29"))
        let first = WidgetGlance.milestones(anchor: anchor).first { $0.label == "1주년" }
        #expect(first.map { WidgetGlance.iso($0.date) } == "2025-02-28")
    }

    @Test func dBadgeFormats() {
        #expect(WidgetGlance.dBadge(73) == "D-73")
        #expect(WidgetGlance.dBadge(0) == "D-DAY")
        #expect(WidgetGlance.dBadge(-3) == "D+3")
    }

    @Test func groupedInsertsCommasEveryThreeDigits() {
        #expect(WidgetGlance.grouped(7) == "7")
        #expect(WidgetGlance.grouped(999) == "999")
        #expect(WidgetGlance.grouped(1024) == "1,024")
        #expect(WidgetGlance.grouped(1234567) == "1,234,567")
        #expect(WidgetGlance.grouped(-1024) == "-1,024")
    }

    // MARK: - 오늘의 우리

    private let items: [WidgetGlance.TimedItem] = [
        .init(startTime: nil, endTime: nil),            // 할 일
        .init(startTime: "11:00", endTime: "12:00"),     // 치과
        .init(startTime: "14:00", endTime: "16:00"),     // 카페 데이트
        .init(startTime: "19:30", endTime: nil),         // 팀 회식
    ]

    @Test func nextItemPicksEarliestUpcoming() throws {
        let next = try #require(WidgetGlance.nextItem(items, nowMinutes: 12 * 60 + 40))
        #expect(next.index == 2)
        #expect(next.state == .upcoming(minutes: 80))
    }

    @Test func nextItemPrefersOngoingEvent() throws {
        let next = try #require(WidgetGlance.nextItem(items, nowMinutes: 11 * 60 + 30))
        #expect(next.index == 1)
        #expect(next.state == .ongoing)
    }

    @Test func nextItemIsNilAfterLastEvent() {
        #expect(WidgetGlance.nextItem(items, nowMinutes: 19 * 60 + 30) == nil)
        #expect(WidgetGlance.nextItem([], nowMinutes: 0) == nil)
    }

    @Test func remainingLabelFormats() {
        #expect(WidgetGlance.remainingLabel(.upcoming(minutes: 80)) == "1시간 20분 후")
        #expect(WidgetGlance.remainingLabel(.upcoming(minutes: 120)) == "2시간 후")
        #expect(WidgetGlance.remainingLabel(.upcoming(minutes: 20)) == "20분 후")
        #expect(WidgetGlance.remainingLabel(.upcoming(minutes: 0)) == "곧 시작")
        #expect(WidgetGlance.remainingLabel(.ongoing) == "진행 중")
    }

    @Test func clockAndMinutesParse() {
        #expect(WidgetGlance.clock("09:05") == "오전 9:05")
        #expect(WidgetGlance.clock("00:00") == "오전 12:00")
        #expect(WidgetGlance.clock("12:30:00") == "오후 12:30")
        #expect(WidgetGlance.clock("19:30") == "오후 7:30")
        #expect(WidgetGlance.clock("25:00") == nil)
        #expect(WidgetGlance.minutes("bad") == nil)
    }

    @Test func dateHeaderUsesKoreanWeekday() {
        #expect(WidgetGlance.dateHeader("2026-12-03") == "12월 3일 목요일")
        #expect(WidgetGlance.dateHeader("nope") == nil)
    }

    // MARK: - payload 빌더 연동

    @Test func builderNextMilestoneMatchesWidgetRule() throws {
        let anchor = try #require(WidgetGlance.date("2024-02-14"))
        let today = try #require(WidgetGlance.date("2026-12-03"))
        let next = try #require(WidgetPayloadBuilder.nextMilestone(anchor: anchor, today: today))
        #expect(next.label == "3주년")
        #expect(WidgetGlance.iso(next.date) == "2027-02-14")
    }

    @Test func payloadItemStartTimeRoundTripsAndOldPayloadStillDecodes() throws {
        let item = WidgetPayloadItem(id: "a", title: "카페", timeLabel: "오후 02:00", ownerKind: "us", isTask: false, isDone: false, startTime: "14:00", endTime: "16:00")
        let decoded = try JSONDecoder().decode(WidgetPayloadItem.self, from: JSONEncoder().encode(item))
        #expect(decoded == item)

        let legacy = #"{"id":"a","title":"카페","timeLabel":null,"ownerKind":"me","isTask":true,"isDone":false}"#
        let old = try JSONDecoder().decode(WidgetPayloadItem.self, from: Data(legacy.utf8))
        #expect(old.startTime == nil && old.endTime == nil)
    }
}

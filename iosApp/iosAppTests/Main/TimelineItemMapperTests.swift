import Foundation
import Testing
@testable import Linker

/// 날짜 상세 rows → 타임라인 항목 매핑 (#547).
struct TimelineItemMapperTests {

    private let viewer = UUID()
    private let partner = UUID()
    private let couple = UUID()
    private let day = CalendarDate(year: 2026, month: 12, day: 8)

    /// 테스트용 row. `Schedule` 은 디코딩 init 만 있어 JSON 으로 만든다.
    ///
    /// - Parameters:
    ///   - id: row id.
    ///   - type: `task` | `schedule`.
    ///   - title: 제목.
    ///   - owner: 만든 사람 관점 owner_kind.
    ///   - createdBy: 만든 유저. 기본 보는 유저.
    ///   - start: 시작 날짜. 기본 상세 날짜.
    ///   - end: 종료 날짜. 기본 시작 날짜.
    ///   - allDay: 종일 여부.
    ///   - startTime: 시작 시각.
    ///   - endTime: 종료 시각.
    ///   - isDone: 완료 여부.
    ///   - seriesID: 반복 시리즈 id.
    ///   - reminderTime: 알림 시각. nil 이면 키를 뺀다 (DB 기본값 09:00 으로 디코딩).
    ///   - reminderEnabled: 알림 on/off. nil 이면 키를 뺀다 (기본 true 로 디코딩).
    /// - Returns: 스케줄 row.
    private func row(
        id: UUID = UUID(), type: String = "schedule", title: String = "t", owner: String = "me",
        createdBy: UUID? = nil, start: CalendarDate? = nil, end: CalendarDate? = nil, allDay: Bool = false,
        startTime: String? = nil, endTime: String? = nil, isDone: Bool = false, seriesID: UUID? = nil,
        reminderTime: String? = nil, reminderEnabled: Bool? = nil
    ) throws -> Schedule {
        let s = start ?? day
        var json: [String: Any] = [
            "id": id.uuidString, "couple_id": couple.uuidString, "created_by": (createdBy ?? viewer).uuidString,
            "type": type, "owner_kind": owner, "title": title,
            "start_date": s.iso, "end_date": (end ?? s).iso, "all_day": allDay, "is_done": isDone,
        ]
        if let startTime { json["start_time"] = startTime }
        if let endTime { json["end_time"] = endTime }
        if let seriesID { json["series_id"] = seriesID.uuidString }
        if let reminderTime { json["reminder_time"] = reminderTime }
        if let reminderEnabled { json["reminder_enabled"] = reminderEnabled }
        let data = try JSONSerialization.data(withJSONObject: json)
        return try JSONDecoder().decode(Schedule.self, from: data)
    }

    private func map(_ rows: [Schedule]) -> [TimelineItem] {
        TimelineItemMapper.items(rows, date: day, viewerID: viewer)
    }

    @Test func allDayScheduleExcluded() throws {
        let items = map([try row(allDay: true), try row(title: "timed", startTime: "10:00:00", endTime: "11:00:00")])
        #expect(items.map(\.title) == ["timed"])
    }

    @Test func timedScheduleMinutes() throws {
        let item = try #require(map([try row(startTime: "10:30:00", endTime: "12:15:00")]).first)
        #expect(item.kind == .event)
        #expect(item.startMinute == 630)
        #expect(item.endMinute == 735)
    }

    @Test func scheduleWithoutEndTimeHasNilEnd() throws {
        let item = try #require(map([try row(startTime: "10:00:00")]).first)
        #expect(item.endMinute == nil)
    }

    @Test func todoUsesReminderTimeAsPoint() throws {
        let item = try #require(map([try row(type: "task", reminderTime: "14:20:00")]).first)
        #expect(item.kind == .todo)
        #expect(item.startMinute == 860)
        #expect(item.endMinute == nil)
    }

    @Test func todoWithoutUsableReminderExcluded() throws {
        // reminder_time 은 DB 에서 NOT NULL (기본 09:00) 이라 형식이 깨진 값만 「알림 시각 없음」 이 된다.
        let items = map([try row(type: "task", title: "bad", reminderTime: ""), try row(type: "task", title: "ok", reminderTime: "08:00:00")])
        #expect(items.map(\.title) == ["ok"])
    }

    @Test func todoWithoutReminderKeyFallsBackToDefault() throws {
        // 컬럼이 없는 응답 (migration 전) 은 DB 기본값과 같은 09:00 으로 본다.
        let item = try #require(map([try row(type: "task")]).first)
        #expect(item.startMinute == 540)
    }

    @Test func todoWithReminderOffExcluded() throws {
        // 「알림 없음」 할 일은 알림 시각 값이 남아 있어도 타임라인에 올리지 않는다 (#548).
        let rows = [
            try row(type: "task", title: "off", reminderTime: "10:00:00", reminderEnabled: false),
            try row(type: "task", title: "on", reminderTime: "11:00:00", reminderEnabled: true),
        ]
        #expect(map(rows).map(\.title) == ["on"])
    }

    @Test func scheduleReminderOffStillIncluded() throws {
        // 일정의 알림 on/off 는 타임라인 노출과 무관하다.
        let items = map([try row(startTime: "10:00:00", endTime: "11:00:00", reminderEnabled: false)])
        #expect(items.count == 1)
    }

    @Test func todoWithoutReminderEnabledKeyIncluded() throws {
        // 컬럼이 없는 응답 (migration 전) 은 켜짐으로 본다.
        #expect(map([try row(type: "task", reminderTime: "10:00:00")]).count == 1)
    }

    @Test func completedTodoIncluded() throws {
        let items = map([try row(type: "task", isDone: true, reminderTime: "09:00:00")])
        #expect(items.count == 1)
    }

    @Test func ownerMappingMatchesList() throws {
        let rows = [
            try row(title: "mine", owner: "me", startTime: "09:00:00"),
            try row(title: "partnerMe", owner: "me", createdBy: partner, startTime: "09:01:00"),
            try row(title: "partnerPartner", owner: "partner", createdBy: partner, startTime: "09:02:00"),
            try row(title: "minePartner", owner: "partner", startTime: "09:03:00"),
            try row(title: "us", owner: "us", createdBy: partner, startTime: "09:04:00"),
        ]
        let items = map(rows)
        #expect(items.map(\.owner) == [.me, .partner, .me, .partner, .us])
        // 목록 (ScheduleMapping.dayDetail) 과 같은 결과.
        let list = ScheduleMapping.dayDetail(rows, date: day, viewerID: viewer).timedSchedules
        #expect(items.map(\.owner) == list.map { TimelineOwner($0.owner) })
    }

    @Test func recurringOccurrencesHaveUniqueResolvableIDs() throws {
        let series = UUID()
        let a = UUID(), b = UUID()
        let rows = [
            try row(id: a, startTime: "10:00:00", endTime: "11:00:00", seriesID: series),
            try row(id: b, start: day.adding(days: 7), startTime: "10:00:00", endTime: "11:00:00", seriesID: series),
        ]
        let today = map(rows)
        let nextWeek = TimelineItemMapper.items(rows, date: day.adding(days: 7), viewerID: viewer)
        #expect(today.count == 1 && nextWeek.count == 1)
        #expect(today[0].id != nextWeek[0].id)
        #expect(TimelineItemMapper.scheduleID(of: today[0]) == a)
        #expect(TimelineItemMapper.scheduleID(of: nextWeek[0]) == b)
    }

    @Test func eventCrossingMidnightClippedToEndOfDay() throws {
        let item = try #require(map([try row(end: day.adding(days: 1), startTime: "22:00:00", endTime: "02:00:00")]).first)
        #expect(item.startMinute == 1320)
        #expect(item.endMinute == 1440)
    }

    @Test func eventFromPreviousDayStartsAtZero() throws {
        let item = try #require(map([try row(start: day.adding(days: -1), end: day, startTime: "22:00:00", endTime: "02:30:00")]).first)
        #expect(item.startMinute == 0)
        #expect(item.endMinute == 150)
    }

    @Test func multiDayEventMiddleDayCoversWholeDay() throws {
        let item = try #require(map([try row(start: day.adding(days: -1), end: day.adding(days: 1), startTime: "09:00:00", endTime: "18:00:00")]).first)
        #expect(item.startMinute == 0)
        #expect(item.endMinute == 1440)
    }

    @Test func previousDayEventEndingAtMidnightExcluded() throws {
        #expect(map([try row(start: day.adding(days: -1), end: day, startTime: "22:00:00", endTime: "00:00:00")]).isEmpty)
    }

    @Test func rowOutsideDateExcluded() throws {
        #expect(map([try row(start: day.adding(days: 1), startTime: "10:00:00")]).isEmpty)
    }

    @Test func sortedByStartMinuteStable() throws {
        let rows = [
            try row(title: "c", startTime: "15:00:00"),
            try row(type: "task", title: "a", reminderTime: "09:00:00"),
            try row(title: "b", startTime: "09:00:00"),
        ]
        #expect(map(rows).map(\.title) == ["a", "b", "c"])
    }

    @Test func dayDetailCarriesTimelineItems() throws {
        let rows = [try row(allDay: true), try row(startTime: "10:00:00"), try row(type: "task", reminderTime: "08:00:00")]
        let detail = ScheduleMapping.dayDetail(rows, date: day, viewerID: viewer)
        #expect(detail.timelineItems.map(\.kind) == [.todo, .event])
    }
}

/// 날짜 상세 보기 기억 (#547).
struct DayDetailViewModeTests {

    /// 테스트마다 비어 있는 UserDefaults.
    private func freshDefaults() -> UserDefaults {
        let name = "DayDetailViewModeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func defaultsToList() {
        #expect(DayDetailViewModeLocal.load(freshDefaults()) == .list)
    }

    @Test func remembersLastChoice() {
        let defaults = freshDefaults()
        DayDetailViewModeLocal.save(.timeline, defaults)
        #expect(DayDetailViewModeLocal.load(defaults) == .timeline)
        DayDetailViewModeLocal.save(.list, defaults)
        #expect(DayDetailViewModeLocal.load(defaults) == .list)
    }

    @Test func unknownStoredValueFallsBackToList() {
        let defaults = freshDefaults()
        defaults.set("calendar", forKey: DayDetailViewModeLocal.key)
        #expect(DayDetailViewModeLocal.load(defaults) == .list)
    }

    @Test func toggleOrderAndLabels() {
        #expect(DayDetailViewMode.allCases == [.list, .timeline])
        #expect(DayDetailViewMode.allCases.map(\.label) == ["목록", "타임라인"])
    }
}

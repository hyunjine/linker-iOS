import Foundation
import Testing
@testable import Linker

/// 일정 편집 화면 도메인 로직 (#471).
struct ScheduleEditorTests {

    private func draft(start: String?, end: String?, sameDay: Bool = true) -> ScheduleDraft {
        let day = CalendarDate(year: 2026, month: 12, day: 2)
        return ScheduleDraft(startDate: day, endDate: sameDay ? day : day.adding(days: 1), startTime: start, endTime: end)
    }

    @Test func movingStartKeepsDuration() {
        var d = draft(start: "10:00", end: "11:30")
        d.moveStartTime(to: "13:00")
        #expect(d.startTime == "13:00")
        #expect(d.endTime == "14:30")
    }

    @Test func movingStartEarlierAlsoShiftsEnd() {
        var d = draft(start: "10:00", end: "11:00")
        d.moveStartTime(to: "08:15")
        #expect(d.endTime == "09:15")
    }

    @Test func shiftedEndClampsToLastSlotOfDay() {
        var d = draft(start: "10:00", end: "12:00")
        d.moveStartTime(to: "23:00")
        #expect(d.endTime == "23:55")
    }

    @Test func multiDayEventLeavesEndTimeAlone() {
        var d = draft(start: "10:00", end: "09:00", sameDay: false)
        d.moveStartTime(to: "15:00")
        #expect(d.startTime == "15:00")
        #expect(d.endTime == "09:00")
    }

    // MARK: - 시각 피커 바인딩 (#472)

    @Test func hourMinuteRoundTripsThroughDate() throws {
        let day = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 2)))
        let date = try #require(HourMinuteText.date("14:25", on: day))
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        #expect(c.year == 2026 && c.month == 12 && c.day == 2)
        #expect(c.hour == 14 && c.minute == 25)
        #expect(HourMinuteText.string(from: date) == "14:25")
        #expect(HourMinuteText.string(from: try #require(HourMinuteText.date("00:05", on: day))) == "00:05")
    }

    @Test func hourMinuteDateRejectsInvalidText() {
        #expect(HourMinuteText.date(nil) == nil)
        #expect(HourMinuteText.date("") == nil)
        #expect(HourMinuteText.date("24:00") == nil)
        #expect(HourMinuteText.date("ab:cd") == nil)
    }

    @Test func fillMissingTimesFillsEmptyTimedSchedule() throws {
        var d = draft(start: nil, end: nil)
        d.fillMissingTimes()
        let start = try #require(d.startTime)
        let end = try #require(d.endTime)
        let startMinutes = try #require(HourMinuteText.minutes(start))
        #expect(startMinutes % 5 == 0)
        #expect(HourMinuteText.minutes(end) == min(startMinutes + 60, HourMinuteText.lastSlotOfDay))
    }

    @Test func fillMissingTimesKeepsExistingAndSkipsAllDay() {
        var timed = draft(start: "10:00", end: nil)
        timed.fillMissingTimes()
        #expect(timed.startTime == "10:00")
        #expect(timed.endTime == "11:00")

        var allDay = draft(start: nil, end: nil)
        allDay.allDay = true
        allDay.fillMissingTimes()
        #expect(allDay.startTime == nil)
        #expect(allDay.endTime == nil)
    }

    @Test func repeatEndDefaultsPerKind() {
        let anchor = CalendarDate(year: 2026, month: 1, day: 31)
        #expect(RepeatKind.none.defaultEndDate(from: anchor) == anchor)
        #expect(RepeatKind.daily.defaultEndDate(from: anchor) == CalendarDate(year: 2026, month: 2, day: 28))
        #expect(RepeatKind.weekly.defaultEndDate(from: anchor) == CalendarDate(year: 2026, month: 4, day: 30))
        #expect(RepeatKind.monthly.defaultEndDate(from: anchor) == CalendarDate(year: 2027, month: 1, day: 31))
        #expect(RepeatKind.yearly.defaultEndDate(from: anchor) == CalendarDate(year: 2031, month: 1, day: 31))
    }

    @Test func weeklyDefaultExpandsToSeveralOccurrences() throws {
        let anchor = CalendarDate(year: 2026, month: 12, day: 2)
        var d = ScheduleDraft(startDate: anchor, endDate: anchor)
        d.repeat = .weekly([anchor.weekday])
        d.repeatEndDate = RepeatKind.weekly.defaultEndDate(from: anchor)
        // 2026-12-02 (수) ~ 2027-03-02 (화): 수요일 13번.
        #expect(try SchedulesRepository.expandOccurrences(d).count == 13)
    }

    // MARK: - 반복 · 알림 메뉴 피커 (#504)

    @Test func newScheduleRemindsAtStartTimeByDefault() {
        let day = CalendarDate(year: 2026, month: 12, day: 2)
        let d = ScheduleDraft(startDate: day, endDate: day)
        #expect(d.reminderMinutesBefore == 0)
        #expect(ReminderOffset.default == .atTime)
        #expect(d.reminderEnabled)
        #expect(d.reminderOffset.label == "정각")
    }

    @Test func savedReminderOffsetIsKept() {
        #expect(ReminderOffset.from(enabled: true, minutes: 5) == .fiveMinutes)
        #expect(ReminderOffset.from(enabled: true, minutes: 60).label == "1시간 전")
        // 모르는 값은 기본값 (정각) 으로 보인다.
        #expect(ReminderOffset.from(enabled: true, minutes: 7) == .atTime)
    }

    // MARK: - 알림 없음 (#504)

    @Test func noReminderIsFirstMenuOption() {
        #expect(ReminderOffset.allCases.first == ReminderOffset.none)
        #expect(ReminderOffset.none.label == "알림 없음")
        #expect(ReminderOffset.none.minutesBefore == nil)
    }

    @Test func disabledMapsToNoneRegardlessOfMinutes() {
        for minutes in [0, 5, 10, 60, 7] {
            #expect(ReminderOffset.from(enabled: false, minutes: minutes) == ReminderOffset.none)
        }
        // 켜진 항목은 (enabled, minutes) 로 왕복한다.
        for offset in ReminderOffset.allCases where offset != .none {
            #expect(ReminderOffset.from(enabled: true, minutes: offset.minutesBefore!) == offset)
        }
    }

    @Test func selectingNoneDisablesAndKeepsMinutes() {
        var d = draft(start: "10:00", end: "11:00")
        d.selectReminder(.tenMinutes)
        #expect(d.reminderEnabled && d.reminderMinutesBefore == 10)
        d.selectReminder(.none)
        #expect(!d.reminderEnabled)
        #expect(d.reminderMinutesBefore == 10)  // 분 값은 남긴다 (1.x 앱 · NOT NULL)
        #expect(d.reminderOffset == ReminderOffset.none)
        d.selectReminder(.oneHour)
        #expect(d.reminderEnabled && d.reminderMinutesBefore == 60)
        #expect(d.reminderOffset == .oneHour)
    }

    @Test func reminderEnabledDecodesAndDefaultsToTrue() throws {
        let base = #"""
        {"id":"00000000-0000-0000-0000-000000000001","couple_id":"00000000-0000-0000-0000-000000000002",
         "created_by":"00000000-0000-0000-0000-000000000003","type":"schedule","owner_kind":"me","title":"t",
         "start_date":"2026-12-02","end_date":"2026-12-02","all_day":false,"start_time":"10:00:00",
         "end_time":"11:00:00","is_done":false,"reminder_minutes_before":10
        """#
        let missing = try JSONDecoder().decode(Schedule.self, from: Data((base + "}").utf8))
        #expect(missing.reminderEnabled)  // migration 전 응답
        let off = try JSONDecoder().decode(Schedule.self, from: Data((base + #","reminder_enabled":false}"#).utf8))
        #expect(!off.reminderEnabled)
        #expect(ReminderOffset.from(enabled: off.reminderEnabled, minutes: off.reminderMinutesBefore) == ReminderOffset.none)
    }

    /// 인코딩 결과 JSON 을 딕셔너리로.
    ///
    /// - Parameter value: 인코딩할 값.
    /// - Returns: 최상위 JSON 객체.
    private func jsonObject(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func insertSendsReminderEnabledOnlyWhenOff() throws {
        var d = draft(start: "10:00", end: "11:00")
        d.selectReminder(.fiveMinutes)
        var body = try jsonObject(ScheduleInsert(draft: d, coupleID: UUID(), createdBy: UUID(), seriesID: nil))
        #expect(!body.keys.contains("reminder_enabled"))  // DB 기본값 true
        #expect(body["reminder_minutes_before"] as? Int == 5)
        d.selectReminder(.none)
        body = try jsonObject(ScheduleInsert(draft: d, coupleID: UUID(), createdBy: UUID(), seriesID: nil))
        #expect(body["reminder_enabled"] as? Bool == false)
        #expect(body["reminder_minutes_before"] as? Int == 5)
    }

    @Test func updateSendsReminderEnabledWhenOffOrTurningBackOn() throws {
        var d = draft(start: "10:00", end: "11:00")
        for scope in [SchedulePatch.Scope.full, .detach, .metadata] {
            // 켜짐 → 켜짐: 키 생략.
            d.loadedReminderEnabled = true
            d.selectReminder(.tenMinutes)
            #expect(!(try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: scope))).keys.contains("reminder_enabled"))
            // 켜짐 → 알림 없음: false.
            d.selectReminder(.none)
            #expect(try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: scope))["reminder_enabled"] as? Bool == false)
            // 알림 없음 → 켜짐: true 를 명시해야 다시 켜진다.
            d.loadedReminderEnabled = false
            d.selectReminder(.atTime)
            let body = try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: scope))
            #expect(body["reminder_enabled"] as? Bool == true)
            #expect(body["reminder_minutes_before"] as? Int == 0)
        }
    }

    // MARK: - 할 일 알림 토글 (#562 · #578)

    /// 할 일 draft.
    ///
    /// - Parameter reminderTime: 알림 시각 `"HH:mm"`.
    /// - Returns: 할 일 유형 draft.
    private func taskDraft(reminderTime: String = "09:00") -> ScheduleDraft {
        let day = CalendarDate(year: 2026, month: 12, day: 2)
        var d = ScheduleDraft(startDate: day, endDate: day, type: .task, allDay: false, startTime: nil, endTime: nil)
        d.reminderTime = reminderTime
        return d
    }

    @Test func newTaskReminderToggleDefaultsOnAt0900() {
        let day = CalendarDate(year: 2026, month: 12, day: 2)
        let d = ScheduleDraft(startDate: day, endDate: day, type: .task, allDay: false, startTime: nil, endTime: nil)
        #expect(d.reminderEnabled)
        #expect(d.loadedReminderEnabled)
        #expect(d.reminderTime == "09:00")
        #expect(d.reminderEnabledForDB == nil)  // 신규 · 켜짐은 키 생략 (DB 기본값 true)
    }

    @Test func togglingTaskReminderOffKeepsReminderTime() {
        var d = taskDraft(reminderTime: "21:30")
        d.reminderEnabled = false
        #expect(d.reminderTime == "21:30")  // 다시 켜면 이전 시각 그대로
        d.reminderEnabled = true
        #expect(d.reminderTime == "21:30")
    }

    @Test func taskInsertSendsReminderEnabledOnlyWhenOff() throws {
        var d = taskDraft(reminderTime: "08:00")
        var body = try jsonObject(ScheduleInsert(draft: d, coupleID: UUID(), createdBy: UUID(), seriesID: nil))
        #expect(!body.keys.contains("reminder_enabled"))  // DB 기본값 true
        #expect(body["type"] as? String == "task")
        d.reminderEnabled = false
        body = try jsonObject(ScheduleInsert(draft: d, coupleID: UUID(), createdBy: UUID(), seriesID: nil))
        #expect(body["reminder_enabled"] as? Bool == false)
        #expect(body["reminder_time"] as? String == "08:00:00")
    }

    @Test func taskUpdateSendsReminderEnabledWhenOffOrTurningBackOn() throws {
        var d = taskDraft()
        // 켜짐 → 켜짐: 키 생략.
        #expect(!(try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: .full))).keys.contains("reminder_enabled"))
        // 켜짐 → 끔: false.
        d.reminderEnabled = false
        #expect(try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: .full))["reminder_enabled"] as? Bool == false)
        // 끔 → 끔: false 유지 (불러온 값이 false 면 계속 보낸다).
        d.loadedReminderEnabled = false
        #expect(try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: .full))["reminder_enabled"] as? Bool == false)
        // 끔 → 켜짐: true 를 명시해야 다시 켜진다. 시각도 함께 실린다.
        d.reminderTime = "07:15"
        d.reminderEnabled = true
        let body = try jsonObject(SchedulePatch(draft: d, ownerKind: "me", scope: .full))
        #expect(body["reminder_enabled"] as? Bool == true)
        #expect(body["reminder_time"] as? String == "07:15:00")
    }

    @Test func selectingRepeatFillsDefaultEndAndNoneClearsIt() {
        let anchor = CalendarDate(year: 2026, month: 12, day: 2)
        var d = ScheduleDraft(startDate: anchor, endDate: anchor)
        d.selectRepeat(.weekly, keepsEndDate: false)
        #expect(d.repeat == .weekly([anchor.weekday]))
        #expect(d.repeatEndDate == anchor.adding(months: 3))
        d.selectRepeat(.daily, keepsEndDate: false)
        #expect(d.repeatEndDate == anchor.adding(months: 1))
        d.selectRepeat(.none, keepsEndDate: false)
        #expect(d.repeat == .none)
        #expect(d.repeatEndDate == nil)
    }

    @Test func chosenRepeatEndSurvivesKindChange() {
        let anchor = CalendarDate(year: 2026, month: 12, day: 2)
        var d = ScheduleDraft(startDate: anchor, endDate: anchor)
        d.selectRepeat(.weekly, keepsEndDate: false)
        let chosen = CalendarDate(year: 2027, month: 6, day: 30)
        d.repeatEndDate = chosen
        d.selectRepeat(.monthly, keepsEndDate: true)
        #expect(d.repeat == .monthly(day: 2))
        #expect(d.repeatEndDate == chosen)
    }

    @Test func movingStartDateReanchorsDefaultRule() {
        let anchor = CalendarDate(year: 2026, month: 12, day: 2)
        let moved = CalendarDate(year: 2026, month: 12, day: 20)
        var d = ScheduleDraft(startDate: anchor, endDate: anchor)
        d.selectRepeat(.monthly, keepsEndDate: false)
        d.moveStartDate(to: moved, keepsRepeatEndDate: false)
        #expect(d.endDate == moved)
        #expect(d.repeat == .monthly(day: 20))
        #expect(d.repeatEndDate == moved.adding(years: 1))
    }

    @Test func movingStartDateKeepsCustomRuleAndClampsChosenEnd() {
        let anchor = CalendarDate(year: 2026, month: 12, day: 2)
        var d = ScheduleDraft(startDate: anchor, endDate: anchor)
        d.repeat = .weekly([.monday, .wednesday])
        d.repeatEndDate = CalendarDate(year: 2026, month: 12, day: 10)
        let moved = CalendarDate(year: 2026, month: 12, day: 15)
        d.moveStartDate(to: moved, keepsRepeatEndDate: true)
        #expect(d.repeat == .weekly([.monday, .wednesday]))
        #expect(d.repeatEndDate == moved)
    }
}

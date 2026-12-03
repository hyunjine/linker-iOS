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
        #expect(ReminderOffset.from(minutes: d.reminderMinutesBefore).label == "정각")
    }

    @Test func savedReminderOffsetIsKept() {
        #expect(ReminderOffset.from(minutes: 5) == .fiveMinutes)
        #expect(ReminderOffset.from(minutes: 60).label == "1시간 전")
        // 모르는 값은 기본값 (정각) 으로 보인다.
        #expect(ReminderOffset.from(minutes: 7) == .atTime)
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

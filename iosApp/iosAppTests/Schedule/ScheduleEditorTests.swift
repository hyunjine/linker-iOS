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
}

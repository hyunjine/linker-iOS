import Testing
@testable import Linker

/// 날짜 상세 시트 추가 chip 규칙 (#518). 사진은 사진첩에서만 올리므로 chip 은 할 일 · 일정 두 개다.
struct DayAddActionTests {

    @Test func chipsAreTaskThenSchedule() {
        #expect(DayAddAction.allCases == [.task, .schedule])
    }

    @Test func chipLabels() {
        #expect(DayAddAction.allCases.map(\.label) == ["할 일", "일정"])
    }

    @Test func chipOpensMatchingEditorTab() {
        #expect(DayAddAction.task.entryType == .task)
        #expect(DayAddAction.schedule.entryType == .schedule)
    }
}

import Testing
@testable import Linker

/// Kotlin `RemoteWorkSubjectTest.kt` 이식.
struct RemoteWorkSubjectTests {

    @Test func parsesStandardFormat() {
        #expect(RemoteWorkSubject.parse("재택(현진) 09:00-18:00") == .init(name: "현진", startTime: "09:00", endTime: "18:00"))
    }

    @Test func parsesLooseSpacingSingleDigitHourAndTilde() {
        #expect(
            RemoteWorkSubject.parse("  재택 ( 현진 ) 9:30 ~ 18:30 (오후 반차)")
                == .init(name: "현진", startTime: "09:30", endTime: "18:30")
        )
    }

    @Test func parsesEnDashSeparator() {
        #expect(RemoteWorkSubject.parse("재택(현진) 10:00–19:00") == .init(name: "현진", startTime: "10:00", endTime: "19:00"))
    }

    @Test func ignoresOtherEvents() {
        #expect(RemoteWorkSubject.parse("주간회의") == nil)
        #expect(RemoteWorkSubject.parse("재택 근무") == nil)
        #expect(RemoteWorkSubject.parse("출장(현진) 09:00-18:00") == nil)
        #expect(RemoteWorkSubject.parse("메모 재택(현진) 09:00-18:00") == nil)  // 제목 맨 앞이어야 한다
        #expect(RemoteWorkSubject.parse(nil) == nil)
    }

    @Test func rejectsOutOfRangeTime() {
        #expect(RemoteWorkSubject.parse("재택(현진) 25:00-18:00") == nil)
        #expect(RemoteWorkSubject.parse("재택(현진) 09:00-18:60") == nil)
        #expect(RemoteWorkSubject.parse("재택(현진) 09:00-24:30") == nil)
        #expect(RemoteWorkSubject.parse("재택(현진) 09:00-24:00")?.endTime == "24:00")
    }

    @Test func withTimesKeepsOriginalStyle() {
        #expect(RemoteWorkSubject.withTimes("재택(양현진) 08:30 ~ 17:30", startTime: "09:00", endTime: "18:00") == "재택(양현진) 09:00 ~ 18:00")
        #expect(
            RemoteWorkSubject.withTimes("재택(김다혜) 7:30-16:30 (오후 외근)", startTime: "08:00", endTime: "17:00")
                == "재택(김다혜) 08:00-17:00 (오후 외근)"
        )
        #expect(RemoteWorkSubject.withTimes("주간회의", startTime: "09:00", endTime: "18:00") == "주간회의")
    }

    @Test func sameNameIgnoresWhitespaceOnly() {
        #expect(RemoteWorkSubject.sameName("양 현진", "양현진"))
        #expect(!RemoteWorkSubject.sameName("김현진", "양현진"))
        #expect(!RemoteWorkSubject.sameName("현진", "양현진"))
    }
}

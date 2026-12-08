import Foundation
import Testing
@testable import Linker

/// 시트를 잠시 내리고 화면을 쌓았다가, 돌아오면 다시 띄우는 규칙 (#563).
@MainActor
struct AppRouterSheetTests {

    private let date = CalendarDate(year: 2026, month: 12, day: 8).date
    private var daySheet: AppSheet { .dayDetail(date: date) }

    private func routerShowingDay() -> AppRouter {
        let router = AppRouter()
        router.present(daySheet)
        return router
    }

    @Test func pushOverSheetHidesSheetAndPushes() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule(scheduleID: UUID()))
        #expect(router.sheet == nil)
        #expect(router.path.count == 1)
        #expect(router.suspendedSheet == SuspendedSheet(sheet: daySheet, depth: 0))
    }

    @Test func popRestoresSheet() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        router.pop()
        #expect(router.sheet == daySheet)
        #expect(router.suspendedSheet == nil)
    }

    /// 뒤로 버튼 · 스와이프는 NavigationStack 바인딩으로 path 를 직접 줄인다.
    @Test func bindingPopRestoresSheet() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        router.path = []
        #expect(router.sheet == daySheet)
    }

    @Test func deeperPushKeepsSheetHiddenUntilBack() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        router.push(.search)
        router.pop()
        #expect(router.sheet == nil)
        router.pop()
        #expect(router.sheet == daySheet)
    }

    @Test func restoresOnlyOnce() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        router.pop()
        router.dismissSheet() // 사용자가 쓸어 닫음
        router.push(.search)
        router.pop()
        #expect(router.sheet == nil)
    }

    @Test func pushOverSheetWithoutSheetIsPlainPush() {
        let router = AppRouter()
        router.pushOverSheet(.search)
        router.pop()
        #expect(router.sheet == nil)
        #expect(router.suspendedSheet == nil)
    }

    @Test func dismissSheetDropsSuspendedSheet() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        router.dismissSheet()
        router.popToRoot()
        #expect(router.sheet == nil)
    }

    @Test func presentReplacesSuspendedSheet() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        let other = AppSheet.dayDetail(date: CalendarDate(year: 2026, month: 12, day: 9).date)
        router.present(other)
        router.popToRoot()
        #expect(router.sheet == other)
        #expect(router.suspendedSheet == nil)
    }

    @Test func enterPhaseDropsSuspendedSheet() {
        let router = routerShowingDay()
        router.pushOverSheet(.createSchedule())
        router.enter(.authGate)
        #expect(router.sheet == nil)
        #expect(router.suspendedSheet == nil)
    }
}

/// 날짜 상세 시트 모습 보관 (#563).
@MainActor
struct DayDetailSnapshotStoreTests {

    private let day = CalendarDate(year: 2026, month: 12, day: 8)

    private func snapshot(_ date: CalendarDate) -> DayDetailSnapshot {
        DayDetailSnapshot(date: date, detail: DayDetail(date: date), listOffset: 120, timelineOffset: 540)
    }

    @Test func takeReturnsSavedSnapshotOnce() {
        let store = DayDetailSnapshotStore()
        store.save(snapshot(day))
        #expect(store.take(for: day) == snapshot(day))
        #expect(store.take(for: day) == nil)
    }

    @Test func takeIgnoresOtherDateAndClears() {
        let store = DayDetailSnapshotStore()
        store.save(snapshot(day))
        #expect(store.take(for: CalendarDate(year: 2026, month: 12, day: 9)) == nil)
        #expect(store.take(for: day) == nil)
    }

    @Test func saveReplacesPrevious() {
        let store = DayDetailSnapshotStore()
        let other = CalendarDate(year: 2026, month: 12, day: 9)
        store.save(snapshot(day))
        store.save(snapshot(other))
        #expect(store.take(for: other) == snapshot(other))
    }
}

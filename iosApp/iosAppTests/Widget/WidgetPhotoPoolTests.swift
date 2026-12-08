import Foundation
import Testing
@testable import Linker

/// 디데이 홈 위젯 사진 풀 고르기 · 정리 · 시간별 교체 (#339).
struct WidgetPhotoPoolTests {

    private let couple = "c1"
    private let today = "2026-12-08"

    private func manifest(_ ids: [String], couple: String = "c1", on day: String = "2026-12-08") -> WidgetPhotoManifest {
        WidgetPhotoManifest(coupleID: couple, selectedOn: day, photos: ids.map { .init(id: $0, fileName: "\($0).jpg") })
    }

    // MARK: plan

    @Test func emptyPoolPicksUpToLimit() {
        let available = (1...15).map { "p\($0)" }
        let plan = WidgetPhotoPool.plan(current: nil, available: available, coupleID: couple, today: today, limit: 10, shuffle: { $0 })
        #expect(plan.keep.isEmpty)
        #expect(plan.add == Array(available.prefix(10)))
        #expect(plan.remove.isEmpty)
    }

    @Test func fewerPhotosThanLimitTakesAll() {
        let plan = WidgetPhotoPool.plan(current: nil, available: ["a", "b"], coupleID: couple, today: today, limit: 10, shuffle: { $0 })
        #expect(plan.add == ["a", "b"])
    }

    @Test func deletedPhotosArePruned() {
        let plan = WidgetPhotoPool.plan(
            current: manifest(["a", "b", "c"]),
            available: ["a", "c"],
            coupleID: couple, today: today, limit: 10, shuffle: { $0 }
        )
        #expect(plan.keep == ["a", "c"])
        #expect(plan.remove == ["b"])
        #expect(plan.add.isEmpty)
    }

    @Test func sameDayKeepsPoolAndTopsUpWithNewPhotos() {
        let plan = WidgetPhotoPool.plan(
            current: manifest(["a", "b"]),
            available: ["new", "a", "b"],
            coupleID: couple, today: today, limit: 3, shuffle: { $0 }
        )
        #expect(plan.keep == ["a", "b"])
        #expect(plan.add == ["new"])
        #expect(plan.remove.isEmpty)
    }

    @Test func fullPoolSameDayDoesNotChurn() {
        let plan = WidgetPhotoPool.plan(
            current: manifest(["a", "b"]),
            available: ["a", "b", "c", "d"],
            coupleID: couple, today: today, limit: 2, shuffle: { $0.reversed() }
        )
        #expect(plan.keep == ["a", "b"])
        #expect(plan.add.isEmpty)
        #expect(plan.remove.isEmpty)
    }

    @Test func newDayReshufflesAndReusesDownloadedFiles() {
        let plan = WidgetPhotoPool.plan(
            current: manifest(["a", "b"], on: "2026-12-07"),
            available: ["a", "b", "c", "d"],
            coupleID: couple, today: today, limit: 2, shuffle: { _ in ["d", "a", "c", "b"] }
        )
        #expect(plan.keep == ["a"])
        #expect(plan.add == ["d"])
        #expect(plan.remove == ["b"])
    }

    @Test func coupleChangeDropsWholePool() {
        let plan = WidgetPhotoPool.plan(
            current: manifest(["a", "b"], couple: "other"),
            available: ["a", "x"],
            coupleID: couple, today: today, limit: 10, shuffle: { $0 }
        )
        #expect(plan.keep.isEmpty)
        #expect(Set(plan.remove) == ["a", "b"])
        #expect(plan.add == ["a", "x"])
    }

    @Test func emptyAlbumRemovesEverything() {
        let plan = WidgetPhotoPool.plan(current: manifest(["a"]), available: [], coupleID: couple, today: today, shuffle: { $0 })
        #expect(plan.keep.isEmpty && plan.add.isEmpty)
        #expect(plan.remove == ["a"])
    }

    // MARK: schedule

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        return c
    }

    private func date(_ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: hour, minute: minute))!
    }

    @Test func scheduleIsHourlyUntilEnd() {
        let slots = WidgetPhotoPool.schedule(photoIDs: ["a", "b", "c"], now: date(21, 30), end: date(24), calendar: calendar)
        #expect(slots.map(\.date) == [date(21, 30), date(22), date(23)])
    }

    @Test func consecutiveSlotsRotateThroughPool() {
        let ids = ["a", "b", "c", "d"]
        let slots = WidgetPhotoPool.schedule(photoIDs: ids, now: date(0), end: date(24), calendar: calendar)
        #expect(slots.count == 24)
        // 풀 크기만큼 연속 슬롯은 모두 다른 사진 (한 바퀴).
        #expect(Set(slots.prefix(4).map(\.photoID)) == Set(ids))
        #expect(slots[0].photoID == slots[4].photoID)
    }

    @Test func scheduleIsStableWithinSameHour() {
        let ids = ["a", "b", "c", "d", "e"]
        let early = WidgetPhotoPool.schedule(photoIDs: ids, now: date(14, 5), end: date(24), calendar: calendar)
        let late = WidgetPhotoPool.schedule(photoIDs: ids.reversed(), now: date(14, 55), end: date(24), calendar: calendar)
        // 앱이 timeline 을 다시 읽혀도 (manifest 순서가 달라도) 같은 시간대엔 같은 사진.
        #expect(early.first?.photoID == late.first?.photoID)
        #expect(early.map(\.photoID) == late.map(\.photoID))
    }

    @Test func singlePhotoAndEmptyPool() {
        #expect(WidgetPhotoPool.schedule(photoIDs: [], now: date(10), end: date(24), calendar: calendar).isEmpty)
        let one = WidgetPhotoPool.schedule(photoIDs: ["a"], now: date(10), end: date(12), calendar: calendar)
        #expect(one.map(\.photoID) == ["a", "a"])
    }

    @Test func seededShuffleIsDeterministicPermutation() {
        let items = Array(0..<20)
        let a = WidgetPhotoPool.seededShuffle(items, seed: 20261208)
        let b = WidgetPhotoPool.seededShuffle(items, seed: 20261208)
        #expect(a == b)
        #expect(a.sorted() == items)
        #expect(a != WidgetPhotoPool.seededShuffle(items, seed: 20261209))
    }
}

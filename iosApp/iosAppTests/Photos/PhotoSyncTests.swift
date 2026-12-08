import Foundation
import Testing
@testable import Linker

/// 파트너 삭제 반영 (#540) — 겹친 조회 게이트 · 재구독 감지 · 전체 보기 선택 유지.
struct PhotoSyncTests {

    // MARK: - LatestRequestGate

    @Test func onlyLatestTicketIsAccepted() {
        var gate = LatestRequestGate()
        let first = gate.begin()
        let second = gate.begin()
        // 먼저 시작한 조회가 늦게 끝나도 반영하지 않는다.
        #expect(!gate.isLatest(first))
        #expect(gate.isLatest(second))
    }

    @Test func singleTicketIsLatest() {
        var gate = LatestRequestGate()
        let ticket = gate.begin()
        #expect(gate.isLatest(ticket))
    }

    // MARK: - RealtimeRejoinTracker

    /// 상태 열을 차례로 넣고 각 단계의 결과를 모은다.
    private func feed(_ statuses: [Bool]) -> [Bool] {
        var tracker = RealtimeRejoinTracker()
        return statuses.map { tracker.observe(subscribed: $0) }
    }

    @Test func firstSubscribeDoesNotTriggerRefetch() {
        // subscribing → subscribed → (같은 상태 재방출)
        #expect(feed([false, true, true]) == [false, false, false])
    }

    @Test func resubscribeAfterDropTriggersRefetchOnce() {
        // subscribed → 소켓 끊김 → subscribing → subscribed → subscribed → 또 끊김 → subscribed
        #expect(feed([true, false, false, true, true, false, true]) == [false, false, false, true, false, false, true])
    }

    // MARK: - PhotoSelection

    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()

    @Test func keepsSelectionWhenStillPresent() {
        #expect(PhotoSelection.afterRefresh(previous: [a, b, c], current: [a, c], selection: c) == c)
    }

    @Test func movesToNextRemainingWhenSelectionDeleted() {
        #expect(PhotoSelection.afterRefresh(previous: [a, b, c, d], current: [a, d], selection: b) == d)
    }

    @Test func movesToPreviousWhenNothingAfter() {
        #expect(PhotoSelection.afterRefresh(previous: [a, b, c], current: [a], selection: c) == a)
    }

    @Test func fallsBackToFirstWhenSelectionUnknown() {
        #expect(PhotoSelection.afterRefresh(previous: [], current: [d, a], selection: b) == d)
    }

    @Test func nilWhenEverythingDeleted() {
        #expect(PhotoSelection.afterRefresh(previous: [a, b], current: [], selection: a) == nil)
    }
}

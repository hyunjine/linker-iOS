import CoreGraphics
import Testing
@testable import Linker

/// 위로 끌어 올려 오늘로 이동하는 제스처의 문턱 · 이동 방식 규칙 (#617).
struct PullUpToTodayTests {
    private let threshold = PullUpGesture.threshold

    private func dragging(_ distances: CGFloat...) -> PullUpGesture {
        var gesture = PullUpGesture()
        gesture.begin()
        distances.forEach { gesture.update(distance: $0) }
        return gesture
    }

    @Test func releasingPastThresholdTriggers() {
        var gesture = dragging(20, threshold)
        #expect(gesture.isArmed)
        let moves = gesture.end(distance: threshold)
        #expect(moves)
        #expect(!gesture.isDragging)
    }

    @Test func releasingBeforeThresholdCancels() {
        var gesture = dragging(20, threshold - 1)
        #expect(!gesture.isArmed)
        let moves = gesture.end(distance: threshold - 1)
        #expect(!moves)
    }

    @Test func pullingBackDownCancels() {
        var gesture = dragging(threshold + 30, 10)
        #expect(!gesture.isArmed)
        let moves = gesture.end(distance: 10)
        #expect(!moves)
    }

    @Test func smallJitterKeepsArmed() {
        #expect(dragging(threshold, threshold - PullUpGesture.cancelSlack).isArmed)
        #expect(!dragging(threshold, threshold - PullUpGesture.cancelSlack - 1).isArmed)
    }

    @Test func pullingDownNeverTriggers() {
        var gesture = dragging(-threshold * 2)
        #expect(!gesture.isArmed)
        let moves = gesture.end(distance: -threshold * 2)
        #expect(!moves)
    }

    @Test func movementWithoutFingerIsIgnored() {
        var gesture = PullUpGesture()
        gesture.update(distance: threshold * 2)
        #expect(!gesture.isArmed)
        let moves = gesture.end(distance: threshold * 2)
        #expect(!moves)
    }

    @Test func staysArmedUntilBackAtRest() {
        var gesture = dragging(threshold)
        _ = gesture.end(distance: threshold)
        gesture.update(distance: 10)
        #expect(gesture.isArmed)
        gesture.update(distance: 0)
        #expect(!gesture.isArmed)
    }

    @Test func nextDragStartsDisarmed() {
        var gesture = dragging(threshold)
        _ = gesture.end(distance: threshold)
        gesture.begin()
        #expect(!gesture.isArmed)
    }

    @Test func progressIsClamped() {
        #expect(PullUpGesture.progress(distance: -10) == 0)
        #expect(PullUpGesture.progress(distance: threshold / 2) == 0.5)
        #expect(PullUpGesture.progress(distance: threshold * 3) == 1)
    }

    @Test func transitionByMonthDistance() {
        #expect(TodayTransition(months: 0, reduceMotion: false) == .highlight)
        #expect(TodayTransition(months: -3, reduceMotion: false) == .slide)
        #expect(TodayTransition(months: 4, reduceMotion: false) == .fade)
        #expect(TodayTransition(months: -1200, reduceMotion: false) == .fade)
    }

    @Test func reduceMotionNeverSlides() {
        #expect(TodayTransition(months: 0, reduceMotion: true) == .highlight)
        #expect(TodayTransition(months: 1, reduceMotion: true) == .fade)
    }
}

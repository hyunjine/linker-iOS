import Foundation

/// realtime 채널 상태 변화를 보고 "구독이 끊겼다가 다시 붙었다" 를 알아낸다.
///
/// 소켓이 끊긴 동안 (백그라운드 · 네트워크 전환 · 토큰 만료) 일어난 변경은 다시 붙어도 재전송되지 않는다.
/// 재구독 시점에 한 번 다시 조회해 그 틈을 메우려고 쓴다 (#540). 처음 구독은 화면이 이미 조회하므로 알리지 않는다.
struct RealtimeRejoinTracker {
    /// 한 번이라도 구독 완료를 본 적이 있는지.
    private var subscribedOnce = false
    /// 구독 완료 뒤 구독이 아닌 상태로 내려간 적이 있는지.
    private var lostSinceSubscribed = false

    /// 상태 하나를 반영한다.
    ///
    /// - Parameter subscribed: 이번 상태가 구독 완료 (`.subscribed`) 인지.
    /// - Returns: true 면 끊겼다가 다시 구독된 것 — 놓친 변경을 다시 불러와야 한다.
    mutating func observe(subscribed: Bool) -> Bool {
        guard subscribed else {
            if subscribedOnce { lostSinceSubscribed = true }
            return false
        }
        let rejoined = subscribedOnce && lostSinceSubscribed
        subscribedOnce = true
        lostSinceSubscribed = false
        return rejoined
    }
}

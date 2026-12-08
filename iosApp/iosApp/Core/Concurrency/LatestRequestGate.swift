import Foundation

/// 같은 조회가 겹쳐 돌 때 **가장 나중에 시작한 요청의 결과만** 반영하게 하는 게이트.
///
/// realtime 이벤트가 연달아 오면 (예: 파트너가 사진 여러 장을 지움) 조회가 겹쳐 돌고, 응답 순서는 시작 순서와 다를 수
/// 있다. 먼저 시작해 늦게 끝난 조회가 최신 결과를 덮어쓰면 이미 지워진 row 가 화면에 되살아난다 (#540).
/// ``begin()`` 으로 받은 표를 결과를 반영하기 직전에 ``isLatest(_:)`` 로 확인해 오래된 결과를 버린다.
struct LatestRequestGate {
    /// 요청 표. 시작 순서대로 커진다.
    struct Ticket: Equatable {
        fileprivate let value: Int
    }

    /// 마지막으로 발급한 표.
    private var latest = 0

    /// 새 요청을 시작하고 표를 받는다. 이전에 받은 표는 모두 오래된 것이 된다.
    ///
    /// - Returns: 이번 요청의 표.
    mutating func begin() -> Ticket {
        latest += 1
        return Ticket(value: latest)
    }

    /// 이 표가 가장 최근에 시작한 요청의 것인지.
    ///
    /// - Parameter ticket: ``begin()`` 으로 받은 표.
    /// - Returns: true 면 결과를 반영해도 된다.
    func isLatest(_ ticket: Ticket) -> Bool {
        ticket.value == latest
    }
}

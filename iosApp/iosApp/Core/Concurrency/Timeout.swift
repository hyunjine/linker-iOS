import Foundation

/// [operation] 을 최대 [duration] 동안 실행한다. 시간 안에 끝나면 결과, 넘기면 nil 을 돌려주고 작업을 취소한다.
///
/// [operation] 은 취소에 협조해야 한다 (`Task.sleep` · URLSession 요청 등은 기본으로 협조).
/// 결과 타입이 Optional 이면 "시간 초과" 와 "결과가 nil" 을 구분할 수 없으니 `Result` 등으로 감싸 넘긴다.
///
/// - Parameters:
///   - duration: 최대 대기 시간.
///   - operation: 실행할 작업.
/// - Returns: 작업 결과. 시간 초과면 nil.
func withTimeout<T: Sendable>(
    _ duration: Duration,
    operation: @escaping @Sendable () async -> T
) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try? await Task.sleep(for: duration)
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

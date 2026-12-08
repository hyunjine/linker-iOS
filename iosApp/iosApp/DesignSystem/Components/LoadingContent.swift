import SwiftUI

/// 조회 중 최소 표시 시간 (#406). 응답이 빨라도 로딩 표시가 깜빡이듯 사라지지 않게 한다.
let minLoadingDuration: Duration = .milliseconds(800)

/// 조회 중 화면 — 영역 가운데 기본 원형 ``ProgressView`` (#490).
///
/// 부모가 준 영역을 가득 채우고 그 가운데에 스피너를 둔다. ``LoadFailedContent`` 와 짝.
/// `ScrollView` 안처럼 세로 크기가 정해지지 않는 곳에서는 호출부에서 높이를 정해 준다.
struct LoadingContent: View {
    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel("불러오는 중")
    }
}

/// `operation` 을 실행하되, 걸린 시간이 `minDuration` 보다 짧으면 남은 만큼 기다린 뒤 결과를 돌려준다 (#406).
///
/// 로딩 표시를 띄운 조회에서 결과 반영 직전에 감싸 최소 노출 시간을 보장한다. 에러는 그대로 전파한다.
///
/// ```swift
/// let items = try await withMinLoadingDuration { try await repository.fetch() }
/// ```
///
/// - Parameters:
///   - minDuration: 최소 소요 시간. 기본 ``minLoadingDuration`` (0.8초).
///   - operation: 실제 조회.
/// - Returns: `operation` 의 결과.
func withMinLoadingDuration<T>(
    _ minDuration: Duration = minLoadingDuration,
    operation: () async throws -> T
) async rethrows -> T {
    let clock = ContinuousClock()
    let start = clock.now
    let result = try await operation()
    let remaining = minDuration - (clock.now - start)
    if remaining > .zero {
        try? await Task.sleep(for: remaining)
    }
    return result
}

#Preview("LoadingContent") {
    LoadingContent()
        .background(LinkerColor.surfaceGray)
}

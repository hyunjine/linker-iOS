import SwiftUI

/// 조회 실패 화면 — 아이콘 · 제목 · 안내 · "다시 시도". 빈 상태 (``LinkerEmptyState``) 와 같은 모양.
///
/// 빈 상태 대신 써서, 불러오지 못했을 때 "없음" 으로 오해하고 덮어쓰는 일을 막는다 (#469).
struct LoadFailedContent: View {
    /// 제목 (예: "디데이를 불러오지 못했어요").
    let title: String
    /// 제목 아래 안내 문구.
    let message: String
    /// "다시 시도" 탭.
    let onRetry: () -> Void

    /// - Parameters:
    ///   - title: 제목 문구.
    ///   - message: 안내 문구. 기본은 네트워크 확인 안내.
    ///   - onRetry: "다시 시도" 탭 콜백.
    init(
        _ title: String,
        message: String = "네트워크 연결을 확인하고 다시 시도해 주세요",
        onRetry: @escaping () -> Void
    ) {
        self.title = title
        self.message = message
        self.onRetry = onRetry
    }

    var body: some View {
        LinkerEmptyState(
            title,
            systemImage: "wifi.exclamationmark",
            description: message,
            actionLabel: "다시 시도",
            action: onRetry
        )
    }
}

#Preview("LoadFailedContent") {
    LoadFailedContent("디데이를 불러오지 못했어요") {}
        .background(LinkerColor.surfaceGray)
}

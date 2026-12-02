import SwiftUI

/// 조회 실패 화면 — 제목 · 네트워크 안내 · "다시 시도" (알림 화면 에러 상태와 같은 모양).
///
/// 빈 상태 대신 써서, 불러오지 못했을 때 "없음" 으로 오해하고 덮어쓰는 일을 막는다 (#469).
struct LoadFailedContent: View {
    /// 제목 (예: "디데이를 불러오지 못했어요").
    let title: String
    /// "다시 시도" 탭.
    let onRetry: () -> Void

    /// - Parameters:
    ///   - title: 제목 문구.
    ///   - onRetry: "다시 시도" 탭 콜백.
    init(_ title: String, onRetry: @escaping () -> Void) {
        self.title = title
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.pretendard(16, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)
            Text("네트워크 연결을 확인하고 다시 시도해 주세요")
                .font(.pretendard(13))
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            SaveActionPill(label: "다시 시도", action: onRetry)
                .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .offset(y: -20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("LoadFailedContent") {
    LoadFailedContent("디데이를 불러오지 못했어요") {}
        .background(LinkerColor.surfaceGray)
}

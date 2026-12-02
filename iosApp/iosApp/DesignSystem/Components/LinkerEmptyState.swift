import SwiftUI

/// 빈 상태 (Figma `Empty State / Content Unavailable` 433:2378) — 시스템 ``ContentUnavailableView`` 기반.
///
/// 48pt 회색 SF Symbol · 22pt bold 제목 · 15pt 회색 설명 (선택) · 파란 glass prominent 버튼 (선택).
/// Figma 의 `Show Description` · `Show Button` 토글은 `description` · `actionLabel` 을 `nil` 로 두는 것에 대응한다.
/// 조회 실패 화면 (``LoadFailedContent``) 도 같은 모양을 쓴다.
struct LinkerEmptyState: View {
    /// 제목 (예: "아직 디데이가 없어요").
    let title: String
    /// 제목 위 SF Symbol 이름.
    let systemImage: String
    /// 제목 아래 설명. `nil` 이면 숨긴다.
    let description: String?
    /// 버튼 라벨. `nil` 이면 버튼을 숨긴다.
    let actionLabel: String?
    /// 버튼 탭 콜백.
    let action: (() -> Void)?

    /// - Parameters:
    ///   - title: 제목 문구.
    ///   - systemImage: 제목 위 SF Symbol 이름.
    ///   - description: 설명 문구. `nil` 이면 숨긴다.
    ///   - actionLabel: 버튼 라벨. `nil` 이면 버튼을 숨긴다.
    ///   - action: 버튼 탭 콜백. `actionLabel` 과 함께 줄 때만 버튼이 보인다.
    init(
        _ title: String,
        systemImage: String,
        description: String? = nil,
        actionLabel: String? = nil,
        action: (() -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
        self.actionLabel = actionLabel
        self.action = action
    }

    var body: some View {
        ContentUnavailableView {
            Label {
                Text(title)
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(LinkerColor.textPrimary)
            } icon: {
                Image(systemName: systemImage)
                    .font(.system(size: 48))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
        } description: {
            if let description {
                Text(description)
                    .font(.system(size: 15))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
        } actions: {
            if let actionLabel, let action {
                Button(action: action) {
                    Text(actionLabel)
                        .font(.system(size: 17, weight: .medium))
                }
                .buttonStyle(.glassProminent)
                .tint(LinkerColor.primaryBlue)
            }
        }
    }
}

#Preview("버튼 있음") {
    LinkerEmptyState(
        "아직 디데이가 없어요",
        systemImage: "calendar",
        description: "특별한 날을 설정하고\n함께한 시간을 확인해보세요",
        actionLabel: "디데이 설정하기"
    ) {}
    .background(LinkerColor.surfaceGray)
}

#Preview("버튼 없음") {
    LinkerEmptyState(
        "아직 받은 알림이 없어요",
        systemImage: "bell.fill",
        description: "일정을 등록하거나\n일정이 곧 시작되면 여기에 모여요"
    )
    .background(LinkerColor.surfaceGray)
}

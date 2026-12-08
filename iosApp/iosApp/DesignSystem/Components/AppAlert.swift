import SwiftUI

/// 알림창 버튼 하나 (Compose `AlertAction`).
struct AlertAction: Identifiable {
    /// 버튼 성격. iOS 26 네이티브 알림의 `ButtonRole` 로 옮겨진다.
    enum Style {
        /// 주요 진행 액션 — 강조 (틴트) capsule. `ButtonRole.confirm`.
        case `default`
        /// 취소 · 뒤로. `ButtonRole.cancel`.
        case cancel
        /// 되돌릴 수 없는 액션 — 빨간 텍스트. `ButtonRole.destructive`.
        case destructive
        /// Compose 의 "회색 fill + 빨간 텍스트" 변형. 네이티브 알림은 destructive 표현이 하나뿐이라
        /// ``destructive`` 와 같게 그려진다 (호출부 호환용으로 남김).
        case destructiveText
    }

    /// 안정적인 `ForEach` 식별자.
    let id = UUID()
    /// 버튼 라벨.
    let label: String
    /// 버튼 성격.
    let style: Style
    /// 탭 콜백. 호출 뒤 알림창은 자동으로 닫힌다.
    let action: () -> Void

    /// - Parameters:
    ///   - label: 버튼 라벨.
    ///   - style: 버튼 성격. 기본 ``Style/default``.
    ///   - action: 탭 콜백.
    init(_ label: String, style: Style = .default, action: @escaping () -> Void = {}) {
        self.label = label
        self.style = style
        self.action = action
    }

    fileprivate var role: ButtonRole? {
        switch style {
        case .default: .confirm
        case .cancel: .cancel
        case .destructive, .destructiveText: .destructive
        }
    }
}

extension View {
    /// iOS 26 톤 알림창 (Compose `AppAlertDialog`). 네이티브 `.alert` 로 띄운다.
    ///
    /// iOS 26 시스템 알림이 Compose 쪽이 흉내내던 "좌측 정렬 제목 · 본문 + capsule 버튼" 그 자체라
    /// 커스텀 카드 대신 네이티브를 쓴다. 버튼 2개는 가로, 3개 이상은 자동으로 세로 스택.
    /// 스크림 탭 dismiss 는 시스템 규칙 (cancel 버튼이 있을 때만) 을 따른다.
    ///
    /// - Parameters:
    ///   - title: 굵은 제목.
    ///   - isPresented: 표시 여부 바인딩.
    ///   - message: 부가 설명 (선택).
    ///   - actions: 버튼들. 가로 배치면 좌측 secondary · 우측 primary 순서로 넘긴다.
    /// - Returns: 알림창이 붙은 뷰.
    func appAlert(
        _ title: String,
        isPresented: Binding<Bool>,
        message: String? = nil,
        actions: [AlertAction]
    ) -> some View {
        alert(title, isPresented: isPresented) {
            ForEach(actions) { action in
                Button(action.label, role: action.role, action: action.action)
            }
        } message: {
            if let message {
                Text(message)
            }
        }
    }
}

#Preview("AppAlert") {
    @Previewable @State var shown = true
    Button("알림창") { shown = true }
        .appAlert(
            "커플 연결 해제",
            isPresented: $shown,
            message: "연결을 해제하면 파트너 스케줄은 더 이상 보이지 않습니다. 내가 만든 스케줄은 유지돼요.",
            actions: [
                AlertAction("취소", style: .cancel),
                AlertAction("해제", style: .destructive),
            ]
        )
}

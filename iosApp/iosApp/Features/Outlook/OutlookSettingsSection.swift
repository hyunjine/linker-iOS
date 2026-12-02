import SwiftUI

/// 더보기 (#454) 의 "캘린더 연동" 섹션 (#242 · Kotlin `MoreScreen` 의 `OutlookCard` + 안내 + 이름 시트 + 해제 알림).
///
/// 더보기 화면의 섹션 VStack (간격 24, 좌우 16) 에 그대로 넣는다. ``OutlookLinkModel`` 을 environment 에서 읽는다.
///
/// - 미연결: "Outlook 캘린더 · 연결"
/// - 연결됨: 계정 이메일 · "팀 캘린더 이름" (없으면 파란 "입력") · "연결 해제"
/// - 진행 중엔 값 자리에 `…` 를 두고 탭을 막는다. 연결 직후 이름이 없으면 이름 시트를 바로 띄운다.
struct OutlookSettingsSection: View {
    @Environment(OutlookLinkModel.self) private var outlook

    @State private var showsNameSheet = false
    @State private var confirmsDisconnect = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("캘린더 연동")
                .font(.pretendard(13, weight: .medium))
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.leading, 4)
            card
            Text(hint)
                .font(.pretendard(12))
                .foregroundStyle(outlook.error != nil ? LinkerColor.destructiveRed : LinkerColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 4)
        }
        // 연결 직후 이름이 없으면 바로 입력 시트 — 이름이 있어야 재택을 가져올 수 있다.
        .onChange(of: NeedsName(email: outlook.email, teamName: outlook.teamName), initial: true) { _, key in
            if key.email != nil, key.teamName == nil { showsNameSheet = true }
        }
        .outlookNameSheet(isPresented: $showsNameSheet, initial: outlook.teamName ?? "") { name in
            Task { await outlook.changeTeamName(name) }
        }
        .appAlert(
            "Outlook 연결을 해제할까요?",
            isPresented: $confirmsDisconnect,
            message: "가져온 재택 일정이 캘린더에서 사라져요.\nOutlook 원본 일정은 그대로 남아요.",
            actions: [
                AlertAction("연결 해제", style: .destructiveText) { Task { await outlook.disconnect() } },
                AlertAction("취소하기", style: .cancel),
            ]
        )
    }

    @ViewBuilder
    private var card: some View {
        VStack(spacing: 0) {
            if let email = outlook.email {
                row("Outlook 캘린더") { value(outlook.busy ? "…" : email) }
                divider
                row("팀 캘린더 이름", action: outlook.busy ? nil : { showsNameSheet = true }) {
                    if let name = outlook.teamName {
                        value(name)
                    } else {
                        value("입력", color: LinkerColor.primaryBlue, weight: .semibold)
                    }
                }
                divider
                row("연결 해제", labelColor: LinkerColor.destructiveRed, action: outlook.busy ? nil : { confirmsDisconnect = true }) {
                    EmptyView()
                }
            } else {
                row("Outlook 캘린더", action: outlook.busy ? nil : { Task { await outlook.connect() } }) {
                    if outlook.busy {
                        value("…")
                    } else {
                        value("연결", color: LinkerColor.primaryBlue, weight: .semibold)
                    }
                }
            }
        }
        .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
    }

    private var hint: String {
        if let error = outlook.error { return error }
        if outlook.email != nil, outlook.teamName == nil { return "팀 캘린더에 쓰는 이름을 입력하면 내 재택 일정을 가져와요." }
        return "TeamAIVN 캘린더에서 내 재택 일정을 가져와 함께 보여줘요."
    }

    /// 카드 한 줄. [action] 이 있으면 행 전체가 탭 타겟.
    ///
    /// - Parameters:
    ///   - label: 좌측 라벨.
    ///   - labelColor: 라벨 색.
    ///   - action: 탭 동작. nil 이면 탭 불가.
    ///   - trailing: 우측 값.
    /// - Returns: 행 뷰.
    @ViewBuilder
    private func row<Trailing: View>(
        _ label: String,
        labelColor: Color = LinkerColor.textPrimary,
        action: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let content = HStack(spacing: 8) {
            Text(label)
                .font(.pretendard(16, weight: .medium))
                .foregroundStyle(labelColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(16)
        .contentShape(.rect)
        if let action {
            Button(action: action) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }

    /// 우측 값 문구.
    private func value(_ text: String, color: Color = LinkerColor.textSecondary, weight: PretendardWeight = .regular) -> some View {
        Text(text)
            .font(.pretendard(16, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
    }

    /// 카드 안 구분선 — 좌측 16 인셋.
    private var divider: some View {
        LinkerColor.cardDivider
            .frame(height: 0.5)
            .padding(.leading, 16)
    }
}

/// 이름 시트 자동 표시 판정 키.
private struct NeedsName: Equatable {
    let email: String?
    let teamName: String?
}

#if DEBUG
#Preview("미연결") {
    ScrollView {
        OutlookSettingsSection().padding(16)
    }
    .background(LinkerColor.surfaceGray)
    .environment(OutlookLinkModel())
}

#Preview("연결됨") {
    let model = OutlookLinkModel()
    model.debugSet(email: "me@example.com", teamName: "양현진")
    return ScrollView {
        OutlookSettingsSection().padding(16)
    }
    .background(LinkerColor.surfaceGray)
    .environment(model)
}
#endif

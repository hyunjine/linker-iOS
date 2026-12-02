import SwiftUI

// 더보기 화면 (#385) 의 섹션 · 카드 · 행 조각. `MoreOutlookSection` (#455) 도 같은 모양을 쓰도록 internal 로 둔다.

/// 섹션 — 13pt Medium 회색 라벨 + 내용 (카드 · 안내).
struct MoreSection<Content: View>: View {
    /// 섹션 라벨 ("앱 정보" 등).
    let label: String
    @ViewBuilder let content: () -> Content

    /// - Parameters:
    ///   - label: 섹션 라벨.
    ///   - content: 카드 · 안내.
    init(_ label: String, @ViewBuilder content: @escaping () -> Content) {
        self.label = label
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.pretendard(13, weight: .medium))
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.leading, 4)
            content()
        }
    }
}

/// 흰 카드 (radius 16). 행 사이에 ``MoreCardDivider`` 를 직접 넣는다.
struct MoreCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    /// - Parameter content: 카드 안 행들.
    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0, content: content)
            .frame(maxWidth: .infinity)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 16))
            .clipShape(.rect(cornerRadius: 16))
    }
}

/// 카드 한 줄 — 좌측 16pt Medium 라벨 + 우측 슬롯. `action` 이 있으면 행 전체가 탭 타겟.
struct MoreRow<Trailing: View>: View {
    /// 라벨.
    let label: String
    /// 라벨 색 (로그아웃 · 연결 해제는 빨강).
    var labelColor: Color = LinkerColor.textPrimary
    /// 탭 콜백. nil 이면 탭 불가 (정보 행).
    var action: (() -> Void)?
    @ViewBuilder let trailing: () -> Trailing

    /// - Parameters:
    ///   - label: 라벨.
    ///   - labelColor: 라벨 색.
    ///   - action: 탭 콜백. nil 이면 정보 행.
    ///   - trailing: 우측 슬롯 (값 · 셰브론).
    init(
        _ label: String,
        labelColor: Color = LinkerColor.textPrimary,
        action: (() -> Void)? = nil,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.label = label
        self.labelColor = labelColor
        self.action = action
        self.trailing = trailing
    }

    var body: some View {
        if let action {
            Button(action: action) { row.contentShape(.rect) }
                .buttonStyle(MoreRowButtonStyle())
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.pretendard(16, weight: .medium))
                .foregroundStyle(labelColor)
                .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
        }
        .padding(16)
    }
}

extension MoreRow where Trailing == EmptyView {
    /// 우측 슬롯 없는 행 (로그아웃 등).
    ///
    /// - Parameters:
    ///   - label: 라벨.
    ///   - labelColor: 라벨 색.
    ///   - action: 탭 콜백.
    init(_ label: String, labelColor: Color = LinkerColor.textPrimary, action: (() -> Void)? = nil) {
        self.init(label, labelColor: labelColor, action: action) { EmptyView() }
    }
}

/// 행 우측 값 텍스트 (16pt).
struct MoreValueText: View {
    /// 값.
    let text: String
    /// 색. 기본 회색.
    var color: Color = LinkerColor.textSecondary
    /// 굵기. 기본 Regular.
    var weight: PretendardWeight = .regular

    var body: some View {
        Text(text)
            .font(.pretendard(16, weight: weight))
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// 행 우측 `›` 셰브론.
struct MoreChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(LinkerColor.chevron)
            .frame(width: 18, height: 18)
    }
}

/// 카드 내부 구분선 — 좌측 16pt 인셋, 0.5pt.
struct MoreCardDivider: View {
    var body: some View {
        Rectangle()
            .fill(LinkerColor.cardDivider)
            .frame(height: 0.5)
            .padding(.leading, 16)
    }
}

/// 카드 아래 한 줄 안내 (12pt).
struct MoreHint: View {
    /// 문구.
    let text: String
    /// 글자 색. 기본 회색, 오류면 빨강.
    var color: Color = LinkerColor.textSecondary

    var body: some View {
        Text(text)
            .font(.pretendard(12))
            .foregroundStyle(color)
            .padding(.leading, 4)
    }
}

/// 행 눌림 피드백 — Compose 리플 대신 옅은 회색 하이라이트.
private struct MoreRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? LinkerColor.cardDivider : .clear)
    }
}

import SwiftUI

/// 행 여러 개를 둥근 회색 박스 하나로 묶는 inset-grouped 스타일 컨테이너 (Figma "날짜 상세" `Box`, #518).
///
/// 시스템 `List(.insetGrouped)` 의 섹션 카드와 같은 모양을 흰 시트 위에서 쓰기 위한 컴포넌트다.
/// 넘겨받은 자식 뷰 (`ForEach` 는 항목 단위로 펼쳐진다) 사이에 좌우 16pt 인셋 구분선을 넣고,
/// 자식이 하나도 없으면 `emptyText` 를 박스 안 회색 한 줄로 보여준다. 행 자체의 좌우 여백은 각 행이 갖는다 (보통 16pt).
struct GroupedBox<Content: View>: View {
    /// 자식이 없을 때 박스 안에 보여줄 문구. nil 이면 빈 박스 대신 아무것도 그리지 않는다.
    let emptyText: String?
    /// 박스에 담을 행들.
    let content: Content

    /// - Parameters:
    ///   - emptyText: 자식이 없을 때 표시할 문구. nil 이면 빈 상태에서 박스를 그리지 않는다.
    ///   - content: 박스에 담을 행들.
    init(emptyText: String? = nil, @ViewBuilder content: () -> Content) {
        self.emptyText = emptyText
        self.content = content()
    }

    var body: some View {
        Group(subviews: content) { subviews in
            if subviews.isEmpty {
                if let emptyText {
                    box {
                        Text(emptyText)
                            .font(.linker(15))
                            .foregroundStyle(LinkerColor.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                }
            } else {
                box {
                    ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                        if index > 0 { GroupedBoxDivider() }
                        subview
                    }
                }
            }
        }
    }

    /// 회색 둥근 배경을 입힌 세로 스택.
    ///
    /// - Parameter rows: 박스 안에 쌓을 내용.
    /// - Returns: 박스 뷰.
    private func box(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) { rows() }
            .padding(.vertical, 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinkerColor.surfaceGray, in: .rect(cornerRadius: GroupedBoxMetrics.cornerRadius))
            .clipShape(.rect(cornerRadius: GroupedBoxMetrics.cornerRadius))
    }
}

/// ``GroupedBox`` 치수.
enum GroupedBoxMetrics {
    /// 박스 모서리 반경.
    static let cornerRadius: CGFloat = 16
}

/// ``GroupedBox`` 행 사이 구분선 — 좌우 16pt 인셋, 0.5pt.
private struct GroupedBoxDivider: View {
    var body: some View {
        Rectangle()
            .fill(LinkerColor.cardDivider)
            .frame(height: 0.5)
            .padding(.horizontal, 16)
    }
}

#Preview("GroupedBox") {
    VStack(spacing: 16) {
        GroupedBox {
            ForEach(["항공권 예약하기", "호텔 예약하기"], id: \.self) { title in
                Text(title).padding(.horizontal, 16).padding(.vertical, 10)
            }
        }
        GroupedBox(emptyText: "할 일이 없어요") { EmptyView() }
    }
    .padding(20)
    .background(LinkerColor.surfaceCard)
}

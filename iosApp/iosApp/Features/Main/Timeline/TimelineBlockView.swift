import SwiftUI

/// 블록 한 개의 색 세트 (왼쪽 바 · 배경 · 시각/칩 글자).
struct TimelineBlockPalette: Equatable {
    /// 왼쪽 3pt 바.
    let bar: Color
    /// 배경.
    let fill: Color
    /// 시각 · 칩 · 셰브론 글자.
    let text: Color

    /// 작성자 색에서 만든 세트.
    ///
    /// - Parameters:
    ///   - owner: 작성자.
    ///   - colors: 소유자 색.
    /// - Returns: 색 세트.
    static func owner(_ owner: TimelineOwner, colors: OwnerColors) -> TimelineBlockPalette {
        let tint: Color = switch owner {
        case .me: colors.me
        case .partner: colors.partner
        case .us: colors.us
        }
        return TimelineBlockPalette(
            bar: tint,
            fill: LinkerColor.timelineBlockFill(tint),
            text: LinkerColor.timelineBlockText(tint)
        )
    }

    /// 작성자가 섞인 할 일 묶음 (회색).
    static let mixed = TimelineBlockPalette(
        bar: LinkerColor.timelineMixedBar,
        fill: LinkerColor.timelineMixedFill,
        text: LinkerColor.timelineMixedText
    )
}

/// 블록 바탕 — 둥근 8pt 배경 + 왼쪽 3pt 작성자 색 바 (Figma `Timeline / Event` 505:2502).
private struct TimelineBlockBackground: ViewModifier {
    let palette: TimelineBlockPalette

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(palette.fill)
            .overlay(alignment: .leading) {
                Rectangle().fill(palette.bar).frame(width: 3)
            }
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(.rect(cornerRadius: 8))
    }
}

/// 작성자 칩 「나 / 상대방 / 우리」 — 흰색 85% 캡슐 + 작성자 진한 색 10pt.
struct TimelineOwnerChip: View {
    /// 작성자.
    let owner: TimelineOwner
    /// 글자 색.
    let textColor: Color

    var body: some View {
        Text(TimelineFormat.ownerLabel(owner))
            .font(.linker(10, weight: .semibold))
            .foregroundStyle(textColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(LinkerColor.timelineChipBg, in: .rect(cornerRadius: 10))
    }
}

/// 일정 · 할 일 단일 블록. 스타일(regular · narrow · thin)에 따라 내용 배치가 바뀐다.
struct TimelineItemBlockView: View {
    /// 항목.
    let item: TimelineItem
    /// 블록 스타일.
    let style: TimelineBlock.Style
    /// 색 세트.
    let palette: TimelineBlockPalette

    /// 시작 · 종료 시각 줄. 할 일 · 종료 없는 일정은 시작만.
    private var timeLines: [String] {
        var lines = [TimelineFormat.time(item.startMinute)]
        if item.kind == .event, let end = item.endMinute, end > item.startMinute {
            lines.append(TimelineFormat.time(end))
        }
        return lines
    }

    var body: some View {
        Group {
            switch style {
            case .regular: regular
            case .narrow: narrow
            case .thin: thin
            }
        }
        .modifier(TimelineBlockBackground(palette: palette))
    }

    /// [시작/종료 두 줄 | 제목 + 칩 세로].
    private var regular: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(timeLines, id: \.self) { line in
                    timeText(line).frame(height: 13)
                }
            }
            .fixedSize()
            VStack(alignment: .leading, spacing: 3) {
                titleText(size: 13)
                TimelineOwnerChip(owner: item.owner, textColor: palette.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 13)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
    }

    /// 위에 시각 (줄이지 않음), 아래 [제목 … 칩] (제목을 줄임).
    private var narrow: some View {
        VStack(alignment: .leading, spacing: 1) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(timeLines, id: \.self) { line in
                    timeText(line).frame(height: 12)
                }
            }
            .fixedSize()
            HStack(spacing: 4) {
                titleText(size: 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TimelineOwnerChip(owner: item.owner, textColor: palette.text)
            }
        }
        .padding(.leading, 11)
        .padding(.trailing, 4)
        .padding(.top, 3)
        .padding(.bottom, 2)
    }

    /// 한 줄 [시각 | 제목 … 칩].
    private var thin: some View {
        HStack(spacing: 8) {
            timeText(TimelineFormat.time(item.startMinute)).fixedSize()
            titleText(size: 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            TimelineOwnerChip(owner: item.owner, textColor: palette.text)
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .frame(maxHeight: .infinity)
    }

    private func timeText(_ text: String) -> some View {
        Text(text)
            .font(.linker(11))
            .foregroundStyle(palette.text)
            .lineLimit(1)
    }

    private func titleText(size: CGFloat) -> some View {
        Text(item.title)
            .font(.linker(size, weight: .semibold))
            .foregroundStyle(LinkerColor.timelineTitle)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// 할 일 묶음 「할 일 N ⌄」 블록 (Figma `Timeline / Todo Group` 519:2770).
/// thin = 한 줄 Row, narrow = 오른쪽 칸 Lane (시각 위 · 「할 일 N ⌄」 아래).
struct TimelineTodoGroupBlockView: View {
    /// 묶인 할 일 (시각 오름차순).
    let todos: [TimelineItem]
    /// 블록 스타일.
    let style: TimelineBlock.Style
    /// 색 세트 (작성자가 섞이면 ``TimelineBlockPalette/mixed``).
    let palette: TimelineBlockPalette
    /// 펼침 여부 (셰브론 방향).
    var isExpanded = false

    private var startText: String {
        TimelineFormat.time(todos.first?.startMinute ?? 0)
    }

    var body: some View {
        Group {
            if style == .thin {
                HStack(spacing: 8) {
                    time
                    countLabel
                    chevron
                    Spacer(minLength: 0)
                }
                .padding(.leading, 13)
                .padding(.trailing, 8)
                .frame(maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    time
                    HStack(spacing: 4) {
                        countLabel
                        chevron
                    }
                }
                .padding(.leading, 11)
                .padding(.trailing, 4)
                .padding(.vertical, 3)
            }
        }
        .modifier(TimelineBlockBackground(palette: palette))
    }

    private var time: some View {
        Text(startText)
            .font(.linker(11))
            .foregroundStyle(palette.text)
            .lineLimit(1)
            .fixedSize()
    }

    private var countLabel: some View {
        Text(TimelineFormat.groupTitle(todos.count))
            .font(.linker(12, weight: .semibold))
            .foregroundStyle(LinkerColor.timelineTitle)
            .lineLimit(1)
            .fixedSize()
    }

    private var chevron: some View {
        Image(systemName: "chevron.down")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(palette.text)
            .rotationEffect(.degrees(isExpanded ? 180 : 0))
            .frame(width: 10, height: 10)
    }
}

/// 할 일 묶음을 펼쳤을 때 블록 바로 아래 (공간이 없으면 위) 에 뜨는 카드. 묶인 할 일을 한 줄 블록으로 나열하고,
/// 행마다 탭 → 상세.
struct TimelineTodoGroupExpandedCard: View {
    /// 묶인 할 일 (시각 오름차순).
    let todos: [TimelineItem]
    /// 소유자 색.
    let ownerColors: OwnerColors
    /// 행 탭.
    let onSelect: (TimelineItem) -> Void

    /// 카드 안쪽 여백.
    static let padding: CGFloat = 6
    /// 행 사이 간격.
    static let rowSpacing: CGFloat = 4
    /// 카드 최소 폭 (오른쪽 칸 118pt 묶음도 제목이 보이게).
    static let minWidth: CGFloat = 220

    /// 카드 높이.
    ///
    /// - Parameter count: 행 개수.
    /// - Returns: 높이.
    static func height(count: Int) -> CGFloat {
        let rows = CGFloat(max(count, 0))
        return padding * 2 + rows * TimelineMetrics.thinBlockHeight + max(0, rows - 1) * rowSpacing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.rowSpacing) {
            ForEach(todos) { todo in
                Button {
                    onSelect(todo)
                } label: {
                    TimelineItemBlockView(
                        item: todo,
                        style: .thin,
                        palette: .owner(todo.owner, colors: ownerColors)
                    )
                    .frame(height: TimelineMetrics.thinBlockHeight)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(TimelineFormat.accessibilityLabel(todo))
            }
        }
        .padding(Self.padding)
        .background(LinkerColor.timelineCardBg, in: .rect(cornerRadius: 12))
        .shadow(color: LinkerColor.timelineCardShadow, radius: 10, y: 4)
    }
}

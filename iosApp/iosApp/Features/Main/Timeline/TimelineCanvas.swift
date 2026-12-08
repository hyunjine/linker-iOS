import SwiftUI

/// 타임라인 콘텐츠 전체 (0시 ~ 24시) 를 그리는 캔버스 (#546).
///
/// 레이아웃 엔진 결과 ``TimelineBlock`` 을 받아 시간축 · 블록 · 지금 선 · 펼친 할 일 묶음을 그리기만 한다.
/// 스크롤 · 빈 날 카드는 ``DayTimelineView`` 몫이라, 엔진 없이도 블록을 직접 만들어 프리뷰 · 렌더 테스트할 수 있다.
struct TimelineCanvas: View {
    /// 엔진이 배치한 블록.
    let blocks: [TimelineBlock]
    /// 오늘이면 지금 분 (0시 기준), 아니면 nil.
    let nowMinute: Int?
    /// 소유자 색.
    let ownerColors: OwnerColors
    /// 캔버스 폭 (스크롤 뷰 폭).
    let width: CGFloat
    /// 일정 · 할 일 탭.
    let onSelect: (TimelineItem) -> Void

    /// 펼친 할 일 묶음 블록 id.
    @State private var expandedGroupID: String?

    /// 캔버스를 만든다.
    ///
    /// - Parameters:
    ///   - blocks: 엔진이 배치한 블록.
    ///   - nowMinute: 오늘이면 지금 분, 아니면 nil.
    ///   - ownerColors: 소유자 색.
    ///   - width: 캔버스 폭.
    ///   - expandedGroupID: 처음부터 펼쳐 둘 할 일 묶음 블록 id (프리뷰 · 렌더 테스트용). 기본 nil.
    ///   - onSelect: 일정 · 할 일 탭.
    init(
        blocks: [TimelineBlock],
        nowMinute: Int?,
        ownerColors: OwnerColors,
        width: CGFloat,
        expandedGroupID: String? = nil,
        onSelect: @escaping (TimelineItem) -> Void
    ) {
        self.blocks = blocks
        self.nowMinute = nowMinute
        self.ownerColors = ownerColors
        self.width = width
        self.onSelect = onSelect
        _expandedGroupID = State(initialValue: expandedGroupID)
    }

    private var geometry: TimelineCanvasGeometry { TimelineCanvasGeometry(width: width) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            TimelineAxisView(
                geometry: geometry,
                isFaint: blocks.isEmpty,
                hiddenHour: nowMinute.flatMap(TimelineNowLine.collidingHour(minute:))
            )
            // 펼친 묶음 밖을 탭하면 접는다.
            if expandedGroupID != nil {
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { expandedGroupID = nil }
                    .accessibilityHidden(true)
            }
            ForEach(blocks) { block in
                blockView(block)
            }
            if let nowMinute {
                TimelineNowLine(geometry: geometry, minute: nowMinute)
            }
            expandedCard
        }
        .frame(width: width, height: TimelineCanvasGeometry.contentHeight, alignment: .topLeading)
    }

    // MARK: 블록

    @ViewBuilder
    private func blockView(_ block: TimelineBlock) -> some View {
        let frame = geometry.frame(for: block)
        switch block.content {
        case let .item(item):
            Button {
                expandedGroupID = nil
                onSelect(item)
            } label: {
                TimelineItemBlockView(
                    item: item,
                    style: Self.renderStyle(block, width: frame.width),
                    palette: .owner(item.owner, colors: ownerColors)
                )
            }
            .buttonStyle(.plain)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityLabel(TimelineFormat.accessibilityLabel(item))
        case let .todoGroup(todos):
            let isExpanded = expandedGroupID == block.id
            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    expandedGroupID = isExpanded ? nil : block.id
                }
            } label: {
                TimelineTodoGroupBlockView(
                    todos: todos,
                    style: block.style,
                    palette: Self.groupPalette(todos, colors: ownerColors),
                    isExpanded: isExpanded
                )
            }
            .buttonStyle(.plain)
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .accessibilityLabel(TimelineFormat.groupAccessibilityLabel(todos))
            .accessibilityValue(isExpanded ? "펼침" : "접힘")
            .accessibilityHint(isExpanded ? "두 번 탭하면 접습니다" : "두 번 탭하면 할 일을 펼칩니다")
        }
    }

    /// 펼친 할 일 묶음 카드. 블록 아래 4pt 에 띄우고, 자정 아래로 넘치면 블록 위로 올린다.
    @ViewBuilder
    private var expandedCard: some View {
        if let id = expandedGroupID,
           let block = blocks.first(where: { $0.id == id }),
           case let .todoGroup(todos) = block.content {
            let frame = Self.expandedCardFrame(for: geometry.frame(for: block), count: todos.count, geometry: geometry)
            TimelineTodoGroupExpandedCard(todos: todos, ownerColors: ownerColors) { todo in
                expandedGroupID = nil
                onSelect(todo)
            }
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
    }

    // MARK: 계산

    /// Figma `Timeline / Event` 설명의 「좁은 열 (≤120pt) 만 Narrow」 규칙.
    /// 엔진이 겹침 2열 이상을 narrow 로 주더라도 실제 폭이 넓으면 (2열 153pt 등) regular 로 그린다.
    static let narrowMaxWidth: CGFloat = 120

    /// 실제로 그릴 블록 스타일.
    ///
    /// - Parameters:
    ///   - block: 엔진 블록.
    ///   - width: 화면 폭.
    /// - Returns: main lane 의 narrow 이면서 폭이 ``narrowMaxWidth`` 보다 넓으면 regular, 그 외는 엔진 값 그대로.
    static func renderStyle(_ block: TimelineBlock, width: CGFloat) -> TimelineBlock.Style {
        if block.lane == .main, block.style == .narrow, width > narrowMaxWidth {
            return .regular
        }
        return block.style
    }

    /// 할 일 묶음 색. 작성자가 모두 같으면 그 색, 섞이면 회색.
    ///
    /// - Parameters:
    ///   - todos: 묶인 할 일.
    ///   - colors: 소유자 색.
    /// - Returns: 색 세트.
    static func groupPalette(_ todos: [TimelineItem], colors: OwnerColors) -> TimelineBlockPalette {
        let owners = Set(todos.map(\.owner))
        if owners.count == 1, let owner = owners.first {
            return .owner(owner, colors: colors)
        }
        return .mixed
    }

    /// 펼친 카드 frame.
    ///
    /// - Parameters:
    ///   - blockFrame: 묶음 블록 frame.
    ///   - count: 할 일 개수.
    ///   - geometry: 캔버스 좌표.
    /// - Returns: 카드 frame (콘텐츠 좌표).
    static func expandedCardFrame(
        for blockFrame: CGRect,
        count: Int,
        geometry: TimelineCanvasGeometry
    ) -> CGRect {
        let gap: CGFloat = 4
        let areaMinX = TimelineCanvasGeometry.blockLeadingX
        let areaMaxX = areaMinX + geometry.blockAreaWidth
        let width = min(max(blockFrame.width, TimelineTodoGroupExpandedCard.minWidth), geometry.blockAreaWidth)
        // 블록 왼쪽에 맞추되, 영역 오른쪽을 넘으면 오른쪽 끝에 맞춘다 (오른쪽 칸 묶음).
        let x = min(blockFrame.minX, areaMaxX - width)
        let height = TimelineTodoGroupExpandedCard.height(count: count)
        var y = blockFrame.maxY + gap
        if y + height > TimelineCanvasGeometry.contentHeight {
            y = blockFrame.minY - gap - height
        }
        return CGRect(x: max(areaMinX, x), y: y, width: width, height: height)
    }
}

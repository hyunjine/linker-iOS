import CoreGraphics
import Foundation

// 날짜 상세 타임라인 레이아웃 엔진 (#544 · #545).
//
// 같은 입력 → 같은 출력인 순수 함수다. UI 는 결과 블록을 받아 그리기만 한다.
//
// 배치 규칙 (Figma 507:2200 · 508:2256 실측 기준)
// - y = 분 × 48 / 60 (곱한 뒤 나눠 반올림 한 번). 엔진은 시각 그대로의 좌표를 낸다. 블록 사이 1pt 여백 같은 장식은 UI 몫.
// - 일정: 시작 시각에 윗변을 맞춘다. 종료 없음 → 60분. 30분 이하 → 한 줄(thin, 22pt) 로 시작 시각에 윗변 정렬.
// - 할 일 · 할 일 묶음: 알림 시각에 블록 세로 중앙을 맞춘다 (한 시점이라서). 오른쪽 칸 블록(36pt) 도 중앙 정렬.
// - 할 일 묶음: 시각 오름차순으로 훑으며, 묶음 첫 할 일 시각에서 15분 이내인 할 일을 같은 묶음에 넣는다.
// - 묶음(또는 단일 할 일) 시각이 어떤 일정의 [시작, 종료) 안이면 오른쪽 칸. 아니면 main 칸 한 줄.
// - main 칸: 화면상 세로 범위가 이어지는 블록끼리 겹침 묶음을 만들고, 시작 순으로 비어 있는 가장 왼쪽 열에 넣는다.
// - 오른쪽 칸: 위에서부터 앞 블록과 겹치면 아래로 민다. 하루 끝을 넘으면 거꾸로 끌어올린다.
// - 오른쪽 칸 블록과 세로로 겹치는 main 블록은 sharesRowWithRightLane. 같은 겹침 묶음은 열 폭이 같아야 하므로 묶음 전체에 적용.

enum TimelineLayout {

    /// 타임라인 전체 높이 (24시간).
    static let dayHeight: CGFloat = TimelineMetrics.hourHeight * 24

    /// 항목 목록을 화면에 그릴 블록으로 배치한다.
    ///
    /// @param items 그 날의 일정 · 할 일. 순서는 상관없다 (내부에서 시작 · 종료 · id 순으로 정렬).
    /// @return lane 별 위치 · 열 · 스타일이 정해진 블록. top → lane(main 먼저) → column → id 순.
    static func layout(_ items: [TimelineItem]) -> TimelineLayoutResult {
        let events = items
            .filter { $0.kind == .event }
            .map(NormalizedEvent.init)
            .sorted { ($0.start, $0.end, $0.item.id) < ($1.start, $1.end, $1.item.id) }
        let todoGroups = groupTodos(items.filter { $0.kind == .todo })

        var mainCandidates: [MainCandidate] = events.map(MainCandidate.init(event:))
        var rightCandidates: [RightCandidate] = []
        for group in todoGroups {
            if events.contains(where: { $0.contains(group.minute) }) {
                rightCandidates.append(RightCandidate(group: group))
            } else {
                mainCandidates.append(MainCandidate(group: group))
            }
        }

        let rightBlocks = placeRightLane(rightCandidates)
        let mainBlocks = placeMainLane(mainCandidates, rightBlocks: rightBlocks)

        let blocks = (mainBlocks + rightBlocks).sorted { lhs, rhs in
            (lhs.top, lhs.lane == .main ? 0 : 1, lhs.column, lhs.id)
                < (rhs.top, rhs.lane == .main ? 0 : 1, rhs.column, rhs.id)
        }
        return TimelineLayoutResult(blocks: blocks)
    }

    /// 분 → y (pt). 0...1440 으로 자른 뒤 변환한다.
    ///
    /// @param minute 그 날 0시 기준 분.
    static func y(forMinute minute: Int) -> CGFloat {
        CGFloat(clampMinute(minute)) * TimelineMetrics.hourHeight / 60
    }

    // MARK: - 할 일 묶음

    /// 알림 시각 순으로 정렬한 할 일을 묶음 첫 항목 기준 15분 창으로 자른다.
    ///
    /// @param todos 할 일 항목 (kind == .todo).
    /// @return 시각 오름차순 묶음. 항목 1개짜리 묶음은 단일 할 일로 그린다.
    static func groupTodos(_ todos: [TimelineItem]) -> [TodoGroup] {
        let sorted = todos.sorted { (clampMinute($0.startMinute), $0.id) < (clampMinute($1.startMinute), $1.id) }
        var groups: [TodoGroup] = []
        var current: [TimelineItem] = []
        for todo in sorted {
            if let first = current.first,
               clampMinute(todo.startMinute) - clampMinute(first.startMinute) > TimelineMetrics.todoGroupingWindowMinutes {
                groups.append(TodoGroup(items: current))
                current = []
            }
            current.append(todo)
        }
        if !current.isEmpty { groups.append(TodoGroup(items: current)) }
        return groups
    }

    // MARK: - main 칸

    /// main 칸 블록에 겹침 열을 배정한다.
    ///
    /// @param candidates main 칸에 놓일 일정 · 할 일(묶음).
    /// @param rightBlocks 이미 배치한 오른쪽 칸 블록. 세로로 겹치는 main 겹침 묶음을 좁히는 데 쓴다.
    private static func placeMainLane(_ candidates: [MainCandidate], rightBlocks: [TimelineBlock]) -> [TimelineBlock] {
        let sorted = candidates.sorted { ($0.top, $0.bottom, $0.id) < ($1.top, $1.bottom, $1.id) }

        var blocks: [TimelineBlock] = []
        var cluster: [(candidate: MainCandidate, column: Int)] = []
        var columnBottoms: [CGFloat] = []
        var clusterBottom: CGFloat = -.infinity

        func flush() {
            guard !cluster.isEmpty else { return }
            let columnCount = columnBottoms.count
            let sharesRow = cluster.contains { entry in
                rightBlocks.contains { overlaps(entry.candidate.top, entry.candidate.bottom, $0.top, $0.top + $0.height) }
            }
            for entry in cluster {
                let style: TimelineBlock.Style
                if entry.candidate.isThin {
                    style = .thin
                } else {
                    style = columnCount > 1 ? .narrow : .regular
                }
                blocks.append(TimelineBlock(
                    id: entry.candidate.id,
                    content: entry.candidate.content,
                    style: style,
                    lane: .main,
                    top: entry.candidate.top,
                    height: entry.candidate.height,
                    column: entry.column,
                    columnCount: columnCount,
                    sharesRowWithRightLane: sharesRow
                ))
            }
            cluster = []
            columnBottoms = []
            clusterBottom = -.infinity
        }

        for candidate in sorted {
            // 앞 묶음의 가장 아래 끝보다 아래에서 시작하면 새 겹침 묶음. 딱 맞닿은 건 겹침 아님.
            if candidate.top >= clusterBottom { flush() }
            let column: Int
            if let free = columnBottoms.firstIndex(where: { $0 <= candidate.top }) {
                column = free
                columnBottoms[free] = candidate.bottom
            } else {
                column = columnBottoms.count
                columnBottoms.append(candidate.bottom)
            }
            cluster.append((candidate, column))
            clusterBottom = max(clusterBottom, candidate.bottom)
        }
        flush()
        return blocks
    }

    // MARK: - 오른쪽 칸

    /// 오른쪽 칸 블록을 시각에 중앙 정렬한 뒤 서로 겹치지 않게 아래로 민다.
    ///
    /// @param candidates 일정 시간대 안에 있는 할 일(묶음).
    private static func placeRightLane(_ candidates: [RightCandidate]) -> [TimelineBlock] {
        let height = TimelineMetrics.rightLaneBlockHeight
        let sorted = candidates.sorted { ($0.group.minute, $0.group.id) < ($1.group.minute, $1.group.id) }

        var tops = sorted.map { clampTop(y(forMinute: $0.group.minute) - height / 2, height: height) }
        // 위 → 아래: 앞 블록 아래로 민다.
        for index in tops.indices.dropFirst() where tops[index] < tops[index - 1] + height {
            tops[index] = tops[index - 1] + height
        }
        // 아래 → 위: 하루 끝을 넘은 만큼 끌어올린다 (블록이 하루에 다 들어가지 못하면 0 에서 멈춘다).
        if let last = tops.indices.last, tops[last] + height > dayHeight {
            tops[last] = max(0, dayHeight - height)
            for index in tops.indices.dropLast().reversed() where tops[index] + height > tops[index + 1] {
                tops[index] = max(0, tops[index + 1] - height)
            }
        }

        return zip(sorted, tops).map { candidate, top in
            TimelineBlock(
                id: candidate.group.id,
                content: candidate.group.content,
                style: .narrow,
                lane: .right,
                top: top,
                height: height,
                column: 0,
                columnCount: 1,
                sharesRowWithRightLane: false
            )
        }
    }

    // MARK: - 보조

    private static func clampMinute(_ minute: Int) -> Int {
        min(max(minute, 0), 24 * 60)
    }

    /// 블록이 0...dayHeight 밖으로 나가지 않게 top 을 옮긴다 (자정 직후 · 직전 할 일 중앙 정렬 보정).
    private static func clampTop(_ top: CGFloat, height: CGFloat) -> CGFloat {
        min(max(top, 0), max(0, dayHeight - height))
    }

    /// 반열린 구간 [aTop, aBottom) 과 [bTop, bBottom) 이 겹치는지.
    private static func overlaps(_ aTop: CGFloat, _ aBottom: CGFloat, _ bTop: CGFloat, _ bBottom: CGFloat) -> Bool {
        aTop < bBottom && bTop < aBottom
    }
}

// MARK: - 내부 타입

extension TimelineLayout {

    /// 0...1440 으로 자르고 종료를 채운 일정.
    struct NormalizedEvent {
        let item: TimelineItem
        let start: Int
        /// 실제로 쓰는 종료 분. 종료 없음 → 시작 + 60분. 시작보다 앞서면 시작과 같게.
        let end: Int

        /// @param item kind == .event 인 항목.
        init(_ item: TimelineItem) {
            self.item = item
            let start = TimelineLayout.clampMinute(item.startMinute)
            let rawEnd = item.endMinute ?? (start + 60)
            self.start = start
            self.end = max(start, TimelineLayout.clampMinute(rawEnd))
        }

        var isThin: Bool { end - start <= TimelineMetrics.thinEventMaxMinutes }

        /// 할 일 시각이 [start, end) 안인지.
        ///
        /// @param minute 할 일(묶음) 시각.
        func contains(_ minute: Int) -> Bool {
            start <= minute && minute < end
        }
    }

    /// 할 일 1개 이상 묶음. 시각은 첫 (가장 이른) 할 일.
    struct TodoGroup {
        /// 시각 오름차순 · 같은 시각이면 id 순.
        let items: [TimelineItem]

        var minute: Int { TimelineLayout.clampMinute(items[0].startMinute) }

        var id: String { items.count == 1 ? items[0].id : "group:" + items[0].id }

        var content: TimelineBlock.Content {
            items.count == 1 ? .item(items[0]) : .todoGroup(items)
        }
    }

    private struct MainCandidate {
        let id: String
        let content: TimelineBlock.Content
        let top: CGFloat
        let bottom: CGFloat
        /// 출력 높이. 일정은 길이(분)로 바로 계산해 bottom - top 의 부동소수 오차를 피한다.
        let height: CGFloat
        let isThin: Bool

        init(event: NormalizedEvent) {
            id = event.item.id
            content = .item(event.item)
            isThin = event.isThin
            if event.isThin {
                // 30분 이하 일정은 시작 시각에 윗변을 맞춘 한 줄 블록 (Figma 「아침 요가」 9:00).
                let height = TimelineMetrics.thinBlockHeight
                let top = TimelineLayout.clampTop(TimelineLayout.y(forMinute: event.start), height: height)
                self.top = top
                self.height = height
                bottom = top + height
            } else {
                top = TimelineLayout.y(forMinute: event.start)
                // 겹침 판정은 시각 그대로의 y 로 해야 맞닿은 일정이 오차로 겹치지 않는다.
                bottom = TimelineLayout.y(forMinute: event.end)
                height = CGFloat(event.end - event.start) * TimelineMetrics.hourHeight / 60
            }
        }

        init(group: TodoGroup) {
            id = group.id
            content = group.content
            isThin = true
            // 할 일은 한 시점이라 시각에 세로 중앙을 맞춘다 (Figma 「항공권 예약하기」 9:30).
            let height = TimelineMetrics.thinBlockHeight
            let top = TimelineLayout.clampTop(TimelineLayout.y(forMinute: group.minute) - height / 2, height: height)
            self.top = top
            self.height = height
            bottom = top + height
        }
    }

    private struct RightCandidate {
        let group: TodoGroup
    }
}

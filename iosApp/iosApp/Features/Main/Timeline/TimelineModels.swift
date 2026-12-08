import CoreGraphics
import Foundation

// 날짜 상세 타임라인 공용 계약 타입 (#544).
// 레이아웃 엔진 · UI · 시트 연결 작업이 병렬로 진행되므로, 이 파일은 세 브랜치에 글자 하나 다르지 않게 동일하게 추가한다.
// 바꿔야 하면 혼자 고치지 말고 PR 설명에 제안만 남긴다.

/// 타임라인 항목의 작성자. 화면 색 · 칩 라벨(나 / 상대방 / 우리)로 그린다.
enum TimelineOwner: Hashable, Sendable {
    case me
    case partner
    case us
}

/// 타임라인에 올라가는 항목 하나. 시간 있는 일정, 또는 알림이 켜진 할 일 (알림 시각에 한 점).
/// 종일 일정 · 「알림 없음」 할 일은 타임라인에 올리지 않는다 (목록 보기 전용).
struct TimelineItem: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case event
        case todo
    }

    /// 탭했을 때 상세를 여는 데 쓰는 식별자. 반복 일정이면 회차마다 고유해야 한다.
    let id: String
    let kind: Kind
    let title: String
    let owner: TimelineOwner
    /// 그 날 0시 기준 분 (0...1439). 전날부터 이어지는 일정은 0.
    let startMinute: Int
    /// 그 날 0시 기준 분. nil = 종료 시각 없음(할 일, 종료 없는 일정). 다음 날로 넘어가면 1440.
    let endMinute: Int?
}

/// 레이아웃 엔진이 계산한 블록 하나. UI 는 이 값대로 그리기만 한다.
struct TimelineBlock: Identifiable, Equatable, Sendable {
    enum Content: Equatable, Sendable {
        /// 단일 항목.
        case item(TimelineItem)
        /// 알림 시각이 서로 15분 이내인 할 일 2개 이상 묶음 (시각 오름차순). 「할 일 N ⌄」.
        case todoGroup([TimelineItem])
    }

    enum Style: Equatable, Sendable {
        /// 기본: 왼쪽에 시작/종료 시각 두 줄, 오른쪽에 제목 + 작성자 칩.
        case regular
        /// 좁은 열(나란히 놓인 겹친 일정 · 오른쪽 칸): 위에 시각, 아래 제목 + 칩. 제목을 줄인다.
        case narrow
        /// 한 줄(30분 이하 일정 · 할 일 · 할 일 묶음): [시각 | 제목 … 칩].
        case thin
    }

    enum Lane: Equatable, Sendable {
        /// 기본 영역.
        case main
        /// 일정과 시간이 겹치는 할 일(묶음)이 들어가는 오른쪽 칸 (폭 `TimelineMetrics.rightLaneWidth`).
        case right
    }

    let id: String
    let content: Content
    let style: Style
    let lane: Lane
    /// 시간축 0시 기준 y (pt).
    let top: CGFloat
    let height: CGFloat
    /// 같은 lane 안에서 겹침 열 번호 (0부터)와 그 겹침 묶음의 열 개수.
    let column: Int
    let columnCount: Int
    /// 이 블록이 있는 시간대에 오른쪽 칸이 쓰여 main 블록 폭을 줄여야 하면 true (main lane 블록에만 의미).
    let sharesRowWithRightLane: Bool
}

struct TimelineLayoutResult: Equatable, Sendable {
    let blocks: [TimelineBlock]
}

/// 타임라인 치수 (Figma 507:2200 · 508:2256 기준).
enum TimelineMetrics {
    static let hourHeight: CGFloat = 48
    static let thinBlockHeight: CGFloat = 22
    static let rightLaneWidth: CGFloat = 118
    static let rightLaneBlockHeight: CGFloat = 36
    /// 이 분 이하인 일정은 한 줄(thin) 블록.
    static let thinEventMaxMinutes = 30
    /// 알림 시각 차이가 이 분 이내인 할 일끼리 묶는다.
    static let todoGroupingWindowMinutes = 15
    /// 처음 열 때 맨 위에 보일 시각 (오전 9시).
    static let initialVisibleHour = 9
}

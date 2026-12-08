import CoreGraphics
import Foundation

/// 타임라인 화면 좌표 계산 (Figma 507:2200 · 508:2256 기준, #546). 레이아웃 엔진이 준 ``TimelineBlock`` 을
/// 실제 화면 frame 으로 바꾸는 순수 계산만 담는다.
///
/// 가로 (402pt 화면 기준):
/// - 시간 라벨: 오른쪽 끝 x = 60, 폭 48, 오른쪽 정렬.
/// - 눈금선: x = 68 ~ (폭 - 20).
/// - 블록 영역: x = 70 ~ (폭 - 22). 겹침 열 · 오른쪽 칸 사이 간격 4pt. 오른쪽 칸은 영역 오른쪽 끝에 118pt.
///
/// 세로: 콘텐츠 맨 위에 ``topInset`` 만큼 여백을 두고 0시 선을 긋는다. 블록 y 는 엔진 값 + ``topInset``.
/// 엔진은 시각 그대로의 좌표를 주므로, 일정 블록은 시작 눈금선과 1pt 띄운다 (Figma: 9시 일정 y = 17).
/// - 일정 regular · narrow: 위아래 1pt 씩 줄인다 (1시간 = 46pt).
/// - 일정 thin (30분 이하): 1pt 내리고 높이는 22pt 그대로.
/// - 할 일 · 할 일 묶음 (알림 시각에 세로 가운데 정렬) · 오른쪽 칸: 엔진 frame 그대로.
struct TimelineCanvasGeometry: Equatable {
    /// 캔버스 전체 폭.
    let width: CGFloat

    /// 0시 선 위 여백 (오전 9시를 맨 위로 올렸을 때 선 위 16pt 가 보이는 Figma 값).
    static let topInset: CGFloat = 16
    /// 자정 선 아래 여백.
    static let bottomInset: CGFloat = 16
    /// 시간 라벨 오른쪽 끝 x.
    static let labelTrailingX: CGFloat = 60
    /// 시간 라벨 폭.
    static let labelWidth: CGFloat = 48
    /// 시간 라벨 높이 (11pt 한 줄). 선 기준 세로 가운데 정렬.
    static let labelHeight: CGFloat = 13
    /// 눈금선 시작 x.
    static let gridLeadingX: CGFloat = 68
    /// 눈금선 오른쪽 여백.
    static let gridTrailingInset: CGFloat = 20
    /// 블록 영역 시작 x.
    static let blockLeadingX: CGFloat = 70
    /// 블록 영역 오른쪽 여백.
    static let blockTrailingInset: CGFloat = 22
    /// 열 · 레인 사이 간격.
    static let columnGap: CGFloat = 4
    /// 시간 길이 블록의 위아래 여백.
    static let durationBlockInset: CGFloat = 1

    /// 0시 ~ 24시 + 위아래 여백을 포함한 콘텐츠 높이.
    static var contentHeight: CGFloat {
        topInset + TimelineMetrics.hourHeight * 24 + bottomInset
    }

    /// 시(0...24) 눈금선의 콘텐츠 y.
    ///
    /// - Parameter hour: 시.
    /// - Returns: y.
    static func y(hour: Int) -> CGFloat {
        topInset + CGFloat(hour) * TimelineMetrics.hourHeight
    }

    /// 분의 콘텐츠 y.
    ///
    /// - Parameter minute: 그 날 0시 기준 분.
    /// - Returns: y.
    static func y(minute: Int) -> CGFloat {
        topInset + CGFloat(minute) * TimelineMetrics.hourHeight / 60
    }

    /// 눈금선 폭.
    var gridWidth: CGFloat { max(0, width - Self.gridLeadingX - Self.gridTrailingInset) }

    /// 블록 영역 폭.
    var blockAreaWidth: CGFloat { max(0, width - Self.blockLeadingX - Self.blockTrailingInset) }

    /// 블록의 화면 frame (콘텐츠 좌표).
    ///
    /// - Parameter block: 엔진 결과 블록.
    /// - Returns: frame.
    func frame(for block: TimelineBlock) -> CGRect {
        let area = blockAreaWidth
        let laneWidth = min(TimelineMetrics.rightLaneWidth, area)

        let x: CGFloat
        let w: CGFloat
        switch block.lane {
        case .right:
            x = Self.blockLeadingX + area - laneWidth
            w = laneWidth
        case .main:
            let available = block.sharesRowWithRightLane ? area - laneWidth - Self.columnGap : area
            let count = CGFloat(max(1, block.columnCount))
            let columnWidth = max(0, (available - Self.columnGap * (count - 1)) / count)
            x = Self.blockLeadingX + CGFloat(block.column) * (columnWidth + Self.columnGap)
            w = columnWidth
        }

        var y = Self.topInset + block.top
        var h = block.height
        if block.lane == .main, case let .item(item) = block.content, item.kind == .event {
            y += Self.durationBlockInset
            if block.style != .thin {
                h -= Self.durationBlockInset * 2
            }
        }
        return CGRect(x: x, y: y, width: w, height: max(h, 0))
    }

    /// 처음 열 때 스크롤 위치 (콘텐츠 y, 뷰포트 맨 위).
    ///
    /// 기본은 오전 9시 선이 뷰포트 맨 위에서 ``topInset`` 만큼 아래에 오도록 한다 (Figma).
    /// 오늘이면서 지금 선이 그 화면 밖 (9시 이전이거나 뷰포트 아래쪽 48pt 안쪽보다 늦음) 이면,
    /// 지금 선이 뷰포트 위에서 1/3 지점에 오도록 옮긴다. 결과는 스크롤 가능한 범위로 자른다.
    ///
    /// - Parameters:
    ///   - viewportHeight: 스크롤 뷰 높이.
    ///   - nowMinute: 오늘이면 지금 분, 아니면 nil.
    /// - Returns: 콘텐츠 y 오프셋.
    static func initialScrollOffset(viewportHeight: CGFloat, nowMinute: Int?) -> CGFloat {
        let maxOffset = max(0, contentHeight - viewportHeight)
        var offset = y(hour: TimelineMetrics.initialVisibleHour) - topInset
        if let nowMinute {
            let nowY = y(minute: nowMinute)
            let visibleTop = offset + topInset
            let visibleBottom = offset + viewportHeight - TimelineMetrics.hourHeight
            if nowY < visibleTop || nowY > visibleBottom {
                offset = nowY - viewportHeight / 3
            }
        }
        return min(max(0, offset), maxOffset)
    }
}

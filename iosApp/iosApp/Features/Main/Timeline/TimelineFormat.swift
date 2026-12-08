import Foundation

/// 타임라인 표시 문구 (시각 · 시간축 라벨 · 작성자 칩 · VoiceOver) 를 만드는 순수 함수 모음 (#546).
enum TimelineFormat {

    /// 블록 시각 「오전 10:00」 · 「오후 12:30」. 항상 오전/오후 12시간 표기.
    ///
    /// - Parameter minute: 그 날 0시 기준 분. 1440 (다음 날로 넘어감) 은 「오전 12:00」.
    /// - Returns: 표시 문자열.
    static func time(_ minute: Int) -> String {
        let m = ((minute % 1440) + 1440) % 1440
        let hour = m / 60
        let period = hour < 12 ? "오전" : "오후"
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(period) \(h12):\(String(format: "%02d", m % 60))"
    }

    /// 시간축 라벨 「오전 9시」 · 「오후 12시」. 0시 · 24시는 「자정」.
    ///
    /// - Parameter hour: 0...24.
    /// - Returns: 표시 문자열.
    static func hourLabel(_ hour: Int) -> String {
        switch hour {
        case 0, 24: "자정"
        case 12: "오후 12시"
        case 1..<12: "오전 \(hour)시"
        default: "오후 \(hour - 12)시"
        }
    }

    /// 지금 시각 배지 「15:20」 (Figma 기준 24시간 표기).
    ///
    /// - Parameter minute: 그 날 0시 기준 분.
    /// - Returns: 표시 문자열.
    static func nowBadge(_ minute: Int) -> String {
        String(format: "%d:%02d", minute / 60, minute % 60)
    }

    /// 작성자 칩 라벨.
    ///
    /// - Parameter owner: 작성자.
    /// - Returns: 「나」 · 「상대방」 · 「우리」.
    static func ownerLabel(_ owner: TimelineOwner) -> String {
        switch owner {
        case .me: "나"
        case .partner: "상대방"
        case .us: "우리"
        }
    }

    /// 할 일 묶음 라벨 「할 일 N」.
    ///
    /// - Parameter count: 묶인 할 일 개수.
    /// - Returns: 표시 문자열.
    static func groupTitle(_ count: Int) -> String {
        "할 일 \(count)"
    }

    /// 단일 블록의 VoiceOver 라벨 (시각 · 제목 · 작성자).
    ///
    /// - Parameter item: 항목.
    /// - Returns: 예) 「일정, 오전 10:00부터 오전 11:00까지, 브런치 데이트, 우리」.
    static func accessibilityLabel(_ item: TimelineItem) -> String {
        let kind = item.kind == .event ? "일정" : "할 일"
        let time: String
        if let end = item.endMinute, end > item.startMinute {
            time = "\(self.time(item.startMinute))부터 \(self.time(end))까지"
        } else {
            time = self.time(item.startMinute)
        }
        return "\(kind), \(time), \(item.title), \(ownerLabel(item.owner))"
    }

    /// 할 일 묶음의 VoiceOver 라벨.
    ///
    /// - Parameter todos: 묶인 할 일 (시각 오름차순).
    /// - Returns: 예) 「할 일 2개, 오후 5:30부터」.
    static func groupAccessibilityLabel(_ todos: [TimelineItem]) -> String {
        let start = todos.first.map { time($0.startMinute) } ?? ""
        return "할 일 \(todos.count)개, \(start)부터"
    }
}

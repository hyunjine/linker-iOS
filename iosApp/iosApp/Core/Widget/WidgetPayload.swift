import Foundation

// 앱 → 위젯 payload. 위젯 extension 의 `LinkerWidget/SharedTodayStore.swift` (`WidgetTodayPayload` ·
// `WidgetSchedule` · `WidgetOpenTask`) 가 이 JSON 을 그대로 디코딩한다 — **키 이름을 바꾸지 않는다**.
// Kotlin `TodayWidgetPayload.kt` 이식 (#456). 키는 프로퍼티 이름 (camelCase) 그대로다.

/// 위젯 오늘 목록의 한 줄 (일정 · 할 일). 위젯 `WidgetSchedule` 과 같은 키.
struct WidgetPayloadItem: Codable, Hashable, Sendable {
    /// schedules.id.
    let id: String
    /// 제목.
    let title: String
    /// "오전 10:00" 처럼 포맷된 시작 시각. 종일 · 할 일은 nil.
    let timeLabel: String?
    /// 보는 사람 관점 주인 — `me` · `partner` · `us`.
    let ownerKind: String
    /// 할 일이면 true (체크박스).
    let isTask: Bool
    /// 할 일 완료 여부.
    let isDone: Bool
    /// 오늘 시작하는 시간 있는 일정의 시작 `HH:mm` (#519). 「오늘의 우리」 위젯이 다음 일정 · 남은 시간을 계산한다.
    /// 종일 · 할 일 · 어제부터 이어지는 일정은 nil. 구버전 위젯은 이 키를 무시한다.
    var startTime: String? = nil
    /// 같은 날 끝나는 일정의 끝 `HH:mm` (#519). 진행 중 판정용. 없으면 nil.
    var endTime: String? = nil
}

/// 분할 위젯 (#244) 우측의 미완료 할 일. 위젯 `WidgetOpenTask` 와 같은 키.
struct WidgetPayloadOpenTask: Codable, Hashable, Sendable {
    /// schedules.id.
    let id: String
    /// 제목.
    let title: String
    /// 시작 날짜 `yyyy-MM-dd` — 오늘보다 과거면 위젯이 "지연" 표시.
    let startDate: String
    /// 보는 사람 관점 주인 — `me` · `partner` · `us`.
    let ownerKind: String
}

/// 위젯 payload 전체. 위젯 `WidgetTodayPayload` 와 같은 키. 파일: App Group `group.com.hyunjine.linker` / `widget-today.json`.
struct WidgetPayload: Codable, Hashable, Sendable {
    /// 오늘 `yyyy-MM-dd`.
    let date: String
    /// 오늘 일정 · 할 일. 할 일 → 시각 있는 일정 (시간순) → 종일 일정 순 (#382). 완료한 할 일 · 상대방 할 일은 빠진다.
    let items: [WidgetPayloadItem]
    /// 내 캘린더 색 `#RRGGBB`.
    let meColorHex: String
    /// 상대방 캘린더 색 `#RRGGBB`.
    let partnerColorHex: String
    /// 공동 (Us) 캘린더 색 `#RRGGBB`.
    let usColorHex: String
    /// 오늘까지의 미완료 할 일 (오래된 것 먼저).
    var openTasks: [WidgetPayloadOpenTask] = []
    /// 이번 달 날짜 (`yyyy-MM-dd`) → 그날 이벤트의 주인 목록 (중복 제거). 이벤트 없는 날은 키가 없다.
    var monthEvents: [String: [String]] = [:]
    /// 이번 달 공휴일 `yyyy-MM-dd` 목록 (#309).
    var holidays: [String] = []
    /// 디데이 시작 날짜 `yyyy-MM-dd` (#329). nil 이면 미설정.
    var ddayAnchorDate: String?
    /// 다음 기념일 라벨 ("100일", "1주년").
    var ddayNextMilestoneLabel: String?
    /// 다음 기념일 날짜 `yyyy-MM-dd`.
    var ddayNextMilestoneDate: String?
    /// 다음 기념일까지 남은 일수 (오늘 = 0).
    var ddayNextMilestoneDelta: Int?
}

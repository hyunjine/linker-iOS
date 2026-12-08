import Foundation

/// `public.schedules` row. Kotlin `SchedulesRepository.Row` 이식.
///
/// 할 일 (`type = "task"`) 과 일정 (`type = "schedule"`) 이 한 테이블에 있다.
/// 날짜 · 시각 컬럼은 DB 문자열 그대로 둔다 — `start_date` · `end_date` 는 `yyyy-MM-dd`, `start_time` 등은 `HH:MM:SS`.
/// 서버 기본값이 있는 컬럼은 응답에 없어도 Kotlin 과 같은 기본값으로 채운다.
struct Schedule: Codable, Identifiable, Hashable, Sendable {
    /// schedules.id.
    let id: UUID
    /// 소속 커플.
    let coupleID: UUID
    /// 만든 유저.
    let createdBy: UUID
    /// `task` | `schedule`.
    let type: String
    /// 만든 사람 관점의 주인 — `me` | `partner` | `us`. 보는 사람 관점은 ``ownerKind(forViewer:)``.
    let ownerKind: String
    /// 제목.
    let title: String
    /// 시작 날짜 (`yyyy-MM-dd`).
    let startDate: String
    /// 종료 날짜 (`yyyy-MM-dd`).
    let endDate: String
    /// 종일 여부.
    let allDay: Bool
    /// 시작 시각 (`HH:MM:SS`). 종일 · 할 일이면 nil.
    let startTime: String?
    /// 종료 시각 (`HH:MM:SS`).
    let endTime: String?
    /// 할 일 완료 여부.
    let isDone: Bool
    /// 나만 보기 여부.
    let isPrivate: Bool
    /// 반복 시리즈 id. 같은 규칙으로 만든 인스턴스끼리 공유.
    let seriesID: UUID?
    /// 시간 있는 일정의 알림 — 시작 몇 분 전 (#251). 기본 5.
    let reminderMinutesBefore: Int
    /// 알림 on/off — 시간 있는 일정 (#504) · 할 일 (#562). false 면 「알림 없음」. 컬럼이 없는 응답 (migration 전) 은 true.
    let reminderEnabled: Bool
    /// 종일 일정 · 할 일의 알림 시각 (`HH:MM:SS`). 기본 `09:00:00`.
    let reminderTime: String
    /// `internal` | `outlook` | `dday_milestone` 등 생성 출처. 기본 `internal`.
    let source: String
    /// provider 측 이벤트 id (outlook mirror · dday milestone 라벨).
    let externalID: String?
    /// 생일 자동 등록 표식 (#307/#334). nil 이면 일반 스케줄.
    let birthdayUID: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case coupleID = "couple_id"
        case createdBy = "created_by"
        case type
        case ownerKind = "owner_kind"
        case title
        case startDate = "start_date"
        case endDate = "end_date"
        case allDay = "all_day"
        case startTime = "start_time"
        case endTime = "end_time"
        case isDone = "is_done"
        case isPrivate = "is_private"
        case seriesID = "series_id"
        case reminderMinutesBefore = "reminder_minutes_before"
        case reminderEnabled = "reminder_enabled"
        case reminderTime = "reminder_time"
        case source
        case externalID = "external_id"
        case birthdayUID = "birthday_uid"
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        coupleID = try c.decode(UUID.self, forKey: .coupleID)
        createdBy = try c.decode(UUID.self, forKey: .createdBy)
        type = try c.decode(String.self, forKey: .type)
        ownerKind = try c.decode(String.self, forKey: .ownerKind)
        title = try c.decode(String.self, forKey: .title)
        startDate = try c.decode(String.self, forKey: .startDate)
        endDate = try c.decode(String.self, forKey: .endDate)
        allDay = try c.decode(Bool.self, forKey: .allDay)
        startTime = try c.decodeIfPresent(String.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(String.self, forKey: .endTime)
        isDone = try c.decode(Bool.self, forKey: .isDone)
        isPrivate = try c.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        seriesID = try c.decodeIfPresent(UUID.self, forKey: .seriesID)
        reminderMinutesBefore = try c.decodeIfPresent(Int.self, forKey: .reminderMinutesBefore) ?? 5
        reminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .reminderEnabled) ?? true
        reminderTime = try c.decodeIfPresent(String.self, forKey: .reminderTime) ?? "09:00:00"
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "internal"
        externalID = try c.decodeIfPresent(String.self, forKey: .externalID)
        birthdayUID = try c.decodeIfPresent(UUID.self, forKey: .birthdayUID)
    }

    /// 보는 사람 관점의 주인. Kotlin `resolveOwnerForViewer` 이식.
    ///
    /// `owner_kind` 는 만든 사람 관점이라, 파트너가 만든 `me` 는 내게 `partner` 이고 파트너가 만든 `partner` 는 내게 `me` 다.
    /// `us` 이거나 보는 사람을 모르면 원래 값 그대로.
    ///
    /// - Parameter viewerID: 보는 유저 id. nil 이면 변환하지 않는다.
    /// - Returns: `me` | `partner` | `us`.
    func ownerKind(forViewer viewerID: UUID?) -> String {
        guard ownerKind != "us", let viewerID else { return ownerKind }
        let viewerIsCreator = createdBy == viewerID
        switch ownerKind {
        case "me": return viewerIsCreator ? "me" : "partner"
        case "partner": return viewerIsCreator ? "partner" : "me"
        default: return ownerKind
        }
    }
}

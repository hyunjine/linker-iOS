import Foundation
import Supabase

/// `public.schedules` CRUD. Kotlin `SchedulesRepository.kt` 이식.
///
/// - RLS `schedules_all_in_my_couple` 로 내 커플 스케줄만 접근된다. couple_id 는 매 호출마다 새로 조회한다
///   (커플 이동 · 파트너 참여가 바로 반영되도록 캐시하지 않는다).
/// - 반복 규칙 (`schedule_repeat_rules`) 은 materialize 된 row 마다 복제 저장한다 — 어느 인스턴스에서 편집을 열어도
///   자기 규칙을 복원할 수 있게. `weekly_days` 는 bitmask (월 = 1<<0 ... 일 = 1<<6).
/// - 같은 규칙으로 만든 인스턴스는 `series_id` 를 공유하고, 편집 · 삭제는 series_id 로 일괄 처리한다.
/// - `owner_kind` 는 DB 에 만든 사람 관점으로 저장된다. 화면 (draft) 은 보는 사람 관점이라 저장 · 복원 시 me ↔ partner 를 바꾼다.
struct SchedulesRepository: Sendable {

    /// 반복 전개 상한. "매일 · 종료 100년 뒤" 같은 실수에도 안전하게.
    static let maxSeriesInstances = 1000

    /// Supabase 클라이언트. Outlook 미러 확장 (`SchedulesRepository+OutlookMirror`) 도 쓴다.
    let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    // MARK: - 조회

    /// 현재 유저의 couple_id. 세션이 없거나 아직 커플이 없으면 nil. Kotlin `CouplesRepository.myCoupleIdOrNull` 대응.
    ///
    /// - Returns: 내 couple_id.
    func myCoupleID() async throws -> UUID? {
        guard let uid = client.auth.currentUser?.id else { return nil }
        let rows: [CoupleMemberRow] = try await client.from("couple_members")
            .select("couple_id")
            .eq("user_id", value: uid)
            .execute()
            .value
        return rows.first?.coupleID
    }

    /// 단일 스케줄을 편집용 draft 로 조회한다. 반복 규칙도 함께 읽는다.
    ///
    /// - Parameter id: schedules.id.
    /// - Returns: draft. 없거나 RLS 로 안 보이면 nil.
    func draft(id: UUID) async throws -> ScheduleDraft? {
        guard let row = try await schedule(id: id) else { return nil }
        let repeatRow = try await repeatRow(scheduleID: id)
        let rule = repeatRow?.rule ?? .none
        let endDate = repeatRow?.endsAt.flatMap { CalendarDate(iso: $0) }
        return row.toDraft(rule: rule, repeatEnd: endDate, viewerID: client.auth.currentUser?.id)
    }

    /// 제목 부분일치 (대소문자 무시) 검색. `%` `_` 는 이스케이프하지 않는다 (Kotlin 과 같음). 디데이 milestone 은 제외.
    ///
    /// - Parameter query: 검색어. 공백뿐이면 빈 결과.
    /// - Returns: 최근 시작일 먼저.
    func search(_ query: String) async throws -> [Schedule] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("schedules")
            .select()
            .eq("couple_id", value: coupleID)
            .ilike("title", pattern: "%\(trimmed)%")
            .neq("source", value: "dday_milestone")
            .order("start_date", ascending: false)
            .execute()
            .value
    }

    /// `[from, to]` 범위와 겹치는 스케줄 (반만 겹쳐도 포함).
    ///
    /// - Parameters:
    ///   - from: 시작 날짜 (포함).
    ///   - to: 끝 날짜 (포함).
    /// - Returns: rows. 커플이 없으면 빈 배열.
    func list(from: CalendarDate, to: CalendarDate) async throws -> [Schedule] {
        guard let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("schedules")
            .select()
            .eq("couple_id", value: coupleID)
            .lte("start_date", value: to.iso)
            .gte("end_date", value: from.iso)
            .execute()
            .value
    }

    /// 미완료 할 일 (`type='task' AND is_done=false AND start_date <= upTo`). 위젯 · 할 일 "남은 일" 탭 공용 기준.
    /// 반복 할 일은 미래 인스턴스가 미리 만들어져 있어 상한이 없으면 목록이 넘친다. 오래된 (밀린) 것부터 정렬.
    ///
    /// - Parameter upTo: 포함할 마지막 날짜 (`yyyy-MM-dd`, 보통 오늘).
    /// - Returns: 할 일 rows. 커플이 없으면 빈 배열.
    func listOpenTasks(upTo: String) async throws -> [Schedule] {
        guard let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("schedules")
            .select()
            .eq("couple_id", value: coupleID)
            .eq("type", value: "task")
            .eq("is_done", value: false)
            .lte("start_date", value: upTo)
            .order("start_date", ascending: true)
            .execute()
            .value
    }

    /// 완료된 할 일 전체 (`type='task' AND is_done=true`, #304 "끝낸 일" 탭). 날짜 상한 없음 — 미리 끝낸 미래 할 일도 포함.
    ///
    /// - Returns: 할 일 rows (최근 날짜 먼저). 커플이 없으면 빈 배열.
    func listDoneTasks() async throws -> [Schedule] {
        guard let coupleID = try await myCoupleID() else { return [] }
        return try await client.from("schedules")
            .select()
            .eq("couple_id", value: coupleID)
            .eq("type", value: "task")
            .eq("is_done", value: true)
            .order("start_date", ascending: false)
            .execute()
            .value
    }

    // MARK: - 생성 · 수정

    /// 새 스케줄 저장. 반복이 있으면 종료일까지 인스턴스를 전개해 한 시리즈로 batch insert 한다.
    ///
    /// - Parameter draft: 저장할 일정.
    /// - Returns: 대표 row id.
    @discardableResult
    func create(_ draft: ScheduleDraft) async throws -> UUID {
        let (coupleID, uid) = try await requireCoupleAndUser()
        if draft.repeat == .none {
            return try await insertSingle(draft, coupleID: coupleID, uid: uid)
        }
        return try await insertSeries(draft, coupleID: coupleID, uid: uid, seriesID: UUID())
    }

    /// 기존 스케줄 갱신 (시리즈 전체 대상). 편집한 인스턴스 id 를 되도록 유지한다.
    ///
    /// - 단일 → 단일: 그 row UPDATE (+ 반복 규칙 정리)
    /// - 단일 → 시리즈: 삭제 후 새 시리즈
    /// - 시리즈 → 단일: 시리즈 전체 삭제 후 단일 row
    /// - 시리즈 → 같은 규칙 시리즈: 시리즈 전체 metadata batch UPDATE
    /// - 시리즈 → 규칙 변경: 시리즈 전체 재생성 (is_done 초기화 감수)
    /// - 공개 → 비공개 전환은 UPDATE 대신 DELETE + INSERT — Realtime UPDATE 이벤트가 RLS 로 걸러져 파트너에게
    ///   안 가므로, 파트너가 DELETE 이벤트를 받도록 재생성한다.
    ///
    /// - Parameters:
    ///   - id: 편집한 row id.
    ///   - draft: 새 값.
    /// - Returns: 대표 row id (재생성되면 새 id).
    @discardableResult
    func update(id: UUID, draft: ScheduleDraft) async throws -> UUID {
        let (coupleID, uid) = try await requireCoupleAndUser()
        let oldSeriesID = draft.seriesID
        let oldRepeatRow = oldSeriesID == nil ? nil : try await repeatRow(scheduleID: id)
        let oldRepeat = oldRepeatRow?.rule ?? .none
        let oldEndDate = oldRepeatRow?.endsAt.flatMap { CalendarDate(iso: $0) }
        let oldIsPrivate = try await schedule(id: id)?.isPrivate ?? false
        let ruleChanged = oldRepeat != draft.repeat || oldEndDate != draft.repeatEndDate
        let privateTransition = !oldIsPrivate && draft.isPrivate

        switch (oldSeriesID, draft.repeat == .none) {
        case (nil, true) where !privateTransition:
            try await updateSingleRow(id: id, draft: draft, viewerID: uid)
            return id
        case (nil, true):
            try await deleteRow(id: id)
            return try await insertSingle(draft, coupleID: coupleID, uid: uid)
        case (nil, false):
            try await deleteRow(id: id)
            return try await insertSeries(draft, coupleID: coupleID, uid: uid, seriesID: UUID())
        case let (seriesID?, true):
            try await deleteSeries(id: seriesID)
            return try await insertSingle(draft, coupleID: coupleID, uid: uid)
        case let (seriesID?, false) where !ruleChanged && !privateTransition:
            try await client.from("schedules")
                .update(SchedulePatch(draft: draft, ownerKind: Self.ownerKindForStorage(draft, viewerID: uid), scope: .metadata))
                .eq("series_id", value: seriesID)
                .execute()
            return id
        case let (seriesID?, false):
            try await deleteSeries(id: seriesID)
            return try await insertSeries(draft, coupleID: coupleID, uid: uid, seriesID: UUID())
        }
    }

    /// "이 스케줄만" 저장 — 시리즈 인스턴스를 떼어 단독 row 로 만든다. 반복 규칙 변경은 무시한다.
    ///
    /// - Parameters:
    ///   - id: 편집한 row id.
    ///   - draft: 새 값.
    func updateOnlyThis(id: UUID, draft: ScheduleDraft) async throws {
        let viewerID = client.auth.currentUser?.id
        try await client.from("schedules")
            .update(SchedulePatch(draft: draft, ownerKind: Self.ownerKindForStorage(draft, viewerID: viewerID), scope: .detach))
            .eq("id", value: id)
            .execute()
        // 단독 인스턴스가 됐으니 자기 반복 규칙도 지운다.
        try await client.from("schedule_repeat_rules").delete().eq("schedule_id", value: id).execute()
    }

    /// "이후 모든 반복" 저장 — 현재 인스턴스 시작일 이후 시리즈 rows 에 반영한다.
    ///
    /// 규칙 · 종료일 · 시작/종료 날짜 · 비공개 전환이 바뀌면 미래 rows 를 지우고 같은 series_id 로 다시 전개한다.
    /// metadata 만 바뀌면 미래 rows 를 그 자리에서 batch UPDATE. 시리즈가 아니면 ``update(id:draft:)`` 로 위임.
    ///
    /// - Parameters:
    ///   - id: 편집한 row id.
    ///   - draft: 새 값.
    /// - Returns: 대표 row id.
    @discardableResult
    func updateThisAndFuture(id: UUID, draft: ScheduleDraft) async throws -> UUID {
        guard let oldRow = try await schedule(id: id) else { return id }
        guard let seriesID = oldRow.seriesID else { return try await update(id: id, draft: draft) }
        let (coupleID, uid) = try await requireCoupleAndUser()

        let cutoff = CalendarDate(iso: oldRow.startDate)
        let oldEndDate = CalendarDate(iso: oldRow.endDate)
        let oldRepeatRow = try await repeatRow(scheduleID: id)
        let oldRepeat = oldRepeatRow?.rule ?? .none
        let oldRepeatEnd = oldRepeatRow?.endsAt.flatMap { CalendarDate(iso: $0) }

        let ruleChanged = oldRepeat != draft.repeat || oldRepeatEnd != draft.repeatEndDate
        let needsRegen = ruleChanged || cutoff != draft.startDate || oldEndDate != draft.endDate
            || (!oldRow.isPrivate && draft.isPrivate)

        if !needsRegen {
            try await client.from("schedules")
                .update(SchedulePatch(draft: draft, ownerKind: Self.ownerKindForStorage(draft, viewerID: uid), scope: .metadata))
                .eq("series_id", value: seriesID)
                .gte("start_date", value: oldRow.startDate)
                .execute()
            return id
        }

        try await client.from("schedules").delete()
            .eq("series_id", value: seriesID)
            .gte("start_date", value: oldRow.startDate)
            .execute()
        if draft.repeat == .none {
            // 반복 해제 → 이 시점 이후는 단발성 row 하나로 (series_id 유지 안 함).
            return try await insertSingle(draft, coupleID: coupleID, uid: uid)
        }
        return try await insertSeries(draft, coupleID: coupleID, uid: uid, seriesID: seriesID)
    }

    // MARK: - 삭제 · 완료

    /// 이 row 만 삭제 (시리즈에 속해도 형제는 유지). `schedule_repeat_rules` 는 FK CASCADE.
    ///
    /// - Parameter id: schedules.id.
    func deleteOnlyThis(id: UUID) async throws {
        try await deleteRow(id: id)
    }

    /// "이후 모든 반복 삭제" — 같은 시리즈에서 시작일이 이 row 이상인 rows 를 지운다. 시리즈가 아니면 단일 삭제.
    ///
    /// - Parameter id: schedules.id.
    func deleteThisAndFuture(id: UUID) async throws {
        guard let row = try await schedule(id: id) else { return }
        guard let seriesID = row.seriesID else {
            try await deleteRow(id: id)
            return
        }
        try await client.from("schedules").delete()
            .eq("series_id", value: seriesID)
            .gte("start_date", value: row.startDate)
            .execute()
    }

    /// 할 일의 `is_done` 한 컬럼만 바꾼다.
    ///
    /// - Parameters:
    ///   - id: schedules.id.
    ///   - done: 완료 여부.
    func setTaskDone(id: UUID, done: Bool) async throws {
        try await client.from("schedules")
            .update(["is_done": done])
            .eq("id", value: id)
            .execute()
    }

    /// 디데이 milestone 을 캘린더에 반영한다 (#329). 항상 "전체 교체" — 기존 milestone 을 모두 지우고 새로 넣는다.
    /// 커플 단위 (`owner_kind='us'`) 종일 일정, `source='dday_milestone'` · `external_id=라벨`.
    /// 세션 · 커플이 없으면 아무것도 하지 않는다.
    ///
    /// - Parameter milestones: (라벨, 날짜). 빈 배열이면 삭제만.
    func replaceDdayMilestones(_ milestones: [(label: String, date: CalendarDate)]) async throws {
        guard let uid = client.auth.currentUser?.id, let coupleID = try await myCoupleID() else { return }
        try await client.from("schedules").delete()
            .eq("couple_id", value: coupleID)
            .eq("source", value: "dday_milestone")
            .execute()
        guard !milestones.isEmpty else { return }
        let payloads = milestones.map {
            ScheduleInsert(
                coupleID: coupleID, createdBy: uid, type: "schedule", ownerKind: "us", title: $0.label,
                startDate: $0.date.iso, endDate: $0.date.iso, allDay: true, startTime: nil, endTime: nil,
                isPrivate: false, seriesID: nil, reminderMinutesBefore: 5, reminderTime: "09:00:00",
                source: "dday_milestone", externalID: $0.label
            )
        }
        try await client.from("schedules").insert(payloads).execute()
    }

    // MARK: - 내부

    private func requireCoupleAndUser() async throws -> (UUID, UUID) {
        guard let uid = client.auth.currentUser?.id else { throw AuthError.sessionMissing }
        guard let coupleID = try await myCoupleID() else { throw SchedulesError.noCouple }
        return (coupleID, uid)
    }

    /// id 로 스케줄 한 건. 없거나 RLS 로 안 보이면 (삭제 · 다른 커플) nil.
    ///
    /// - Parameter id: schedules.id.
    /// - Returns: 스케줄 row.
    func schedule(id: UUID) async throws -> Schedule? {
        let rows: [Schedule] = try await client.from("schedules").select().eq("id", value: id).limit(1).execute().value
        return rows.first
    }

    private func repeatRow(scheduleID: UUID) async throws -> RepeatRuleRow? {
        let rows: [RepeatRuleRow] = try await client.from("schedule_repeat_rules")
            .select()
            .eq("schedule_id", value: scheduleID)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    private func insertSingle(_ draft: ScheduleDraft, coupleID: UUID, uid: UUID) async throws -> UUID {
        let inserted: Schedule = try await client.from("schedules")
            .insert(ScheduleInsert(draft: draft, coupleID: coupleID, createdBy: uid, seriesID: nil))
            .select()
            .single()
            .execute()
            .value
        try await applyRepeatRule(scheduleID: inserted.id, rule: draft.repeat, endDate: draft.repeatEndDate)
        return inserted.id
    }

    private func insertSeries(_ draft: ScheduleDraft, coupleID: UUID, uid: UUID, seriesID: UUID) async throws -> UUID {
        let occurrences = try Self.expandOccurrences(draft)
        guard !occurrences.isEmpty else { throw SchedulesError.emptySeries }
        let payloads = occurrences.map { occurrence in
            var payload = ScheduleInsert(draft: draft, coupleID: coupleID, createdBy: uid, seriesID: seriesID)
            payload.startDate = occurrence.start.iso
            payload.endDate = occurrence.end.iso
            return payload
        }
        let inserted: [Schedule] = try await client.from("schedules").insert(payloads).select().execute().value
        let repeatRows = inserted.compactMap { RepeatRuleRow(rule: draft.repeat, scheduleID: $0.id, endDate: draft.repeatEndDate) }
        if !repeatRows.isEmpty {
            try await client.from("schedule_repeat_rules").insert(repeatRows).execute()
        }
        guard let first = inserted.first else { throw SchedulesError.emptySeries }
        return first.id
    }

    private func updateSingleRow(id: UUID, draft: ScheduleDraft, viewerID: UUID) async throws {
        try await client.from("schedules")
            .update(SchedulePatch(draft: draft, ownerKind: Self.ownerKindForStorage(draft, viewerID: viewerID), scope: .full))
            .eq("id", value: id)
            .execute()
        try await applyRepeatRule(scheduleID: id, rule: draft.repeat, endDate: draft.repeatEndDate)
    }

    /// 반복 없음이면 규칙 삭제, 아니면 upsert (`schedule_id` 가 PK 라 idempotent).
    private func applyRepeatRule(scheduleID: UUID, rule: RepeatRule, endDate: CalendarDate?) async throws {
        guard let row = RepeatRuleRow(rule: rule, scheduleID: scheduleID, endDate: endDate) else {
            if rule == .none {
                try await client.from("schedule_repeat_rules").delete().eq("schedule_id", value: scheduleID).execute()
            }
            return
        }
        try await client.from("schedule_repeat_rules").upsert(row).execute()
    }

    private func deleteRow(id: UUID) async throws {
        try await client.from("schedules").delete().eq("id", value: id).execute()
    }

    private func deleteSeries(id seriesID: UUID) async throws {
        try await client.from("schedules").delete().eq("series_id", value: seriesID).execute()
    }

    /// 보는 사람 관점 owner → DB (만든 사람 관점). 파트너가 만든 걸 내가 편집해 저장하면 me ↔ partner 를 바꾼다.
    ///
    /// - Parameters:
    ///   - draft: 편집한 일정 (`createdBy` 가 원본 생성자).
    ///   - viewerID: 지금 유저.
    /// - Returns: 저장할 `owner_kind`.
    static func ownerKindForStorage(_ draft: ScheduleDraft, viewerID: UUID?) -> String {
        let viewerOwner = draft.owner.dbValue
        guard draft.owner != .us, let createdBy = draft.createdBy, let viewerID, createdBy != viewerID else { return viewerOwner }
        switch draft.owner {
        case .me: return "partner"
        case .partner: return "me"
        case .us: return viewerOwner
        }
    }

    /// 반복 규칙 + 종료일 → 인스턴스 (시작, 끝) 목록. 각 인스턴스는 원본과 같은 기간 (끝 - 시작) 을 유지한다.
    /// 최대 ``maxSeriesInstances`` 개.
    ///
    /// - Parameter draft: 반복이 지정된 일정.
    /// - Returns: 인스턴스 목록.
    /// - Throws: 종료일이 없거나 시작일보다 앞이면 ``SchedulesError/invalidRepeatEnd``.
    static func expandOccurrences(_ draft: ScheduleDraft) throws -> [(start: CalendarDate, end: CalendarDate)] {
        guard let until = draft.repeatEndDate, draft.startDate <= until else { throw SchedulesError.invalidRepeatEnd }
        let start = draft.startDate
        let duration = start.days(until: draft.endDate)
        var result: [(start: CalendarDate, end: CalendarDate)] = []
        func emit(_ s: CalendarDate) { result.append((s, s.adding(days: duration))) }

        let matches: ((CalendarDate) -> Bool)?
        switch draft.repeat {
        case .none: matches = nil
        case .daily: matches = { _ in true }
        case let .weekly(days):
            if days.isEmpty {
                emit(start)  // 요일 미선택 방어 — 단발성 저장
                matches = nil
            } else {
                matches = { days.contains($0.weekday) }
            }
        case let .monthly(day): matches = { $0.day == day }
        case let .yearly(month, day): matches = { $0.month == month && $0.day == day }
        }
        if let matches {
            var cursor = start
            while cursor <= until && result.count < maxSeriesInstances {
                if matches(cursor) { emit(cursor) }
                cursor = cursor.adding(days: 1)
            }
        }
        return result
    }
}

/// 일정 저장 실패 사유.
enum SchedulesError: LocalizedError {
    /// 커플에 속하지 않은 유저가 저장 시도.
    case noCouple
    /// 반복 종료일이 없거나 시작일보다 앞.
    case invalidRepeatEnd
    /// 반복 규칙이 종료일 안에 만드는 인스턴스가 없음.
    case emptySeries

    var errorDescription: String? {
        switch self {
        case .noCouple: "커플 정보를 찾지 못했어요"
        case .invalidRepeatEnd: "반복 종료일을 확인해 주세요"
        case .emptySeries: "반복 규칙에 맞는 날짜가 없어요"
        }
    }
}

// MARK: - Row ↔ draft

extension Schedule {
    /// 서버 row → 편집 draft. `owner_kind` 를 보는 사람 관점으로 바꾸고, 원본 `created_by` 는 draft 에 남긴다.
    ///
    /// - Parameters:
    ///   - rule: 별도로 조회한 반복 규칙.
    ///   - repeatEnd: 반복 종료일.
    ///   - viewerID: 보는 유저 id.
    /// - Returns: 편집 draft.
    fileprivate func toDraft(rule: RepeatRule, repeatEnd: CalendarDate?, viewerID: UUID?) -> ScheduleDraft {
        let start = CalendarDate(iso: startDate) ?? .today
        return ScheduleDraft(
            title: title,
            startDate: start,
            endDate: CalendarDate(iso: endDate) ?? start,
            type: type == "task" ? .task : .schedule,
            allDay: allDay,
            startTime: startTime.map { String($0.prefix(5)) },
            endTime: endTime.map { String($0.prefix(5)) },
            repeat: rule,
            repeatEndDate: repeatEnd,
            reminderMinutesBefore: reminderMinutesBefore,
            reminderTime: String(reminderTime.prefix(5)),
            owner: ScheduleOwner(rawValue: ownerKind(forViewer: viewerID)) ?? .us,
            isPrivate: isPrivate,
            createdBy: createdBy,
            seriesID: seriesID,
            source: source,
            externalID: externalID
        )
    }
}

// MARK: - 요청 body

/// `couple_members` 에서 couple_id 만.
private struct CoupleMemberRow: Decodable {
    let coupleID: UUID

    enum CodingKeys: String, CodingKey {
        case coupleID = "couple_id"
    }
}

/// INSERT body. id · is_done · created_at 은 서버 DEFAULT 로 채우도록 뺀다. nil 은 키 생략 (= DB 기본값 NULL).
///
/// 예외: `reminder_minutes_before` 는 DB 기본값이 5 라 nil (알림 없음) 을 명시적 NULL 로 보낸다 (#504).
struct ScheduleInsert: Encodable, Sendable {
    let coupleID: UUID
    let createdBy: UUID
    let type: String
    let ownerKind: String
    let title: String
    var startDate: String
    var endDate: String
    let allDay: Bool
    let startTime: String?
    let endTime: String?
    let isPrivate: Bool
    let seriesID: UUID?
    let reminderMinutesBefore: Int?
    let reminderTime: String
    let source: String
    let externalID: String?

    enum CodingKeys: String, CodingKey {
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
        case isPrivate = "is_private"
        case seriesID = "series_id"
        case reminderMinutesBefore = "reminder_minutes_before"
        case reminderTime = "reminder_time"
        case source
        case externalID = "external_id"
    }

    /// 필드별 생성자.
    init(
        coupleID: UUID, createdBy: UUID, type: String, ownerKind: String, title: String,
        startDate: String, endDate: String, allDay: Bool, startTime: String?, endTime: String?,
        isPrivate: Bool, seriesID: UUID?, reminderMinutesBefore: Int?, reminderTime: String,
        source: String, externalID: String?
    ) {
        self.coupleID = coupleID
        self.createdBy = createdBy
        self.type = type
        self.ownerKind = ownerKind
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.allDay = allDay
        self.startTime = startTime
        self.endTime = endTime
        self.isPrivate = isPrivate
        self.seriesID = seriesID
        self.reminderMinutesBefore = reminderMinutesBefore
        self.reminderTime = reminderTime
        self.source = source
        self.externalID = externalID
    }

    /// draft → INSERT body. 신규 저장은 항상 `source = internal` (Kotlin 과 같음 — Outlook 신규 생성은 앱 밖에서).
    ///
    /// - Parameters:
    ///   - draft: 저장할 일정.
    ///   - coupleID: 내 커플.
    ///   - createdBy: 지금 유저 (RLS 가 `created_by = auth.uid()` 요구).
    ///   - seriesID: 반복 시리즈 id.
    init(draft: ScheduleDraft, coupleID: UUID, createdBy: UUID, seriesID: UUID?) {
        self.init(
            coupleID: coupleID, createdBy: createdBy, type: draft.type.dbValue, ownerKind: draft.owner.dbValue,
            title: draft.title, startDate: draft.startDate.iso, endDate: draft.endDate.iso, allDay: draft.allDay,
            startTime: draft.startTimeForDB, endTime: draft.endTimeForDB, isPrivate: draft.isPrivate,
            seriesID: seriesID, reminderMinutesBefore: draft.reminderMinutesBefore,
            reminderTime: "\(draft.reminderTime):00", source: "internal", externalID: nil
        )
    }

    /// nil 은 키를 생략하되, `reminder_minutes_before` 만은 nil 이어도 `null` 로 보낸다 (DB 기본값 5 회피).
    ///
    /// - Parameter encoder: 인코더.
    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(coupleID, forKey: .coupleID)
        try c.encode(createdBy, forKey: .createdBy)
        try c.encode(type, forKey: .type)
        try c.encode(ownerKind, forKey: .ownerKind)
        try c.encode(title, forKey: .title)
        try c.encode(startDate, forKey: .startDate)
        try c.encode(endDate, forKey: .endDate)
        try c.encode(allDay, forKey: .allDay)
        try c.encodeIfPresent(startTime, forKey: .startTime)
        try c.encodeIfPresent(endTime, forKey: .endTime)
        try c.encode(isPrivate, forKey: .isPrivate)
        try c.encodeIfPresent(seriesID, forKey: .seriesID)
        try c.encode(reminderMinutesBefore, forKey: .reminderMinutesBefore)  // nil → null
        try c.encode(reminderTime, forKey: .reminderTime)
        try c.encode(source, forKey: .source)
        try c.encodeIfPresent(externalID, forKey: .externalID)
    }
}

/// UPDATE body. 시각 컬럼은 종일 · 할 일이면, 알림은 "알림 없음" 이면 명시적으로 NULL 을 보내야 해서 직접 인코딩한다.
struct SchedulePatch: Encodable, Sendable {
    /// 갱신할 컬럼 범위.
    enum Scope: Sendable {
        /// 날짜 포함 전체 (단일 row).
        case full
        /// 날짜 포함 전체 + `series_id = NULL` (시리즈에서 떼기).
        case detach
        /// 날짜 제외 metadata (시리즈 batch — 인스턴스마다 날짜가 다르므로).
        case metadata
    }

    let draft: ScheduleDraft
    let ownerKind: String
    let scope: Scope

    enum CodingKeys: String, CodingKey {
        case type
        case ownerKind = "owner_kind"
        case title
        case startDate = "start_date"
        case endDate = "end_date"
        case allDay = "all_day"
        case startTime = "start_time"
        case endTime = "end_time"
        case isPrivate = "is_private"
        case reminderMinutesBefore = "reminder_minutes_before"
        case reminderTime = "reminder_time"
        case seriesID = "series_id"
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(draft.type.dbValue, forKey: .type)
        try c.encode(ownerKind, forKey: .ownerKind)
        try c.encode(draft.title, forKey: .title)
        if scope != .metadata {
            try c.encode(draft.startDate.iso, forKey: .startDate)
            try c.encode(draft.endDate.iso, forKey: .endDate)
        }
        try c.encode(draft.allDay, forKey: .allDay)
        try c.encode(draft.startTimeForDB, forKey: .startTime)  // nil → NULL
        try c.encode(draft.endTimeForDB, forKey: .endTime)
        try c.encode(draft.isPrivate, forKey: .isPrivate)
        try c.encode(draft.reminderMinutesBefore, forKey: .reminderMinutesBefore)  // nil (알림 없음) → NULL
        try c.encode("\(draft.reminderTime):00", forKey: .reminderTime)
        if scope == .detach {
            try c.encodeNil(forKey: .seriesID)
        }
    }
}

/// `schedule_repeat_rules` row. CHECK 제약은 서버가 검증한다.
private struct RepeatRuleRow: Codable, Sendable {
    let scheduleID: UUID
    /// `daily` | `weekly` | `monthly` | `yearly`.
    let kind: String
    var weeklyDays: Int?
    var monthlyDay: Int?
    var yearlyMonth: Int?
    var yearlyDay: Int?
    var endsAt: String?

    enum CodingKeys: String, CodingKey {
        case scheduleID = "schedule_id"
        case kind
        case weeklyDays = "weekly_days"
        case monthlyDay = "monthly_day"
        case yearlyMonth = "yearly_month"
        case yearlyDay = "yearly_day"
        case endsAt = "ends_at"
    }

    /// 규칙 → row. `.none` 과 요일 없는 매주는 nil (weekly_days NOT NULL CHECK 위배 방지).
    ///
    /// - Parameters:
    ///   - rule: 반복 규칙.
    ///   - scheduleID: 붙일 schedules.id.
    ///   - endDate: 반복 종료일.
    init?(rule: RepeatRule, scheduleID: UUID, endDate: CalendarDate?) {
        self.scheduleID = scheduleID
        self.endsAt = endDate?.iso
        switch rule {
        case .none:
            return nil
        case .daily:
            kind = "daily"
        case let .weekly(days):
            guard !days.isEmpty else { return nil }
            kind = "weekly"
            weeklyDays = days.reduce(0) { $0 | (1 << $1.mondayBasedIndex) }
        case let .monthly(day):
            kind = "monthly"
            monthlyDay = day
        case let .yearly(month, day):
            kind = "yearly"
            yearlyMonth = month
            yearlyDay = day
        }
    }

    /// row → 규칙. 알 수 없는 kind 는 `.none`.
    var rule: RepeatRule {
        switch kind {
        case "daily": .daily
        case "weekly":
            .weekly(Set(Weekday.allCases.filter { (weeklyDays ?? 0) & (1 << $0.mondayBasedIndex) != 0 }))
        case "monthly": .monthly(day: monthlyDay ?? 1)
        case "yearly": .yearly(month: yearlyMonth ?? 1, day: yearlyDay ?? 1)
        default: .none
        }
    }
}

private extension ScheduleDraft {
    /// 화면은 `"HH:mm"`, Postgres TIME 은 `"HH:mm:ss"`. 종일 · 할 일은 nil.
    var startTimeForDB: String? { showsTimeRows ? startTime.map { "\($0):00" } : nil }
    var endTimeForDB: String? { showsTimeRows ? endTime.map { "\($0):00" } : nil }
}

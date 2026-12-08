import Foundation
import Observation

/// 일정 등록 · 수정 화면 상태. Kotlin `CreateScheduleViewModel.kt` · `CreateScheduleRoute.kt` 이식.
///
/// - 신규: 라우트의 날짜 · 종류로 draft 를 즉시 만든다.
/// - 편집: id 로 DB 에서 draft 를 읽는다 (화면 진입마다 새로 — 저장 직후 다시 열어도 최신 값).
@MainActor
@Observable
final class CreateScheduleModel {

    /// 화면 단계.
    enum Phase: Equatable {
        /// 편집 대상 조회 중.
        case loading
        /// 편집 가능.
        case ready
        /// 편집 대상을 읽지 못함 (삭제됐거나 네트워크 오류).
        case failed
    }

    /// 편집할 일정 id. nil 이면 신규.
    let scheduleID: UUID?
    /// 편집 중인 값.
    var draft: ScheduleDraft
    /// 화면 진입 시점 원본 (편집). 권한 판정 · Outlook 반영 (#455) 기준.
    private(set) var original: ScheduleDraft?
    private(set) var phase: Phase
    private(set) var saving = false
    private(set) var deleting = false
    /// 저장 · 삭제 실패 안내. nil 이면 없음.
    var errorMessage: String?
    /// 반복 종료일을 직접 골랐거나 기존 반복의 종료일을 이어받았는지 (#471 · #504).
    /// false 면 반복 종류 · 시작일이 바뀔 때 종료일을 종류별 기본값으로 다시 채운다.
    private(set) var repeatEndChosen = false

    /// 수정 모드 여부.
    var editing: Bool { scheduleID != nil }

    /// 반복 시리즈 인스턴스 편집 — 저장 · 삭제 시 범위를 묻는다.
    var isSeriesEdit: Bool { editing && original?.seriesID != nil }

    /// 편집 가능 여부. 화면 진입 시점의 원본 owner 로만 정한다 — 편집 중 owner 를 바꿔도 화면이 잠기지 않도록.
    var canEdit: Bool { !editing || (original?.isEditableByCurrentUser ?? true) }

    @ObservationIgnored private let repository: SchedulesRepository

    /// - Parameters:
    ///   - scheduleID: 편집할 일정 id. nil 이면 신규.
    ///   - initialDate: 신규 seed 날짜. nil 이면 오늘.
    ///   - initialType: 신규 seed 종류. nil 이면 일정.
    ///   - repository: 일정 Repository.
    init(
        scheduleID: UUID?,
        initialDate: Date?,
        initialType: ScheduleEntryType?,
        repository: SchedulesRepository = SchedulesRepository()
    ) {
        self.scheduleID = scheduleID
        self.repository = repository
        let date = initialDate.map { CalendarDate($0) } ?? .today
        self.draft = ScheduleDraft(startDate: date, endDate: date, type: initialType.map(ScheduleType.init) ?? .schedule)
        self.phase = scheduleID == nil ? .ready : .loading
    }

    /// 편집 대상을 DB 에서 읽는다. 신규면 no-op.
    func load() async {
        guard let scheduleID else { return }
        if original == nil { phase = .loading }
        do {
            let loaded = try await withMinLoadingDuration { try await repository.draft(id: scheduleID) }
            guard let loaded else {
                phase = original == nil ? .failed : .ready
                return
            }
            original = loaded
            draft = loaded
            repeatEndChosen = loaded.repeat != .none && loaded.repeatEndDate != nil
            phase = .ready
        } catch {
            if Task.isCancelled { return }
            print("[Schedule] draft(\(scheduleID)) 실패: \(error)")
            if original == nil { phase = .failed }
        }
    }

    /// 반복 종류를 고른다 (반복 메뉴 피커, #504).
    ///
    /// - Parameter kind: 고른 종류.
    func selectRepeat(_ kind: RepeatKind) {
        draft.selectRepeat(kind, keepsEndDate: repeatEndChosen)
    }

    /// 반복 종료일을 직접 고른다. 이후 종류 · 시작일이 바뀌어도 이 날짜를 유지한다.
    ///
    /// - Parameter date: 고른 종료일 (반복 범위 안으로 맞춘다).
    func selectRepeatEnd(_ date: CalendarDate) {
        guard draft.repeat != .none else { return }
        draft.repeatEndDate = draft.clampedRepeatEnd(date)
        repeatEndChosen = true
    }

    /// 시작일을 바꾼다. 종료일 · 반복 규칙 · 반복 종료일을 함께 맞춘다 (``ScheduleDraft/moveStartDate(to:keepsRepeatEndDate:)``).
    ///
    /// - Parameter start: 새 시작일.
    func moveStartDate(to start: CalendarDate) {
        draft.moveStartDate(to: start, keepsRepeatEndDate: repeatEndChosen)
    }

    /// 신규 · 편집 겸용 저장.
    ///
    /// - Parameter scope: 시리즈 인스턴스 편집일 때만 의미. 신규 · 단일 편집은 nil.
    /// - Returns: 성공 여부.
    func save(scope: SeriesEditScope? = nil) async -> Bool {
        guard !saving, !deleting else { return false }
        saving = true
        defer { saving = false }
        do {
            switch (scheduleID, scope) {
            case (nil, _): try await repository.create(draft)
            case let (id?, .onlyThis): try await repository.updateOnlyThis(id: id, draft: draft)
            case let (id?, .thisAndFuture): try await repository.updateThisAndFuture(id: id, draft: draft)
            case let (id?, nil): try await repository.update(id: id, draft: draft)
            }
            print("[Schedule] \(editing ? "수정" : "저장") 성공 (scope=\(String(describing: scope)))")
            // 재택 미러 (#455) 면 원본 Outlook 일정의 날짜 · 시각도 반영 (Kotlin `pushEdit`). 실패해도 화면 흐름은 계속.
            if let original, original.source == "outlook", let externalID = original.externalID {
                OutlookSyncService.writeBackEdit(
                    externalId: externalID,
                    previousDate: original.startDate.iso,
                    newDate: draft.startDate.iso,
                    startTime: draft.allDay ? nil : draft.startTime,
                    endTime: draft.allDay ? nil : draft.endTime
                )
            }
            WidgetSync.requestRefresh()
            return true
        } catch {
            print("[Schedule] \(editing ? "수정" : "저장") 실패: \(error)")
            errorMessage = (error as? SchedulesError)?.errorDescription ?? "저장하지 못했어요. 잠시 후 다시 시도해 주세요."
            return false
        }
    }

    /// 삭제.
    ///
    /// - Parameter scope: 시리즈 인스턴스일 때 범위. nil · `.onlyThis` 면 이 row 만, `.thisAndFuture` 면 이후 시리즈 전체.
    /// - Returns: 성공 여부.
    func delete(scope: SeriesEditScope? = nil) async -> Bool {
        guard let scheduleID, !saving, !deleting else { return false }
        deleting = true
        defer { deleting = false }
        do {
            if scope == .thisAndFuture {
                try await repository.deleteThisAndFuture(id: scheduleID)
            } else {
                try await repository.deleteOnlyThis(id: scheduleID)
            }
            print("[Schedule] 삭제 성공: \(scheduleID) (scope=\(String(describing: scope)))")
            // 재택 미러 (#455) 면 원본 Outlook 일정도 삭제 (Kotlin `pushDelete`).
            if let original, original.source == "outlook", let externalID = original.externalID {
                OutlookSyncService.writeBackDelete(externalId: externalID)
            }
            WidgetSync.requestRefresh()
            return true
        } catch {
            print("[Schedule] 삭제 실패: \(error)")
            errorMessage = "삭제하지 못했어요. 잠시 후 다시 시도해 주세요."
            return false
        }
    }
}

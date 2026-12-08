import Foundation

/// 그 날의 스케줄 rows → 타임라인 항목 (#547). 날짜 상세 목록과 같은 rows (``MainModel/loadDayDetail(_:)``) 에서 만든다.
///
/// - 일정: 시간 있는 것만 (종일 제외). 전날부터 이어지면 시작 0, 다음 날로 넘어가면 종료 1440 으로 잘라 넘긴다.
///   전날에 시작해 이 날 0시 정각에 끝나는 일정은 이 날에 걸친 시간이 없어 뺀다.
/// - 할 일: 알림이 켜진 것 (`reminder_enabled == true`) 만, 알림 시각 (`reminder_time`) 한 점 (종료 nil) (#548).
///   「알림 없음」 할 일은 시각이 없는 것과 같아 목록 보기에만 둔다. 완료 여부는 보지 않는다.
/// - 작성자: 목록과 같은 규칙 (``Schedule/ownerKind(forViewer:)`` → ``DayOwner``).
/// - id: row id. 반복 일정은 회차마다 row 가 따로 materialize 되므로 (``SchedulesRepository``) 회차별로 고유하다.
///   탭하면 ``scheduleID(of:)`` 로 되돌려 목록과 같은 편집 화면을 연다.
/// - 순서: 시작 분 오름차순, 같으면 입력 순서.
enum TimelineItemMapper {

    /// 하루 분 수.
    static let minutesPerDay = 1440

    /// rows → 타임라인 항목.
    ///
    /// - Parameters:
    ///   - rows: 그 날과 겹치는 스케줄.
    ///   - date: 상세 날짜.
    ///   - viewerID: 보는 유저 id. nil 이면 owner 변환 안 함 (목록과 같다).
    /// - Returns: 시작 분 오름차순 항목.
    static func items(_ rows: [Schedule], date: CalendarDate, viewerID: UUID?) -> [TimelineItem] {
        var indexed: [(index: Int, item: TimelineItem)] = []
        for (index, row) in rows.enumerated() {
            if let item = item(row, date: date, viewerID: viewerID) {
                indexed.append((index, item))
            }
        }
        indexed.sort { a, b in
            if a.item.startMinute != b.item.startMinute { return a.item.startMinute < b.item.startMinute }
            return a.index < b.index
        }
        return indexed.map(\.item)
    }

    /// 타임라인 항목 id → 스케줄 id (편집 화면 진입용).
    ///
    /// - Parameter item: 탭한 항목.
    /// - Returns: 스케줄 id. 형식이 맞지 않으면 nil.
    static func scheduleID(of item: TimelineItem) -> UUID? {
        UUID(uuidString: item.id)
    }

    /// row 한 개 → 항목. 타임라인에 올리지 않는 row 면 nil.
    ///
    /// - Parameters:
    ///   - row: 스케줄.
    ///   - date: 상세 날짜.
    ///   - viewerID: 보는 유저 id.
    /// - Returns: 항목 또는 nil.
    static func item(_ row: Schedule, date: CalendarDate, viewerID: UUID?) -> TimelineItem? {
        guard let startDate = CalendarDate(iso: row.startDate),
              let endDate = CalendarDate(iso: row.endDate),
              startDate <= date, date <= max(startDate, endDate) else { return nil }
        let owner = TimelineOwner(DayOwner(kind: row.ownerKind(forViewer: viewerID)))

        if row.type == "task" {
            guard row.reminderEnabled, let minute = minuteOfDay(row.reminderTime) else { return nil }
            return TimelineItem(id: row.id.uuidString, kind: .todo, title: row.title, owner: owner, startMinute: minute, endMinute: nil)
        }

        guard !row.allDay else { return nil }
        let start: Int
        if startDate < date {
            start = 0
        } else {
            guard let minute = minuteOfDay(row.startTime) else { return nil }
            start = minute
        }
        var end: Int? = endDate > date ? minutesPerDay : minuteOfDay(row.endTime)
        // 전날부터 이어져 이 날 0시 정각에 끝나면 이 날에 걸친 시간이 없다.
        if startDate < date, end == 0 { return nil }
        // 종료가 시작보다 앞서는 잘못된 데이터는 종료 없는 일정으로 본다.
        if let e = end, e < start { end = nil }
        return TimelineItem(id: row.id.uuidString, kind: .event, title: row.title, owner: owner, startMinute: start, endMinute: end)
    }

    /// `HH:MM[:SS]` → 0시 기준 분 (0...1439). 형식이 맞지 않으면 nil.
    ///
    /// - Parameter time: DB 시각 문자열.
    /// - Returns: 분 또는 nil.
    static func minuteOfDay(_ time: String?) -> Int? {
        guard let time else { return nil }
        let parts = time.split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }
}

extension TimelineOwner {
    /// 목록 소유자 태그 → 타임라인 작성자.
    ///
    /// - Parameter owner: 목록 소유자 태그.
    init(_ owner: DayOwner) {
        switch owner {
        case .me: self = .me
        case .partner: self = .partner
        case .us: self = .us
        }
    }
}

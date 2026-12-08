import SwiftUI

/// 스케줄 rows → 캘린더 chip · 날짜 상세. Kotlin `ScheduleMapping.kt` 이식.
enum ScheduleMapping {

    /// rows → 날짜 상세 (할 일 · 시각 일정 · 종일 일정 + 타임라인 항목). 시각 일정은 원본 `HH:MM:SS` 로 오름차순 정렬
    /// (표시 문자열 "오후 12:00" < "오후 01:00" 은 사전식 정렬이 뒤집히므로).
    ///
    /// - Parameters:
    ///   - rows: 그날과 겹치는 스케줄.
    ///   - date: 상세 날짜.
    ///   - viewerID: 보는 유저 id. nil 이면 owner 변환 안 함 · 완료 토글 비활성.
    /// - Returns: 날짜 상세.
    static func dayDetail(_ rows: [Schedule], date: CalendarDate, viewerID: UUID?) -> DayDetail {
        var detail = DayDetail(date: date)
        // nil 은 뒤로 (stable) — Swift sort 는 stable 하지 않아 원래 순서를 키로 함께 쓴다.
        let sorted = rows.enumerated().sorted { a, b in
            switch (a.element.startTime, b.element.startTime) {
            case let (x?, y?): x == y ? a.offset < b.offset : x < y
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): a.offset < b.offset
            }
        }.map(\.element)

        for row in sorted {
            let owner = DayOwner(kind: row.ownerKind(forViewer: viewerID))
            // 디데이 milestone (#329) · 생일 자동 등록 (#334) 은 노출만 하고 편집 진입은 막는다.
            let systemManaged = row.source == "dday_milestone" || row.birthdayUID != nil
            if row.type == "task" {
                detail.tasks.append(DayTask(
                    id: row.id, title: row.title, isDone: row.isDone, owner: owner,
                    createdByMe: viewerID != nil && row.createdBy == viewerID
                ))
            } else if row.allDay {
                detail.allDaySchedules.append(AllDaySchedule(id: row.id, title: row.title, owner: owner, readOnly: systemManaged))
            } else {
                detail.timedSchedules.append(TimedSchedule(
                    id: row.id,
                    startTime: HourMinuteText.koreanClock(row.startTime) ?? "",
                    endTime: HourMinuteText.koreanClock(row.endTime),
                    title: row.title,
                    owner: owner
                ))
            }
        }
        detail.timelineItems = TimelineItemMapper.items(rows, date: date, viewerID: viewerID)
        return detail
    }

    /// rows → 날짜별 chip. 일정이 걸친 [start, end] 의 모든 날짜에 chip 을 단다.
    /// 디데이 milestone 은 기념일 chip (셀에서는 🎂 뱃지) 으로, 색은 커플 Us 색에서 파생한다 (#329).
    ///
    /// - Parameters:
    ///   - rows: 스케줄.
    ///   - ownerColors: 소유자 색.
    ///   - viewerID: 보는 유저 id.
    /// - Returns: 날짜 → 셀 정보.
    static func calendarEntries(_ rows: [Schedule], ownerColors: OwnerColors, viewerID: UUID?) -> CalendarEntries {
        var out: [CalendarDate: [CalendarEvent]] = [:]
        for row in rows {
            guard let start = CalendarDate(iso: row.startDate), let end = CalendarDate(iso: row.endDate) else { continue }
            let resolved = row.ownerKind(forViewer: viewerID)
            let isMilestone = row.source == "dday_milestone"
            let event = CalendarEvent(
                label: row.title,
                type: isMilestone ? .anniversary : .personal,
                tint: isMilestone ? ownerColors.us : ownerColors.color(for: resolved),
                id: row.id.uuidString,
                owner: DayOwner(kind: resolved)
            )
            var d = start
            // 잘못된 데이터 (end < start) 에도 무한 루프가 없도록 상한을 둔다.
            var guardCount = 0
            while d <= end && guardCount < 3700 {
                out[d, default: []].append(event)
                d = d.adding(days: 1)
                guardCount += 1
            }
        }
        return out.mapValues { CalendarDayEntry(events: $0) }
    }
}

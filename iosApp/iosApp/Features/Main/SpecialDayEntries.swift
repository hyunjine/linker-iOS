import Foundation

/// 특일 (공휴일 · 절기) · 기념일 → 캘린더 chip. Kotlin `SpecialDayEntries.kt` · `AnniversaryEntries.kt` 이식.
enum SpecialDayEntries {

    /// 한 해의 공휴일 · 절기를 병렬로 받아 하나의 맵으로 합친다. 같은 날짜에 여러 종류면 events 를 이어 붙인다.
    /// 실패한 종류는 조용히 빠진다 (저장소가 오류를 삼킨다).
    ///
    /// - Parameters:
    ///   - year: 연도.
    ///   - repository: 특일 캐시.
    ///   - refresh: true 면 캐시가 있어도 서버에서 다시 받는다. 실패하면 캐시 값을 쓴다.
    /// - Returns: 날짜 → 셀 정보.
    static func load(year: Int, repository: SpecialDayRepository = .shared, refresh: Bool = false) async -> CalendarEntries {
        async let holidays = repository.year(year, kind: .holiday, refresh: refresh)
        async let solarTerms = repository.year(year, kind: .solarTerm, refresh: refresh)
        let fetched: [(SpecialDayKind, [SpecialDay])] = [(.holiday, await holidays), (.solarTerm, await solarTerms)]
        var out: CalendarEntries = [:]
        for (kind, days) in fetched {
            for day in days where kind.includeAll || day.isHoliday {
                guard let date = day.date else { continue }
                let event = CalendarEvent(label: day.dateName, type: kind == .holiday ? .holiday : .season)
                out[date, default: CalendarDayEntry()].events.append(event)
            }
        }
        return out
    }

    /// 기념일 목록을 `year` 에 표시할 chip 으로 펼친다.
    ///
    /// - 매년 반복: 원본 (월, 일) 을 `year` 로 옮긴다. 2/29 는 평년에 건너뛴다.
    /// - 단발성: 원본 연도가 `year` 일 때만.
    /// - 라벨: 매년 반복이고 `year` 가 기준 연도보다 뒤면 `"제목 · N주년"`, 아니면 제목만.
    ///
    /// - Parameters:
    ///   - anniversaries: 기념일 rows.
    ///   - year: 표시 연도.
    /// - Returns: 날짜 → 셀 정보.
    static func anniversaries(_ anniversaries: [Anniversary], year: Int) -> CalendarEntries {
        var out: CalendarEntries = [:]
        for row in anniversaries {
            guard let base = CalendarDate(iso: row.date) else { continue }
            let display: CalendarDate?
            if row.repeatYearly {
                display = CalendarDate(validYear: year, month: base.month, day: base.day)
            } else {
                display = base.year == year ? base : nil
            }
            guard let display else { continue }
            let n = year - base.year
            let label = row.repeatYearly && n >= 1 ? "\(row.title) · \(n)주년" : row.title
            let event = CalendarEvent(label: label, type: .anniversary, id: "anniv:\(row.id.uuidString):\(year)")
            out[display, default: CalendarDayEntry()].events.append(event)
        }
        return out
    }
}

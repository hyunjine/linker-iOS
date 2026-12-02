import SwiftUI

/// 메인 (캘린더) 화면. Kotlin `MainScreen.kt` · `MainRoute.kt` 이식.
///
/// 상단 바 (메뉴 · `YYYY. M ⌄` · 알림 · 검색) + 요일 헤더 + 좌우로 넘기는 6주 월 그리드.
/// 셀 탭 → 날짜 상세 시트, 길게 누르기 → 그 날짜로 일정 추가 (iOS 캘린더 관습). 제목 탭 → 연 · 월 선택.
/// 상태는 메인 셸이 environment 로 주는 ``MainModel`` 이 갖는다.
struct MainView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var model
    @Environment(SessionManager.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    /// 페이저 기준 달 (진입 시 이번 달). 페이지 id = 기준 달로부터의 개월 수.
    @State private var anchor = YearMonth(.today)
    @State private var pageID: Int? = 0
    @State private var pickerShown = false

    /// 페이지 범위 — 기준 달 ±100년 (연 · 월 피커 범위와 같음).
    private let pageRange = -1200...1200

    var body: some View {
        let entries = model.entries
        let today = CalendarDate.today
        VStack(spacing: 0) {
            WeekdaysRow()
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(pageRange, id: \.self) { offset in
                        MonthGrid(
                            month: anchor.plusMonths(offset),
                            today: today,
                            entries: entries,
                            onDayTap: { router.present(.dayDetail(date: $0.date)) },
                            onDayLongPress: { router.push(.createSchedule(initialDate: $0.date, initialType: .schedule)) }
                        )
                        .containerRelativeFrame([.horizontal, .vertical])
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $pageID)
            .scrollIndicators(.hidden)
        }
        .background(LinkerColor.surfaceGray)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .yearMonthPickerSheet(
            isPresented: $pickerShown,
            date: model.visibleMonth.firstDay.date,
            in: CalendarDate(year: today.year - 100, month: 1, day: 1).date...CalendarDate(year: today.year + 100, month: 12, day: 1).date,
            onConfirm: { picked in
                pageID = YearMonth(CalendarDate(picked)).monthsSince(anchor)
            }
        )
        .task { model.start(session: session) }
        .onChange(of: pageID) { _, id in
            model.monthBecameVisible(anchor.plusMonths(id ?? 0))
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.onResume() }
        }
        .onChange(of: session.status.kind) { _, kind in
            if kind == .authenticated { model.onSessionAuthenticated() }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("메뉴 열기", systemImage: "line.3.horizontal") { router.openDrawer() }
        }
        ToolbarItem(placement: .principal) {
            Button { pickerShown = true } label: {
                HStack(spacing: 4) {
                    Text(verbatim: "\(model.visibleMonth.year). \(model.visibleMonth.month)")
                        .font(.pretendard(22, weight: .bold))
                        .foregroundStyle(LinkerColor.calendarWeekdayText)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LinkerColor.calendarWeekdayText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(.rect(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(model.visibleMonth.year)년 \(model.visibleMonth.month)월, 연 · 월 선택")
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .topBarTrailing) {
            Button("알림", systemImage: "bell") { router.push(.notifications) }
        }
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button("검색", systemImage: "magnifyingglass") { router.push(.search) }
        }
    }
}

// MARK: - 요일 헤더

/// "일 ... 토" 헤더. 일요일 빨강 · 토요일 파랑.
private struct WeekdaysRow: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Weekday.allCases, id: \.self) { day in
                Text(day.koreanShort)
                    .font(.pretendard(12, weight: .semibold))
                    .foregroundStyle(MonthGrid.weekdayColor(day))
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 28)
    }
}

// MARK: - 월 그리드

/// 6주 × 7일 그리드. 매월 42칸으로 그려 높이가 흔들리지 않는다.
private struct MonthGrid: View {
    let month: YearMonth
    let today: CalendarDate
    let entries: CalendarEntries
    let onDayTap: (CalendarDate) -> Void
    let onDayLongPress: (CalendarDate) -> Void

    var body: some View {
        let start = Self.gridStart(of: month)
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { week in
                HStack(alignment: .top, spacing: 0) {
                    ForEach(0..<7, id: \.self) { dow in
                        let date = start.adding(days: week * 7 + dow)
                        DayCell(
                            date: date,
                            isCurrentMonth: date.year == month.year && date.month == month.month,
                            isToday: date == today,
                            entry: entries[date],
                            onTap: { onDayTap(date) },
                            onLongPress: { onDayLongPress(date) }
                        )
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    /// 일요일 시작 그리드의 첫 칸 날짜.
    static func gridStart(of month: YearMonth) -> CalendarDate {
        let first = month.firstDay
        return first.adding(days: -(first.weekday.rawValue - 1))
    }

    /// 요일별 숫자 색.
    static func weekdayColor(_ day: Weekday) -> Color {
        switch day {
        case .sunday: LinkerColor.calendarSunday
        case .saturday: LinkerColor.calendarSaturday
        default: LinkerColor.calendarWeekdayText
        }
    }
}

/// 하루 셀. 숫자 (오늘은 검정 원) + milestone 뱃지 + 음력 + chip 2개 + "+N".
private struct DayCell: View {
    let date: CalendarDate
    let isCurrentMonth: Bool
    let isToday: Bool
    let entry: CalendarDayEntry?
    let onTap: () -> Void
    let onLongPress: () -> Void

    var body: some View {
        let sorted = (entry?.events ?? []).enumerated()
            .sorted { ($0.element.type.priority, $0.offset) < ($1.element.type.priority, $1.offset) }
            .map(\.element)
        // 디데이 milestone (#329) 은 chip 대신 숫자 아래 "🎂 N" 뱃지로.
        let milestoneIndex = sorted.firstIndex { $0.type == .anniversary && $0.tint != nil }
        let chips = sorted.enumerated().filter { $0.offset != milestoneIndex }.map(\.element)
        let visible = Array(chips.prefix(2))
        let overflow = chips.count - visible.count

        VStack(spacing: 3) {
            Text(verbatim: "\(date.day)")
                .font(.pretendard(17, weight: .bold))
                .foregroundStyle(isToday ? LinkerColor.calendarTodayText : numberColor)
                .frame(width: 28, height: 28)
                .background {
                    if isToday { Circle().fill(LinkerColor.calendarTodayCircle) }
                }

            if let index = milestoneIndex, let tint = sorted[index].tint {
                Text(verbatim: "🎂 \(Self.milestoneShortLabel(sorted[index].label))")
                    .font(.pretendard(10, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: 10)  // 좁은 셀 폭을 넘어 옆으로 넘치도록 (Kotlin unbounded)
            }

            if let lunar = entry?.lunarLabel {
                Text(lunar)
                    .font(.pretendard(9))
                    .foregroundStyle(LinkerColor.calendarLunarText)
            }

            ForEach(Array(visible.enumerated()), id: \.offset) { _, event in
                EventChip(event: event)
            }
            if overflow > 0 {
                ChipText(text: "+\(overflow)", background: LinkerColor.chipSeasonBg, foreground: LinkerColor.chipSeasonText)
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(.rect(cornerRadius: 12))
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.45, perform: onLongPress)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("두 번 탭하면 일정을 보고, 길게 누르면 일정을 추가해요")
    }

    private var numberColor: Color {
        let base = MonthGrid.weekdayColor(date.weekday)
        return isCurrentMonth ? base : base.opacity(0.3)
    }

    /// "100일" → "100", "1주년" → "1주년".
    static func milestoneShortLabel(_ label: String) -> String {
        label.hasSuffix("일") ? String(label.dropLast()) : label
    }
}

/// 이벤트 chip. 공휴일 "대체공휴일(광복절)" 처럼 괄호가 붙으면 셀이 좁아 괄호 앞까지만 그린다.
private struct EventChip: View {
    let event: CalendarEvent

    var body: some View {
        let (bg, fg) = colors
        ChipText(
            text: event.label.split(separator: "(", maxSplits: 1, omittingEmptySubsequences: false).first
                .map { $0.trimmingCharacters(in: .whitespaces) } ?? event.label,
            background: bg,
            foreground: fg
        )
    }

    private var colors: (Color, Color) {
        switch (event.type, event.tint) {
        // 기념일 pill + 커플 Us 색 (#329): 흰색과 섞은 불투명 pastel 배경.
        case let (.anniversary, tint?): (tint.mix(with: .white, by: 0.65), tint)
        case let (_, tint?): (tint.opacity(0.18), tint)
        case (.holiday, nil): (LinkerColor.chipHolidayBg, LinkerColor.chipHolidayText)
        case (.anniversary, nil): (LinkerColor.chipAnniversaryBg, LinkerColor.chipAnniversaryText)
        case (.season, nil): (LinkerColor.chipSeasonBg, LinkerColor.chipSeasonText)
        case (.personal, nil): (LinkerColor.chipPersonalBg, LinkerColor.chipPersonalText)
        }
    }
}

/// chip 공통 — 셀 폭을 채우고 가운데 정렬, 한 줄 말줄임.
private struct ChipText: View {
    let text: String
    let background: Color
    let foreground: Color

    var body: some View {
        Text(text)
            .font(.pretendard(10, weight: .bold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
            .frame(maxWidth: .infinity)
            .background(background, in: .rect(cornerRadius: 3))
    }
}

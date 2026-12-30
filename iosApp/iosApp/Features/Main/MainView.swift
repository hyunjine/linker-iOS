import SwiftUI

/// 메인 (캘린더) 화면. Kotlin `MainScreen.kt` · `MainRoute.kt` 이식.
///
/// 상단 바 (메뉴 · `YYYY. M ⌄` · 알림 · 검색) + 요일 헤더 + 좌우로 넘기는 6주 월 그리드.
/// 위로 끌어 올렸다 놓으면 오늘로 이동한다 (#617).
/// 셀 탭 → 날짜 상세 시트, 길게 누르기 → 그 날짜로 일정 추가 (iOS 캘린더 관습). 제목 탭 → 날짜 선택 (그 달로 이동).
/// 상태는 메인 셸이 environment 로 주는 ``MainModel`` 이 갖는다.
struct MainView: View {
    @Environment(AppRouter.self) private var router
    @Environment(MainModel.self) private var model
    @Environment(SessionManager.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 페이저 기준 달 (진입 시 이번 달). 페이지 id = 기준 달로부터의 개월 수.
    @State private var anchor = YearMonth(.today)
    @State private var pageID: Int? = 0
    @State private var pickerShown = false
    /// 날짜 피커에서 마지막으로 고른 날짜. 그 달을 보고 있는 동안 피커를 다시 열면 이 날짜가 선택돼 있다.
    @State private var pickedDate: CalendarDate?
    /// 먼 달에서 오늘로 이동할 때 잠깐 흐려지는 페이저 투명도.
    @State private var pagerOpacity = 1.0
    /// 오늘 칸을 강조한 횟수. 바뀔 때마다 한 번 강조한다.
    @State private var todayHighlight = 0

    /// 페이지 범위 — 기준 달 ±100년 (날짜 피커 범위와 같음).
    private let pageRange = -1200...1200

    var body: some View {
        let entries = model.entries
        let today = CalendarDate.today
        VStack(spacing: 0) {
            WeekdaysRow()
            // 페이지 높이는 safe area 안 높이로 고정한다. ScrollView 는 홈 인디케이터 영역까지 늘어나는데
            // `containerRelativeFrame(.vertical)` 로 그 전체 높이를 주면 가로 스크롤뷰가 더 큰 페이지를
            // safe area 안에서 세로 가운데 정렬해 위로 밀려 첫 주 (오늘 원) 윗부분이 잘린다 (#475).
            GeometryReader { proxy in
                // 내용이 화면에 딱 맞아 스크롤되지는 않고, 위아래로 끌면 튕기기만 하는 세로 스크롤뷰.
                // 아래로 당기면 새로고침 (#616), 위로 올리면 오늘로 이동 (#617).
                ScrollView(.vertical) {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(pageRange, id: \.self) { offset in
                                MonthGrid(
                                    month: anchor.plusMonths(offset),
                                    today: today,
                                    entries: entries,
                                    todayHighlight: todayHighlight,
                                    onDayTap: { router.present(.dayDetail(date: $0.date)) },
                                    onDayLongPress: { router.push(.createSchedule(initialDate: $0.date, initialType: .schedule)) }
                                )
                                .frame(width: proxy.size.width, height: proxy.size.height)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $pageID)
                    .scrollIndicators(.hidden)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .opacity(pagerOpacity)
                }
                .scrollBounceBehavior(.always, axes: .vertical)
                .scrollIndicators(.hidden)
                .refreshable { await model.refreshAll() }
                .pullUpToToday { goToToday() }
            }
        }
        .background(LinkerColor.surfaceGray)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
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

    /// 오늘이 있는 달로 이동한다. 이미 그 달이면 오늘 칸을 강조한다. 자정이 지났을 수 있어 부를 때마다 오늘을 다시 읽는다.
    private func goToToday() {
        let today = CalendarDate.today
        let target = YearMonth(today).monthsSince(anchor)
        pickedDate = today
        switch TodayTransition(months: target - (pageID ?? 0), reduceMotion: reduceMotion) {
        case .highlight:
            todayHighlight += 1
        case .slide:
            withAnimation(.smooth(duration: 0.4)) { pageID = target }
        case .fade:
            withAnimation(.easeOut(duration: 0.15)) { pagerOpacity = 0 } completion: {
                pageID = target
                withAnimation(.easeIn(duration: 0.2)) { pagerOpacity = 1 }
            }
        }
    }

    /// 날짜 피커 범위 — 오늘 기준 ±100년 (페이저 범위와 같음).
    private var pickerRange: ClosedRange<Date> {
        let today = CalendarDate.today
        return CalendarDate(year: today.year - 100, month: 1, day: 1).date...CalendarDate(year: today.year + 100, month: 12, day: 31).date
    }

    /// 날짜 피커가 처음 선택해 둘 날짜 — 보이는 달 안에서 마지막으로 고른 날짜 → 오늘 → 그 달 1일 순.
    private var pickerInitialDate: Date {
        let visible = model.visibleMonth
        let inVisible = { (date: CalendarDate) in date.year == visible.year && date.month == visible.month }
        if let pickedDate, inVisible(pickedDate) { return pickedDate.date }
        let today = CalendarDate.today
        return (inVisible(today) ? today : visible.firstDay).date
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
                        .font(.linker(22, weight: .bold))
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
            .accessibilityLabel("\(model.visibleMonth.year)년 \(model.visibleMonth.month)월, 날짜 선택")
            .accessibilityAction(named: "오늘로 이동") {
                goToToday()
                let today = CalendarDate.today
                let message: String = "\(today.year)년 \(today.month)월 \(today.day)일, 오늘로 이동했어요"
                AccessibilityNotification.Announcement(message).post()
            }
            // iOS 기본 달력 (`.graphical`) 을 제목 아래 팝오버로 (#491). 날짜를 누르면 그 달로 이동하고 닫힌다.
            .calendarPopover(isPresented: $pickerShown, date: pickerInitialDate, in: pickerRange) { picked in
                let date = CalendarDate(picked)
                pickedDate = date
                pageID = YearMonth(date).monthsSince(anchor)
            }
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
                    .font(.linker(12, weight: .semibold))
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
    /// 오늘 칸 강조 횟수.
    let todayHighlight: Int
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
                            todayHighlight: todayHighlight,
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

/// 하루 셀. 숫자 (오늘은 검정 원) + milestone 뱃지 + 음력 + 칸 높이에 들어가는 만큼의 chip + "+N".
private struct DayCell: View {
    let date: CalendarDate
    let isCurrentMonth: Bool
    let isToday: Bool
    let entry: CalendarDayEntry?
    /// 오늘 칸 강조 횟수.
    let todayHighlight: Int
    let onTap: () -> Void
    let onLongPress: () -> Void

    /// 숫자 · 뱃지 · 음력 아래 chip 영역의 높이. 측정 전에는 nil.
    @State private var chipAreaHeight: CGFloat?
    /// chip 한 줄 높이 (Dynamic Type 반영). 측정 전에는 nil.
    @State private var chipHeight: CGFloat?

    var body: some View {
        let sorted = (entry?.events ?? []).enumerated()
            .sorted { ($0.element.type.priority, $0.offset) < ($1.element.type.priority, $1.offset) }
            .map(\.element)
        // 디데이 milestone (#329) 은 chip 대신 숫자 아래 "🎂 N" 뱃지로.
        let milestoneIndex = sorted.firstIndex { $0.type == .anniversary && $0.tint != nil }
        let chips = sorted.enumerated().filter { $0.offset != milestoneIndex }.map(\.element)
        let visibleCount = Self.visibleChipCount(total: chips.count, capacity: chipCapacity)
        let visible = Array(chips.prefix(visibleCount))
        let overflow = chips.count - visible.count

        VStack(spacing: Self.spacing) {
            Text(verbatim: "\(date.day)")
                .font(.linker(17, weight: .bold))
                .foregroundStyle(isToday ? LinkerColor.calendarTodayText : numberColor)
                .frame(width: 28, height: 28)
                .background {
                    if isToday { TodayCircle(highlight: todayHighlight) }
                }

            if let index = milestoneIndex, let tint = sorted[index].tint {
                Text(verbatim: "🎂 \(Self.milestoneShortLabel(sorted[index].label))")
                    .font(.linker(10, weight: .semibold))
                    .foregroundStyle(tint)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: 10)  // 좁은 셀 폭을 넘어 옆으로 넘치도록 (Kotlin unbounded)
            }

            if let lunar = entry?.lunarLabel {
                Text(lunar)
                    .font(.linker(9))
                    .foregroundStyle(LinkerColor.calendarLunarText)
            }

            // 남은 높이를 전부 차지하는 chip 영역 — 크기가 내용이 아니라 셀 높이로 정해져 측정이 되먹임되지 않는다.
            VStack(spacing: Self.spacing) {
                ForEach(Array(visible.enumerated()), id: \.offset) { _, event in
                    EventChip(event: event)
                }
                if overflow > 0, chipCapacity > 0 {
                    OverflowChip(count: overflow)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { chipAreaHeight = $0 }
            .background(alignment: .top) {
                // chip 한 줄 높이를 재는 보이지 않는 견본.
                OverflowChip(count: 0)
                    .hidden()
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { chipHeight = $0 }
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

    /// chip 사이 · 셀 요소 사이 간격.
    private static let spacing: CGFloat = 3
    /// 측정 전 기본 줄 수 (1.x 와 같은 chip 2개 + "+N").
    private static let defaultCapacity = 3

    /// chip 영역에 들어가는 줄 수 ("+N" 줄 포함).
    private var chipCapacity: Int {
        guard let chipAreaHeight, let chipHeight, chipHeight > 0 else { return Self.defaultCapacity }
        return max(0, Int(((chipAreaHeight + Self.spacing) / (chipHeight + Self.spacing)).rounded(.down)))
    }

    /// 보여 줄 chip 수. 전부 들어가면 전부, 아니면 마지막 줄을 "+N" 에 양보한다.
    /// - Parameters:
    ///   - total: 셀의 chip 총수.
    ///   - capacity: chip 영역에 들어가는 줄 수 ("+N" 포함).
    static func visibleChipCount(total: Int, capacity: Int) -> Int {
        total <= capacity ? total : max(0, capacity - 1)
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

/// 오늘 숫자 뒤 검정 원. `highlight` 가 바뀌면 한 번 커졌다 돌아온다 (동작 줄이기면 옅어졌다 돌아온다).
private struct TodayCircle: View {
    let highlight: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(LinkerColor.calendarTodayCircle)
            .phaseAnimator([false, true], trigger: highlight) { circle, active in
                circle
                    .scaleEffect(active && !reduceMotion ? 1.35 : 1)
                    .opacity(active && reduceMotion ? 0.4 : 1)
            } animation: { active in
                active ? .easeOut(duration: 0.18) : .spring(duration: 0.4, bounce: 0.4)
            }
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

/// 접힌 chip 수 "+N".
private struct OverflowChip: View {
    let count: Int

    var body: some View {
        ChipText(text: "+\(count)", background: LinkerColor.chipSeasonBg, foreground: LinkerColor.chipSeasonText)
    }
}

/// chip 공통 — 셀 폭을 채우고 가운데 정렬, 한 줄 말줄임.
private struct ChipText: View {
    let text: String
    let background: Color
    let foreground: Color

    var body: some View {
        Text(text)
            .font(.linker(10, weight: .bold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 2)
            .padding(.vertical, 1)
            .frame(maxWidth: .infinity)
            .background(background, in: .rect(cornerRadius: 3))
    }
}

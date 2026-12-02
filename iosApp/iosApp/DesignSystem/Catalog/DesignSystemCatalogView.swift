import SwiftUI

// 디자인 시스템 카탈로그 (#448). 디버그 · 미리보기 전용 — 앱 화면 흐름에는 연결하지 않는다.
//
// Compose (`shared/.../designsystem/common`) → SwiftUI 대응
// ┌──────────────────────┬──────────────────────────────────────────────────────────────┐
// │ Compose              │ SwiftUI                                                      │
// ├──────────────────────┼──────────────────────────────────────────────────────────────┤
// │ Color.kt             │ LinkerColor.* (Theme/LinkerColor.swift, 색 정의는 여기만)    │
// │ Pretendard TextStyle │ Font.pretendard(size, weight:) · .linkerFont(LinkerTextStyle)│
// │ AppAlertDialog       │ .appAlert(_:isPresented:message:actions:) → 네이티브 .alert  │
// │ AppBottomSheet       │ .appBottomSheet(isPresented:|item:) → .sheet + detents       │
// │ AppDrawer            │ AppDrawer(isOpen:drawer:content:) (커스텀)                   │
// │ AppInputCard         │ AppInputCard(label:text:placeholder:)                        │
// │ AppSearchField       │ AppSearchField(text:placeholder:autoFocus:onSubmit:)         │
// │ AppSwitch            │ AppSwitch(isOn:) → 네이티브 Toggle + tint                    │
// │ AppTopBar            │ .appNavigationBar(title:) (스택 안) · AppTopBar (스택 밖)    │
// │ BackCircleButton     │ BackCircleButton → .buttonStyle(.glass) 원형                 │
// │ CustomColorSheet     │ .customColorSheet(isPresented:initialHex:onConfirm:)         │
// │ CustomColorSwatch    │ CustomColorSwatch(ringColor:action:)                         │
// │ FrostedTopBar        │ FrostedTopBar(title:onBack:)                                 │
// │ LiquidGlass          │ 네이티브 .glassEffect(_:in:) · GlassEffectContainer          │
// │ ListBottomSheet      │ .listBottomSheet(isPresented:options:selection:label:onSelect:)│
// │ ModalTopBar          │ ModalTopBar(title:leadingText:onLeading:trailingText:...)    │
// │ PrimaryButton        │ PrimaryButton(_:action:) → .glassProminent                   │
// │ SectionLabel         │ SectionLabel(_:)                                             │
// │ SegmentedControl     │ AppSegmentedControl(_:selection:label:) → Picker(.segmented) │
// │ SheetToolbar         │ SheetToolbar · CircleCloseButton · SaveActionPill            │
// │ Skeleton             │ SkeletonBar · SkeletonBox · .skeletonShimmer() ·             │
// │                      │ withSkeletonMinDuration { }                                  │
// │ TimePickerSheet      │ .timePickerSheet(isPresented:time:minTime:maxTime:onConfirm:)│
// │ WheelPicker          │ WheelPicker(items:selectedIndex:) → Picker(.wheel)           │
// │ YearMonth(Day)Picker │ .yearMonthPickerSheet / .yearMonthDayPickerSheet             │
// │                      │ (DateWheelPicker = UIDatePicker 휠)                          │
// └──────────────────────┴──────────────────────────────────────────────────────────────┘

/// 카탈로그 한 페이지.
enum DesignSystemCatalogPage: String, CaseIterable, Identifiable {
    /// 색상 토큰.
    case colors
    /// 텍스트 스타일.
    case typography
    /// 버튼 · 글래스.
    case buttons
    /// 상단 바.
    case topBars
    /// 입력 · 스위치 · 세그먼트.
    case forms
    /// 스켈레톤.
    case skeleton
    /// 커스텀 색상.
    case customColor
    /// 휠 피커 · 피커 시트.
    case pickers
    /// 바텀시트 · 알림창.
    case overlays
    /// 드로워.
    case drawer

    var id: String { rawValue }

    /// 목록 · 내비게이션 타이틀.
    var title: String {
        switch self {
        case .colors: "Colors"
        case .typography: "Typography"
        case .buttons: "Buttons · Glass"
        case .topBars: "Top bars"
        case .forms: "Form controls"
        case .skeleton: "Skeleton"
        case .customColor: "Custom color"
        case .pickers: "Pickers"
        case .overlays: "Sheets · Alerts"
        case .drawer: "Drawer"
        }
    }

    /// 페이지 본문.
    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .colors: ColorsCatalogPage()
        case .typography: TypographyCatalogPage()
        case .buttons: ButtonsCatalogPage()
        case .topBars: TopBarsCatalogPage()
        case .forms: FormsCatalogPage()
        case .skeleton: SkeletonCatalogPage()
        case .customColor: CustomColorCatalogPage()
        case .pickers: PickersCatalogPage()
        case .overlays: OverlaysCatalogPage()
        case .drawer: DrawerCatalogPage()
        }
    }
}

/// 디자인 시스템 전체 카탈로그. 페이지 목록 → 각 컴포넌트 데모.
struct DesignSystemCatalogView: View {
    var body: some View {
        NavigationStack {
            List(DesignSystemCatalogPage.allCases) { page in
                NavigationLink(value: page) {
                    Text(page.title).linkerFont(.body)
                }
            }
            .navigationTitle("Design System")
            .navigationDestination(for: DesignSystemCatalogPage.self) { page in
                page.content.appNavigationBar(title: page.title)
            }
        }
    }
}

// MARK: - 공통 레이아웃

/// 카탈로그 페이지 공통 스크롤 컨테이너.
private struct CatalogScroll<Content: View>: View {
    var background: Color = LinkerColor.surfaceGray
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                content()
            }
            .padding(16)
        }
        .background(background)
    }
}

/// 카탈로그 섹션 제목.
private struct CatalogHeader: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.pretendard(13, weight: .semibold))
            .foregroundStyle(LinkerColor.textTertiary)
            .padding(.top, 4)
    }
}

// MARK: - Pages

/// 색상 토큰 페이지.
struct ColorsCatalogPage: View {
    private let tokens: [(String, Color)] = [
        ("background", LinkerColor.background), ("textPrimary", LinkerColor.textPrimary),
        ("surfaceGray", LinkerColor.surfaceGray), ("surfaceCard", LinkerColor.surfaceCard),
        ("textSecondary", LinkerColor.textSecondary), ("textTertiary", LinkerColor.textTertiary),
        ("separator", LinkerColor.separator), ("separatorGrouped", LinkerColor.separatorGrouped),
        ("segmentTrack", LinkerColor.segmentTrack), ("placeholderText", LinkerColor.placeholderText),
        ("primaryBlue", LinkerColor.primaryBlue), ("destructiveRed", LinkerColor.destructiveRed),
        ("statusOkGreen", LinkerColor.statusOkGreen), ("cardDivider", LinkerColor.cardDivider),
        ("calendarSunday", LinkerColor.calendarSunday), ("calendarSaturday", LinkerColor.calendarSaturday),
        ("calendarLunarText", LinkerColor.calendarLunarText), ("calendarTodayCircle", LinkerColor.calendarTodayCircle),
        ("chipHolidayBg", LinkerColor.chipHolidayBg), ("chipHolidayText", LinkerColor.chipHolidayText),
        ("chipSeasonBg", LinkerColor.chipSeasonBg), ("chipSeasonText", LinkerColor.chipSeasonText),
        ("chipPersonalBg", LinkerColor.chipPersonalBg), ("chipPersonalText", LinkerColor.chipPersonalText),
        ("chipAnniversaryBg", LinkerColor.chipAnniversaryBg), ("chipAnniversaryText", LinkerColor.chipAnniversaryText),
        ("drawerButtonBg", LinkerColor.drawerButtonBg), ("drawerCheckBlue", LinkerColor.drawerCheckBlue),
        ("taskCheckBorder", LinkerColor.taskCheckBorder), ("notiPartnerBg", LinkerColor.notiPartnerBg),
        ("notiReminderBg", LinkerColor.notiReminderBg), ("notiAnnouncementBg", LinkerColor.notiAnnouncementBg),
        ("skeletonFill", LinkerColor.skeletonFill), ("skeletonLabel", LinkerColor.skeletonLabel),
    ]

    var body: some View {
        CatalogScroll {
            CatalogHeader("Logo gradient")
            RoundedRectangle(cornerRadius: 12).fill(LinkerColor.logoGradient).frame(height: 44)
            CatalogHeader("Calendar presets")
            HStack(spacing: 10) {
                ForEach(LinkerColor.calendarPresets, id: \.id) { preset in
                    Circle().fill(preset.color).frame(width: 28, height: 28)
                }
                CustomColorSwatch(ringColor: nil) {}
            }
            CatalogHeader("Tokens")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                ForEach(tokens, id: \.0) { name, color in
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(color)
                            .stroke(LinkerColor.separator, lineWidth: 0.5)
                            .frame(width: 28, height: 28)
                        Text(name).font(.pretendard(12)).foregroundStyle(LinkerColor.textPrimary)
                    }
                }
            }
        }
    }
}

/// 텍스트 스타일 페이지.
struct TypographyCatalogPage: View {
    var body: some View {
        CatalogScroll(background: LinkerColor.surfaceCard) {
            ForEach(LinkerTextStyle.allCases, id: \.self) { style in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(String(describing: style)) · \(Int(style.size)) \(String(describing: style.weight))")
                        .font(.pretendard(11))
                        .foregroundStyle(LinkerColor.textSecondary)
                    Text("다람쥐 헌 쳇바퀴에 타고파 123")
                        .linkerFont(style)
                        .foregroundStyle(LinkerColor.textPrimary)
                }
            }
        }
    }
}

/// 버튼 · 리퀴드 글래스 페이지.
struct ButtonsCatalogPage: View {
    var body: some View {
        CatalogScroll {
            CatalogHeader("PrimaryButton")
            PrimaryButton("완료") {}
            CatalogHeader("Glass buttons (on colorful background)")
            HStack(spacing: 12) {
                BackCircleButton {}
                CircleCloseButton {}
                Spacer()
                SaveActionPill(label: "저장") {}
                SaveActionPill(label: "저장", enabled: false) {}
                SaveActionPill(label: "저장", loading: true) {}
            }
            .padding(16)
            .background(LinkerColor.previewGlassBackground, in: .rect(cornerRadius: 20))
            CatalogHeader("Native .glassEffect (Compose Modifier.liquidGlass)")
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular, in: .circle)
                    Text("Liquid Glass")
                        .font(.pretendard(15, weight: .semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 44)
                        .glassEffect(.regular.tint(LinkerColor.primaryBlue.opacity(0.4)), in: .capsule)
                }
                .foregroundStyle(LinkerColor.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(LinkerColor.previewGlassBackground, in: .rect(cornerRadius: 20))
        }
    }
}

/// 상단 바 페이지.
struct TopBarsCatalogPage: View {
    var body: some View {
        CatalogScroll {
            CatalogHeader("AppTopBar")
            AppTopBar("프로필 편집", onBack: {}) {
                SaveActionPill(label: "저장") {}
            }
            .background(LinkerColor.previewGlassBackground, in: .rect(cornerRadius: 20))
            CatalogHeader("FrostedTopBar")
            FrostedTopBar(title: "D-day", onBack: {})
            CatalogHeader("ModalTopBar")
            ModalTopBar(title: "일정 편집", leadingText: "취소", onLeading: {}, trailingText: "저장", onTrailing: {})
                .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 20))
            ModalTopBar(title: "일정 편집", leadingText: "취소", onLeading: {}, trailingText: "저장", trailingEnabled: false, onTrailing: {})
                .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 20))
            CatalogHeader("SheetToolbar")
            SheetToolbar(title: "닉네임", onCancel: {}, onConfirm: {})
            SheetToolbar(title: "저장 중", confirmLoading: true, onCancel: {}, onConfirm: {})
            CatalogHeader("Native navigation bar — this page (.appNavigationBar)")
        }
    }
}

/// 입력 · 스위치 · 세그먼트 페이지.
struct FormsCatalogPage: View {
    @State private var nickname = "현진"
    @State private var code = ""
    @State private var query = "데이트"
    @State private var on = true
    @State private var off = false
    @State private var tab = "월"

    var body: some View {
        CatalogScroll {
            SectionLabel("AppInputCard", horizontalPadding: 16)
            AppInputCard(label: "닉네임", text: $nickname, placeholder: "닉네임")
            AppInputCard(label: "초대코드", text: $code, placeholder: "ABC123")
                .textInputAutocapitalization(.characters)
            SectionLabel("AppSearchField", horizontalPadding: 16)
            AppSearchField(text: $query, autoFocus: false)
            AppSearchField(text: .constant(""), autoFocus: false)
            SectionLabel("AppSwitch", horizontalPadding: 16)
            HStack(spacing: 16) {
                AppSwitch(isOn: $on)
                AppSwitch(isOn: $off)
                AppSwitch(isOn: .constant(true)).disabled(true)
            }
            SectionLabel("AppSegmentedControl", horizontalPadding: 16)
            AppSegmentedControl(["월", "주", "일"], selection: $tab) { $0 }
        }
    }
}

/// 스켈레톤 페이지.
struct SkeletonCatalogPage: View {
    var body: some View {
        CatalogScroll {
            SkeletonBar(width: 80, height: 12, color: LinkerColor.skeletonLabel)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(0..<4, id: \.self) { _ in
                    HStack(spacing: 12) {
                        SkeletonBox(Circle()).frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 8) {
                            SkeletonBar(width: 180, height: 14)
                            SkeletonBar(width: 110, height: 12)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 18))
            SkeletonBox(RoundedRectangle(cornerRadius: 18)).frame(height: 120)
        }
    }
}

/// 커스텀 색상 페이지.
struct CustomColorCatalogPage: View {
    @State private var picked = "#FF77A9"
    @State private var shown: Bool

    /// - Parameter presented: `true` 면 커스텀 색상 시트를 연 상태로 시작 (미리보기용).
    init(presented: Bool = false) {
        _shown = State(initialValue: presented)
    }

    var body: some View {
        CatalogScroll {
            CatalogHeader("CustomColorSwatch")
            HStack(spacing: 12) {
                CustomColorSwatch(ringColor: nil) { shown = true }
                CustomColorSwatch(ringColor: LinkerColor.calendarColor(for: picked)) { shown = true }
                Text(picked).font(.pretendard(15))
            }
            CatalogHeader("CustomColorSheetContent (inline)")
            CustomColorSheetContent(initialHex: picked, onCancel: {}, onConfirm: { picked = $0 })
                .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 24))
        }
        .customColorSheet(isPresented: $shown, initialHex: picked) { picked = $0 }
    }
}

/// 휠 피커 · 피커 시트 페이지.
struct PickersCatalogPage: View {
    /// 미리보기에서 열어 둘 시트.
    enum Sheet {
        /// 년 · 월.
        case yearMonth
        /// 년 · 월 · 일.
        case yearMonthDay
        /// 시각.
        case time
    }

    @State private var yearIndex = 2
    @State private var monthIndex = 7
    @State private var date = Date()
    @State private var time = "14:30"
    @State private var showYearMonth: Bool
    @State private var showYearMonthDay: Bool
    @State private var showTime: Bool

    /// - Parameter presenting: 열어 둔 상태로 시작할 시트 (미리보기용).
    init(presenting: Sheet? = nil) {
        _showYearMonth = State(initialValue: presenting == .yearMonth)
        _showYearMonthDay = State(initialValue: presenting == .yearMonthDay)
        _showTime = State(initialValue: presenting == .time)
    }

    private var range: ClosedRange<Date> {
        let cal = Calendar.current
        let lower = cal.date(from: DateComponents(year: 2020, month: 1, day: 1)) ?? .distantPast
        let upper = cal.date(byAdding: .year, value: 5, to: Date()) ?? .distantFuture
        return lower...upper
    }

    var body: some View {
        CatalogScroll(background: LinkerColor.surfaceCard) {
            CatalogHeader("WheelPicker × 2")
            HStack(spacing: 0) {
                WheelPicker(items: (2024...2030).map { "\($0)년" }, selectedIndex: $yearIndex)
                WheelPicker(items: (1...12).map { "\($0)월" }, selectedIndex: $monthIndex)
            }
            .padding(.horizontal, 40)
            CatalogHeader("Picker sheets")
            Text("\(date.formatted(date: .long, time: .omitted)) · \(time)").font(.pretendard(15))
            PrimaryButton("년 · 월") { showYearMonth = true }
            PrimaryButton("년 · 월 · 일") { showYearMonthDay = true }
            PrimaryButton("시각 (09:00 ~ 18:00)") { showTime = true }
        }
        .yearMonthPickerSheet(isPresented: $showYearMonth, date: date, in: range) { date = $0 }
        .yearMonthDayPickerSheet(isPresented: $showYearMonthDay, date: date, in: range) { date = $0 }
        .timePickerSheet(isPresented: $showTime, time: time, minTime: "09:00", maxTime: "18:00") { time = $0 }
    }
}

/// 바텀시트 · 알림창 페이지.
struct OverlaysCatalogPage: View {
    /// 미리보기에서 열어 둘 오버레이.
    enum Overlay {
        /// 기본 바텀시트.
        case sheet
        /// 리스트 바텀시트.
        case list
        /// 버튼 2개 알림창.
        case alert
        /// 버튼 3개 (세로 스택) 알림창.
        case stackedAlert
    }

    @State private var showSheet: Bool
    @State private var showList: Bool
    @State private var showAlert: Bool
    @State private var showStacked: Bool
    @State private var showSingle = false
    @State private var sort = "최신순"

    /// - Parameter presenting: 열어 둔 상태로 시작할 오버레이 (미리보기용).
    init(presenting: Overlay? = nil) {
        _showSheet = State(initialValue: presenting == .sheet)
        _showList = State(initialValue: presenting == .list)
        _showAlert = State(initialValue: presenting == .alert)
        _showStacked = State(initialValue: presenting == .stackedAlert)
    }

    var body: some View {
        CatalogScroll {
            CatalogHeader("Sheets")
            PrimaryButton("AppBottomSheet") { showSheet = true }
            PrimaryButton("ListBottomSheet · \(sort)") { showList = true }
            CatalogHeader("Alerts")
            PrimaryButton("2 actions") { showAlert = true }
            PrimaryButton("1 action") { showSingle = true }
            PrimaryButton("3 actions (stacked)") { showStacked = true }
        }
        .appBottomSheet(isPresented: $showSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("기본 상태").linkerFont(.headline)
                Text("콘텐츠 높이에 맞춰 열리는 바텀시트").font(.pretendard(15)).foregroundStyle(LinkerColor.textSecondary)
                PrimaryButton("닫기") { showSheet = false }.padding(.top, 8)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
        }
        .listBottomSheet(isPresented: $showList, options: ["최신순", "오래된순", "이름순"], selection: sort, label: { $0 }) { sort = $0 }
        .appAlert(
            "커플 연결 해제",
            isPresented: $showAlert,
            message: "연결을 해제하면 파트너 스케줄은 더 이상 보이지 않습니다. 내가 만든 스케줄은 유지돼요.",
            actions: [AlertAction("취소", style: .cancel), AlertAction("해제", style: .destructive)]
        )
        .appAlert("저장되었습니다", isPresented: $showSingle, actions: [AlertAction("확인")])
        .appAlert(
            "어떻게 저장할까요?",
            isPresented: $showStacked,
            message: "반복 일정입니다.",
            actions: [AlertAction("이 일정만"), AlertAction("이후 모두"), AlertAction("취소", style: .cancel)]
        )
    }
}

/// 드로워 페이지.
struct DrawerCatalogPage: View {
    @State private var open: Bool

    /// - Parameter open: 열린 상태로 시작할지 (미리보기용).
    init(open: Bool = false) {
        _open = State(initialValue: open)
    }

    var body: some View {
        AppDrawer(isOpen: $open) {
            VStack(alignment: .leading, spacing: 0) {
                Text("샘플 드로워").linkerFont(.headline).padding(.bottom, 16)
                ForEach(1...4, id: \.self) { i in
                    Text("메뉴 항목 \(i)").font(.pretendard(15)).frame(height: 44)
                }
            }
            .padding(20)
        } content: {
            VStack {
                PrimaryButton("드로워 열기") { open = true }.padding(16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinkerColor.surfaceGray)
        }
    }
}

#Preview("Catalog") { DesignSystemCatalogView() }
#Preview("Colors") { ColorsCatalogPage() }
#Preview("Typography") { TypographyCatalogPage() }
#Preview("Buttons") { ButtonsCatalogPage() }
#Preview("Top bars") { NavigationStack { TopBarsCatalogPage().appNavigationBar(title: "Top bars") } }
#Preview("Forms") { FormsCatalogPage() }
#Preview("Skeleton") { SkeletonCatalogPage() }
#Preview("Custom color sheet") { CustomColorCatalogPage(presented: true) }
#Preview("Time picker sheet") { PickersCatalogPage(presenting: .time) }
#Preview("List sheet") { OverlaysCatalogPage(presenting: .list) }
#Preview("Alert") { OverlaysCatalogPage(presenting: .alert) }
#Preview("Drawer") { DrawerCatalogPage(open: true) }

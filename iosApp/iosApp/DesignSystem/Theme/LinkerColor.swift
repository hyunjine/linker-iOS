import SwiftUI
import UIKit

/// 앱 전역 팔레트 (`shared/.../designsystem/theme/Color.kt` 이식).
///
/// 새 색이 필요하면 **이 파일에서만** 정의하고, 화면 · 컴포넌트에서는 `LinkerColor.xxx` 로 참조만 한다.
/// 기존 앱이 라이트 톤 단일 팔레트이므로 다크 모드 변형은 두지 않는다.
enum LinkerColor {

    // MARK: 기본 배경 / 텍스트

    /// 기본 화면 배경 (흰색).
    static let background = Color.white
    /// 본문 기본 텍스트.
    static let textPrimary = Color(rgb: 0x1A1A1A)

    // MARK: 로고 그라디언트

    /// 로고 그라디언트 시작 (좌).
    static let logoGradientStart = Color(rgb: 0xFF7E86)
    /// 로고 그라디언트 끝 (우).
    static let logoGradientEnd = Color(rgb: 0xFFB47A)
    /// 로고 가로 그라디언트 (Figma: #FF7E86 → #FFB47A).
    static let logoGradient = LinearGradient(
        colors: [logoGradientStart, logoGradientEnd],
        startPoint: .leading,
        endPoint: .trailing
    )

    // MARK: iOS 시스템 톤

    /// 그룹 화면 배경.
    static let surfaceGray = Color(rgb: 0xF2F2F7)
    /// 카드 배경.
    static let surfaceCard = Color.white
    /// 보조 텍스트 · placeholder.
    static let textSecondary = Color(rgb: 0x8E8E93)
    /// 섹션 라벨.
    static let textTertiary = Color(rgb: 0x6D6D73)
    /// 리스트 / 카드 구분선.
    static let separator = Color(rgb: 0xC6C6C8)
    /// iOS 26 modal-style 카드 내부 구분선 (더 옅음).
    static let separatorGrouped = Color(rgb: 0xD9D9DE)
    /// `>` 셰브론.
    static let chevron = Color(rgb: 0xC6C6C8)
    /// 세그먼트 · 피커 선택 바 트랙.
    static let segmentTrack = Color(rgb: 0xE8E8ED)
    /// 폼 필드 placeholder.
    static let placeholderText = Color(rgb: 0x999999)
    /// 텍스트필드 지우기 (ⓧ) 버튼 — iOS 기본 clear button 톤.
    static let textFieldClear = Color(rgb: 0xB4B4BB)
    /// 아바타 자리 배경.
    static let avatarPlaceholderBg = Color(rgb: 0xE5E5EA)
    /// 아바타 자리 아이콘.
    static let avatarPlaceholderFg = Color(rgb: 0x8E8E93)
    /// 바텀시트 드래그 핸들 (#D1D1D6).
    static let dragHandle = Color(rgb: 0xD1D1D6)
    /// 알림창 보조 버튼 배경 (iOS secondary fill).
    static let alertSecondaryBg = Color(rgb: 0xE5E5EA)
    /// 드로워 · 모달 뒤 dim (Material 기본 scrim, 검정 32%).
    static let scrim = Color(argb: 0x5200_0000)

    // MARK: 브랜드 / 인터랙션

    /// 주 강조색 (iOS 계열 파랑).
    static let primaryBlue = Color(rgb: 0x008AFF)
    /// [primaryBlue] 위 텍스트 · 아이콘.
    static let onPrimary = Color.white

    // MARK: 캘린더 색상 팔레트

    /// 캘린더 프리셋 `blue`.
    static let calendarBlue = Color(rgb: 0x008AFF)
    /// 캘린더 프리셋 `mint`.
    static let calendarMint = Color(rgb: 0x4ECDC4)
    /// 캘린더 프리셋 `green`.
    static let calendarGreen = Color(rgb: 0x34C759)
    /// 캘린더 프리셋 `yellow`.
    static let calendarYellow = Color(rgb: 0xFFCC00)
    /// 캘린더 프리셋 `orange`.
    static let calendarOrange = Color(rgb: 0xFF9500)
    /// 캘린더 프리셋 `pink`.
    static let calendarPink = Color(rgb: 0xFF375F)
    /// 캘린더 프리셋 `purple`.
    static let calendarPurple = Color(rgb: 0xAF52DE)
    /// 캘린더 프리셋 `gray`.
    static let calendarGray = Color(rgb: 0x8E8E93)

    /// 프리셋 id 순서대로의 캘린더 팔레트. 스와치 행 렌더용.
    static let calendarPresets: [(id: String, color: Color)] = [
        ("blue", calendarBlue), ("mint", calendarMint), ("green", calendarGreen),
        ("yellow", calendarYellow), ("orange", calendarOrange), ("pink", calendarPink),
        ("purple", calendarPurple), ("gray", calendarGray),
    ]

    // MARK: 메인 캘린더 (월 그리드)

    /// 평일 숫자.
    static let calendarWeekdayText = Color(rgb: 0x1A1A1A)
    /// 일요일 · 공휴일 숫자.
    static let calendarSunday = Color(rgb: 0xF0474D)
    /// 토요일 숫자.
    static let calendarSaturday = Color(rgb: 0x1A7AFA)
    /// 셀 안 음력 날짜.
    static let calendarLunarText = Color(rgb: 0x9999A6)
    /// 오늘 원 배경.
    static let calendarTodayCircle = Color(rgb: 0x1A1A1A)
    /// 오늘 숫자.
    static let calendarTodayText = Color.white

    // MARK: 이벤트 chip

    /// 공휴일 chip 배경.
    static let chipHolidayBg = Color(rgb: 0xFCE8EB)
    /// 공휴일 chip 글자.
    static let chipHolidayText = Color(rgb: 0xDE4752)
    /// 절기 chip 배경.
    static let chipSeasonBg = Color(rgb: 0xF0F0F2)
    /// 절기 chip 글자.
    static let chipSeasonText = Color(rgb: 0x6B6B75)
    /// 개인 일정 chip 배경.
    static let chipPersonalBg = Color(rgb: 0xFADEE3)
    /// 개인 일정 chip 글자.
    static let chipPersonalText = Color(rgb: 0xBF404D)
    /// 기념일 chip 배경 (#182).
    static let chipAnniversaryBg = Color(rgb: 0xEDE1FB)
    /// 기념일 chip 글자.
    static let chipAnniversaryText = Color(rgb: 0x6D3AB2)

    // MARK: 드로워

    /// 드로워 강조 버튼 배경.
    static let drawerButtonBg = Color(rgb: 0xF5F5F7)
    /// 드로워 표시 옵션 체크박스 (Figma #599CFF).
    static let drawerCheckBlue = Color(rgb: 0x599CFF)
    /// 드로워 하단 액션바 상단 구분선 (#327).
    static let drawerBottomNavBorder = Color(rgb: 0xE7E7E7)
    /// 드로워 커플 헤더 — 상대방 미연결 자리 점선 (#335).
    static let drawerAddPartnerDash = Color(rgb: 0xC6C6C8)

    // MARK: 할 일 · 메뉴

    /// 할 일 미완료 체크박스 테두리 (#304).
    static let taskCheckBorder = Color(rgb: 0xAFAFB4)
    /// 정렬 드롭다운 메뉴 그림자 (검정 12%).
    static let menuShadow = Color(argb: 0x1F00_0000)
    /// 정렬 드롭다운 메뉴 외곽 1px 그림자 (검정 4%).
    static let menuOutlineShadow = Color(argb: 0x0A00_0000)

    // MARK: 알림 내역 (#303)

    /// 파트너 알림 아이콘 원 배경.
    static let notiPartnerBg = Color(rgb: 0xFFE5EA)
    /// 파트너 알림 아이콘.
    static let notiPartnerFg = calendarPink
    /// 리마인더 알림 아이콘 원 배경.
    static let notiReminderBg = Color(rgb: 0xE0F0FF)
    /// 리마인더 알림 아이콘.
    static let notiReminderFg = primaryBlue
    /// 공지 알림 아이콘 원 배경.
    static let notiAnnouncementBg = Color(rgb: 0xF0F0F2)
    /// 공지 알림 아이콘.
    static let notiAnnouncementFg = Color(rgb: 0x6B6B75)
    /// 업데이트 알림 아이콘 원 배경.
    static let notiUpdateBg = chipAnniversaryBg
    /// 업데이트 알림 아이콘.
    static let notiUpdateFg = calendarPurple

    // MARK: 커스텀 색상 스와치

    /// 커스텀 색상 스와치 무지개 링 (프로필 편집 · 커플 관리 공용).
    static let customSwatchRainbow: [Color] = [
        Color(rgb: 0xFF3B30), Color(rgb: 0xFF9500), Color(rgb: 0xFFCC00),
        Color(rgb: 0x34C759), Color(rgb: 0x008AFF), Color(rgb: 0xAF52DE),
        Color(rgb: 0xFF375F), Color(rgb: 0xFF3B30),
    ]

    // MARK: 더보기 (#385)

    /// 카드 내부 구분선.
    static let cardDivider = Color(rgb: 0xE5E5EA)
    /// 파괴적 액션 (로그아웃 등).
    static let destructiveRed = Color(rgb: 0xFF3B30)
    /// 최신 버전 상태 점.
    static let statusOkGreen = Color(rgb: 0x34C759)

    // MARK: 에브리타임 시간표 (#454)

    /// 강의 블록 색 (배경 파스텔 · 글자 진한 톤). blue · orange · green · pink · purple · yellow — Kotlin `paletteFor` 와 같은 순서.
    static let everytimeLecture: [(background: Color, foreground: Color)] = [
        (Color(rgb: 0xD6E8FF), Color(rgb: 0x005AB4)),
        (Color(rgb: 0xFFE1C8), Color(rgb: 0xB45A00)),
        (Color(rgb: 0xD3F0DC), Color(rgb: 0x147837)),
        (Color(rgb: 0xFFD7E1), Color(rgb: 0xB41937)),
        (Color(rgb: 0xE8D6F7), Color(rgb: 0x692DAF)),
        (Color(rgb: 0xFFF0BE), Color(rgb: 0x8C6E00)),
    ]

    // MARK: 날짜 상세 타임라인 (#546)

    /// 시간축 눈금선 (Figma #E5E5EA).
    static let timelineGridLine = cardDivider
    /// 시간축 「오전 9시」 라벨 (iOS labels/secondary, #3C3C43 60%).
    static let timelineHourLabel = Color(argb: 0x993C_3C43)
    /// 지금 시각 선 · 배지 (Figma #FF3B30).
    static let timelineNow = destructiveRed
    /// 지금 시각 배지 글자.
    static let timelineNowText = Color.white
    /// 블록 작성자 칩 배경 (흰색 85%).
    static let timelineChipBg = Color(argb: 0xD9FF_FFFF)
    /// 블록 제목 (iOS labels/primary).
    static let timelineTitle = Color.black
    /// 작성자가 섞인 할 일 묶음 배경 (Figma #F2F2F7).
    static let timelineMixedFill = surfaceGray
    /// 작성자가 섞인 할 일 묶음 왼쪽 바 (Figma #AEAEB2).
    static let timelineMixedBar = Color(rgb: 0xAEAEB2)
    /// 작성자가 섞인 할 일 묶음 시각 · 아이콘 (Figma #636366).
    static let timelineMixedText = Color(rgb: 0x636366)
    /// 빈 날 카드 · 펼친 할 일 묶음 카드 그림자 (검정 8%).
    static let timelineCardShadow = Color(argb: 0x1400_0000)
    /// 펼친 할 일 묶음 카드 배경.
    static let timelineCardBg = Color.white

    /// 타임라인 블록 배경 — 작성자 색을 흰 바탕에 14% 로 깐 불투명 파스텔 (Figma `#0EA5E9 → #E0F2FE` 비율).
    /// 블록 아래 눈금선이 비치지 않도록 불투명하게 합성한다.
    ///
    /// - Parameter tint: 작성자 색 (``OwnerColors``).
    /// - Returns: 블록 배경 색.
    static func timelineBlockFill(_ tint: Color) -> Color {
        Color.white.mix(with: tint, by: 0.14, in: .device)
    }

    /// 타임라인 블록 시각 · 칩 글자 — 작성자 색을 검정 쪽으로 30% 섞은 진한 톤 (Figma `#0EA5E9 → #0369A1` 비율).
    ///
    /// - Parameter tint: 작성자 색 (``OwnerColors``).
    /// - Returns: 시각 · 칩 글자 색.
    static func timelineBlockText(_ tint: Color) -> Color {
        tint.mix(with: .black, by: 0.3, in: .device)
    }

    #if DEBUG
    /// 프리뷰 · 렌더 테스트용 Figma 샘플 작성자 색 (나 #0EA5E9 · 상대방 #EC4899 · 우리 #8B5CF6).
    static let timelineSampleMe = Color(rgb: 0x0EA5E9)
    /// 상대방 샘플 색.
    static let timelineSamplePartner = Color(rgb: 0xEC4899)
    /// 우리 샘플 색.
    static let timelineSampleUs = Color(rgb: 0x8B5CF6)
    #endif

    // MARK: 위젯 글래스 (#529)
    //
    // 홈 화면 위젯 기본(Full color) 모드에서 Figma 「틴트 글래스」 톤을 흉내내는 배경 팔레트.
    // WidgetKit 은 배경화면 블러가 불가하므로 살짝 비치는 그라디언트 + 안쪽 테두리 하이라이트로 근사한다.
    // 앱과 달리 시스템 외관(라이트 · 다크)에 따라 위젯이 아래 두 세트 중 하나를 고른다.
    // 이 파일은 LinkerWidgetExtension 타깃에도 포함된다.

    /// 라이트 외관 글래스 그라디언트 시작 (좌상단, 페리윙클 88%).
    static let widgetGlassLightTop = Color(argb: 0xE066_76DC)
    /// 라이트 외관 글래스 그라디언트 끝 (우하단, 인디고 바이올렛 92%).
    static let widgetGlassLightBottom = Color(argb: 0xEB4C_49B5)
    /// 다크 외관 글래스 그라디언트 시작 (좌상단, 딥 블루 88%).
    static let widgetGlassDarkTop = Color(argb: 0xE042_4FAE)
    /// 다크 외관 글래스 그라디언트 끝 (우하단, 미드나잇 인디고 92%).
    static let widgetGlassDarkBottom = Color(argb: 0xEB24_2668)
    /// 상단 광택 (흰색 12%). 위에서 아래로 사라지는 sheen — 더 밝히면 흰 보조 글자 대비가 무너진다.
    static let widgetGlassSheen = Color(argb: 0x1FFF_FFFF)
    /// 안쪽 테두리 하이라이트 밝은 쪽 (흰색 75%, 좌상단).
    static let widgetGlassEdgeHighlight = Color(argb: 0xBFFF_FFFF)
    /// 안쪽 테두리 하이라이트 옅은 쪽 (흰색 15%, 우하단).
    static let widgetGlassEdgeFade = Color(argb: 0x26FF_FFFF)
    /// 글래스 위 기본 글자 (흰색).
    static let widgetGlassTextPrimary = Color.white
    /// 글래스 위 보조 글자 (흰색 75%). 시스템 다크 secondary(60%) 는 글래스 위에서 너무 흐려 별도 지정.
    static let widgetGlassTextSecondary = Color(argb: 0xBFFF_FFFF)
    /// 글래스 위 일요일 · 공휴일 숫자 (밝은 코랄 — 파란 배경 대비 확보).
    static let widgetGlassSunday = Color(rgb: 0xFFA3A8)
    /// 글래스 위 토요일 숫자 (밝은 스카이).
    static let widgetGlassSaturday = Color(rgb: 0xB8E2FF)
    /// 글래스 위 오늘 원 배경 (흰색).
    static let widgetGlassTodayCircle = Color.white
    /// 글래스 위 오늘 원 안 숫자 (인디고).
    static let widgetGlassTodayText = Color(rgb: 0x3A3F9E)
    /// 글래스 위 디데이 배지 · 구분선 등 옅은 흰 면 (흰색 22%).
    static let widgetGlassHairline = Color(argb: 0x38FF_FFFF)

    // MARK: 위젯 사진 배경 (#339)
    // 디데이 홈 위젯이 사진첩 사진을 배경으로 쓸 때 글래스 그라디언트 대신 깐다. 글자 색은 글래스 톤 (흰색) 그대로.

    /// 사진 위 어둡게 깔리는 scrim — 위쪽 (검정 25%).
    static let widgetPhotoScrimTop = Color(argb: 0x4000_0000)
    /// 사진 위 어둡게 깔리는 scrim — 아래쪽 (검정 60%). 큰 숫자 · 날짜가 아래에 있어 더 진하게.
    static let widgetPhotoScrimBottom = Color(argb: 0x9900_0000)
    /// 사진 파일을 읽지 못했을 때 바탕 (진회색).
    static let widgetPhotoPlaceholder = Color(rgb: 0x2C2C2E)
    /// 사진 배경 scrim 그라디언트 (위 → 아래).
    static let widgetPhotoScrim = LinearGradient(
        colors: [widgetPhotoScrimTop, widgetPhotoScrimBottom],
        startPoint: .top,
        endPoint: .bottom
    )

    // MARK: 미리보기 전용

    /// 리퀴드 글래스 톤 확인용 컬러풀 배경 (카탈로그 · `#Preview` 전용).
    static let previewGlassBackground = LinearGradient(
        colors: [Color(rgb: 0xFFB199), Color(rgb: 0xFF77A9), Color(rgb: 0x9F6FFF)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
    /// 시트 · 알림창 뒤 dim 근사 (카탈로그 전용).
    static let previewScrim = Color(argb: 0x8000_0000)

    // MARK: 캘린더 색 문자열 매핑

    /// `public.users.calendar_color` 문자열 → 팔레트 색.
    ///
    /// - 프리셋 id (`blue` / `mint` / ...) 는 하드코딩 팔레트를 반환한다.
    /// - 커스텀 hex (`#RRGGBB` · `#RRGGBBAA`) 는 파싱해 반환한다 (#247).
    /// - 알 수 없는 값 · 파싱 실패는 ``calendarBlue`` 로 fallback.
    ///
    /// - Parameter id: DB 에 저장된 색 id 또는 hex 문자열.
    /// - Returns: 표시할 색.
    static func calendarColor(for id: String?) -> Color {
        if let id, id.hasPrefix("#"), let parsed = Color(hexString: id) {
            return parsed
        }
        return calendarPresets.first { $0.id == id }?.color ?? calendarBlue
    }

    /// `id` 가 커스텀 hex (`#RRGGBB` · `#RRGGBBAA`) 형식인지. 프리셋 id 와 구분용.
    ///
    /// - Parameter id: DB 에 저장된 색 id 또는 hex 문자열.
    /// - Returns: 유효한 커스텀 hex 면 `true`.
    static func isCustomHexColorId(_ id: String?) -> Bool {
        guard let id, id.hasPrefix("#") else { return false }
        return Color(hexString: id) != nil
    }
}

extension Color {
    /// `0xRRGGBB` 정수로 불투명 sRGB 색을 만든다. 팔레트 정의 전용 — 화면 코드에서 직접 쓰지 않는다.
    ///
    /// - Parameter rgb: `0xRRGGBB`.
    fileprivate init(rgb: UInt32) {
        self.init(argb: 0xFF00_0000 | rgb)
    }

    /// `0xAARRGGBB` 정수로 sRGB 색을 만든다 (Compose `Color(0xAARRGGBB)` 와 같은 순서).
    ///
    /// - Parameter argb: `0xAARRGGBB`.
    fileprivate init(argb: UInt32) {
        self.init(
            .sRGB,
            red: Double((argb >> 16) & 0xFF) / 255,
            green: Double((argb >> 8) & 0xFF) / 255,
            blue: Double(argb & 0xFF) / 255,
            opacity: Double((argb >> 24) & 0xFF) / 255
        )
    }

    /// `"#RRGGBB"` · `"#RRGGBBAA"` 문자열로 색을 만든다. `#` 은 생략 가능, 대소문자 무관.
    /// 사용자가 고른 커스텀 캘린더 색 (DB 값) 을 복원할 때 쓴다.
    ///
    /// - Parameter hexString: hex 문자열.
    /// - Returns: 형식이 잘못되면 `nil`.
    init?(hexString: String) {
        let s = hexString.hasPrefix("#") ? String(hexString.dropFirst()) : hexString
        guard s.count == 6 || s.count == 8, let v = UInt32(s, radix: 16) else { return nil }
        if s.count == 8 {
            // RRGGBBAA → AARRGGBB
            self.init(argb: (v & 0xFF) << 24 | (v >> 8))
        } else {
            self.init(rgb: v)
        }
    }

    /// 색을 `"#RRGGBB"` (대문자) 로 변환. 알파는 무시한다.
    /// 커스텀 색상 시트에 프리셋 · 커스텀 상관없이 통일된 초기 hex 를 넘길 때 사용.
    ///
    /// - Returns: `"#RRGGBB"` 문자열.
    func rgbHexString() -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func h2(_ c: CGFloat) -> String {
            String(format: "%02X", Int((min(max(c, 0), 1) * 255).rounded()))
        }
        return "#\(h2(r))\(h2(g))\(h2(b))"
    }
}

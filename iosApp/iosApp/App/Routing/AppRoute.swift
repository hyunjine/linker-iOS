import Foundation

/// 앱 최상위 단계. 단계마다 자기 NavigationStack 을 갖고, 단계가 바뀌면 스택은 비워진다.
/// Kotlin `App.kt` 의 `AuthRoute` · `ProfileSetupRoute` · `MainRoute` (백스택 clear + add 로 교체되던 루트) 대응.
enum RootPhase: Hashable, Sendable {
    /// 스플래시 · 로그인 (`AuthGateView`). 세션 확정 · 부트스트랩 전, 또는 로그아웃 상태.
    case authGate
    /// 온보딩 프로필 설정. 프로필 미완성이 확정된 로그인 유저.
    case profileSetup
    /// 메인 셸 (캘린더 + 드로어 + 시트).
    case main
}

/// 일정 등록 화면 진입 시 기본으로 고를 종류. Kotlin `CreateScheduleRoute.initialType` ("task" | "schedule").
enum ScheduleEntryType: String, Hashable, Sendable {
    case schedule
    case task
}

/// 단계 안에서 push 하는 화면. Kotlin `App.kt` 의 NavKey 와 1:1 대응한다.
/// 연관값은 id · 날짜처럼 다시 조회할 키만 넘긴다 (목록 객체를 통째로 넘기지 않는다).
/// 각 case 의 화면은 `AppRoute+Destination.swift` 에서 매핑한다.
enum AppRoute: Hashable, Sendable {
    // MARK: 로그인 · 프로필 · 커플 (#449)
    case profileEdit
    case coupleLink
    case coupleInviteCode
    case coupleJoin

    // MARK: 메인 캘린더 · 일정 · 검색 (#450)
    /// 일정 등록 · 수정. [scheduleID] 가 nil 이면 신규, [initialDate] 는 신규 시 seed 할 날짜.
    case createSchedule(scheduleID: UUID? = nil, initialDate: Date? = nil, initialType: ScheduleEntryType? = nil)
    case search

    // MARK: 디데이 · 기념일 (#451)
    case dday
    case anniversaries

    // MARK: 할 일 (#452)
    case tasks

    // MARK: 사진첩 (#453)
    case photos
    /// 사진 상세. [scope] 가 있으면 그 사진들만 넘겨 본다 (사진 지도의 묶음, #613).
    case photoViewer(photoID: UUID, scope: [UUID]? = nil)
    /// 사진 지도 (#613).
    case photoMap

    // MARK: 더보기 · 알림 · 릴리즈 노트 · 에브리타임 (#454)
    case more
    case notifications
    case releaseNotes
    case everytimeTimetable

    // MARK: 앱 아이콘 변경 (#588)
    case appIcon
}

/// 메인 셸이 띄우는 시트. 화면 내부에서만 쓰는 시트는 그 화면이 직접 `.sheet` 로 관리하고,
/// 여러 화면 · 드로어에서 여는 시트만 여기 둔다.
enum AppSheet: Identifiable, Hashable, Sendable {
    /// 캘린더 날짜 상세 (#450). 내용은 메인 셸의 `MainModel` (environment) 을 쓴다.
    case dayDetail(date: Date)

    var id: Self { self }
}

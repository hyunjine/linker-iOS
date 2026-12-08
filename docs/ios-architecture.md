# iOS 앱 구조 (2.0.0 Swift)

2.0.0 은 Kotlin Multiplatform (`shared/`) 을 걷어내고 SwiftUI 네이티브로 다시 쓴다 (#443). 이 문서는 기능 이슈 (#449–#456) 가 따를 폴더 · 패턴 규칙이다 (#447).

- 최소 iOS 26.0 (Liquid Glass) · SwiftUI · Swift Concurrency · `@Observable`
- 백엔드: [supabase-swift](https://github.com/supabase/supabase-swift) (SPM, 2.x)

## 폴더

`iosApp/iosApp/` 는 Xcode 동기화 폴더라 파일을 만들면 자동으로 타깃에 들어간다 (pbxproj 수정 불필요).

| 폴더 | 내용 |
| --- | --- |
| `App/` | 진입점 (`LinkerApp`), 루트 (`RootView`) |
| `App/Routing/` | `RootPhase` · `AppRoute` · `AppSheet` · `AppRouter` · route → 화면 매핑 · 부트스트랩 (`AppBootstrapper`) |
| `App/Shell/` | 메인 셸 (NavigationStack + 드로어 + 시트, `MainModel` 소유), 온보딩 셸 |
| `Core/Config/` | `AppConfig` — Info.plist 로 주입된 설정값 |
| `Core/Supabase/` | `SupabaseProvider.client` — 앱 공유 클라이언트 |
| `Core/Session/` | `SessionManager` (세션 상태 · 검사 · 포그라운드 처리), `SessionPolicy` (순수 판정 규칙) |
| `Core/Concurrency/` | `withTimeout` 등 동시성 도우미 |
| `Core/Date/` | `CalendarDate` — 시간대 없는 날짜 (`yyyy-MM-dd`) |
| `Core/Events/` | 화면 간 재조회 신호 (`linkerProfileDidChange` · `linkerCoupleDidChange`) |
| `Core/Push/` | `PushService` (FCM · 권한 · 기기 등록 · 알림 탭), `SilentPushHandlers` (silent push 종류별 처리기) |
| `Core/Widget/` | `WidgetSync` · `WidgetPayloadBuilder` — App Group 위젯 payload |
| `Core/DeepLink/` | 알림 · 위젯 탭 딥링크 (`DeepLinkCenter`) |
| `Core/Outlook/` | MSAL · Graph · 재택 미러 동기화 (`OutlookSyncService`, `OutlookBackgroundSync`) |
| `Data/Models/` | DB row 와 1:1 인 `Codable` 모델 |
| `Data/Repositories/` | 테이블 · RPC 단위 Repository |
| `Features/<Name>/` | 기능 화면 (`<Name>View`) + 화면 모델 (`<Name>Model`) |
| `DesignSystem/` | 색 · 폰트 · Liquid Glass 컴포넌트 (#448 소유) |

앱 코드는 Kotlin 을 부르지 않는다 (#449–#456). `shared/` · `androidApp/` · Gradle 설정과 Xcode 의 Kotlin 빌드 단계는 #457 에서 제거했다.

## 설정값 흐름

```
iosApp/Configuration/Config.xcconfig  (+ gitignore 된 Local.xcconfig 가 있으면 override)
  → build setting (SUPABASE_HOST · SUPABASE_PUBLISHABLE_KEY)
  → iosApp/Info.plist  LinkerSupabaseURL = https://$(SUPABASE_HOST) · LinkerSupabasePublishableKey
  → AppConfig.supabaseURL · AppConfig.supabasePublishableKey
```

- xcconfig 는 `//` 를 주석으로 잘라 URL 을 못 담으므로 host 만 두고 Info.plist 에서 scheme 을 붙인다.
- 값은 모두 클라이언트 공개용 (publishable key · OAuth 공개 식별자) 이라 저장소에 둔다. Xcode Cloud 도 같은 파일을 쓴다.
- 새 설정값: xcconfig 키 → Info.plist 키 (`Linker` 접두사) → `AppConfig` 프로퍼티. 소스에 값을 직접 쓰지 않는다.

## 세션 · 라우팅

- `SessionManager.status`: `.initializing` → `.authenticated(Session)` / `.notAuthenticated`. supabase-swift auth 이벤트를 접은 값.
- `RootView` 가 `.task(id: status.kind)` 로 부트스트랩: 로그인 확정 → 프로필 조회 (재시도) → `.profileSetup` / `.main`. 1회만 (`router.bootstrapped`).
- 로그아웃 (`.notAuthenticated`) 이면 어디서든 `.authGate` 로 돌아간다. 화면이 직접 로그인 화면으로 이동하지 않는다 — 세션만 바꾼다.
- 포그라운드 복귀: `SessionManager.handleBecameActive` 가 서버까지 세션을 검사해 (`checkHealth`) 확실히 소멸했을 때만 로컬 세션을 지운다 (#437). 오프라인은 유지 (#424).
- 화면 밖 조회 (위젯 · silent push 등) 직전에는 `awaitUsableSession` 으로 "세션 없음" 이 "빈 결과" 로 보이지 않게 거른다.

## 화면 이동

- 환경에서 꺼내 메서드만 부른다: `@Environment(AppRouter.self) var router` → `router.push(.search)`, `router.present(.dayDetail(date:))`, `router.openDrawer()`, `router.goHome()`.
- 새 화면: `AppRoute` 에 case 추가 → `AppRoute+Destination.swift` switch 에 한 줄 → `Features/<Name>/<Name>View.swift`. 연관값은 id · 날짜처럼 다시 조회할 키만.
- 여러 곳에서 여는 시트만 `AppSheet` 에 둔다. 한 화면 안의 시트 · 다이얼로그는 그 화면의 `.sheet` 로.

## 데이터 패턴

```swift
// Data/Models — DB 컬럼과 1:1, CodingKeys 로 snake_case 명시
struct UserProfile: Codable, Identifiable, Hashable, Sendable { ... }

// Data/Repositories — 상태 없는 struct, client 주입, async throws
struct UsersRepository: Sendable {
    init(client: SupabaseClient = SupabaseProvider.client)
    func myProfile() async throws -> UserProfile?
}

// Features/<Name> — @MainActor @Observable 화면 모델, 화면이 @State 로 소유
@MainActor @Observable final class MainModel {
    enum State { case loading, loaded(UserProfile?), failed(String) }
    private(set) var state: State = .loading
    init(users: UsersRepository = UsersRepository())
    func load() async   // 화면의 .task / .refreshable 에서 호출
}
```

- 기준 예시: `Data/Models/UserProfile.swift` · `Data/Repositories/UsersRepository.swift` · `Features/Main/MainModel.swift`.
- update body 에서 NULL 을 보내야 하면 합성 `Encodable` (nil = 키 생략) 대신 `encode(to:)` 를 직접 쓴다 (`UsersRepository` 의 `ProfilePatch` 참고).
- 날짜 · 시각 컬럼은 우선 DB 문자열 그대로 둔다 (`yyyy-MM-dd`, ISO 8601). 화면에서 변환이 잦아지면 공용 포매터를 `Core/` 에 둔다.
- 오류는 Repository 에서 그대로 던지고, 표시 · 재시도는 화면 모델이 정한다. 삼키는 메서드는 문서에 밝힌다.

## 코드 규칙

- 선언부 문서 주석은 `///`, 매개변수가 있으면 `- Parameter(s):` · `- Returns:` 를 쓴다.
- 색 · 폰트 · 공용 컴포넌트는 `DesignSystem/` (#448) 것만 쓴다. 기능 폴더에 색을 정의하지 않는다.
- 날짜 · 시각 선택은 iOS 기본 피커만 쓴다 (#472): 폼 행은 `AppDatePicker` (`DatePicker` `.compact`, 시각 5분 단위),
  고르는 즉시 저장되는 곳은 `.calendarPickerSheet` (`.graphical` + "완료"), 날짜로 이동 (메인 제목) 은 `.calendarPopover` (`.graphical` 팝오버, #491).
  커스텀 휠 시트를 새로 만들지 않는다.
- UI 상태 타입은 `@MainActor`, Repository · 모델은 `Sendable`.

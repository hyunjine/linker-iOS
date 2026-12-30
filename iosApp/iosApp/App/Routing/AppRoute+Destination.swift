import SwiftUI

/// route → 화면. 기능 화면은 `Features/<Name>/` 에 있고, 여기서는 연관값을 넘기기만 한다.
/// 새 route 를 추가하면 이 switch 에 한 줄 추가한다.
///
/// `navigationDestination` 클로저에서 거대한 `@ViewBuilder switch` 를 직접 돌려주지 않고 이 작은 View 로 감싼다 (#476).
/// switch 결과는 route 개수만큼 중첩된 `_ConditionalContent` 라 값이 크고, 클로저가 그것을 스택에 복사 · 해제하다
/// 앱이 죽었다. 클로저는 route 하나만 담은 이 값만 만들고, 큰 값은 SwiftUI 가 이 View 의 `body` 로 다룬다.
struct AppRouteDestination: View {
    /// 띄울 화면의 route.
    let route: AppRoute

    var body: some View {
        switch route {
        case .profileEdit: ProfileEditView()
        case .coupleLink: CoupleLinkView()
        case .coupleInviteCode: CoupleInviteCodeView()
        case .coupleJoin: CoupleJoinView()
        case let .createSchedule(scheduleID, initialDate, initialType):
            CreateScheduleView(scheduleID: scheduleID, initialDate: initialDate, initialType: initialType)
        case .search: SearchView()
        case .dday: DdayView()
        case .anniversaries: AnniversariesView()
        case .tasks: TasksView()
        case .photos: PhotosView()
        case let .photoViewer(photoID, scope): PhotoViewerView(photoID: photoID, scope: scope)
        case .photoMap: PhotoMapView()
        case .more: MoreView()
        case .notifications: NotificationsView()
        case .releaseNotes: ReleaseNotesView()
        case .appIcon: AppIconView()
        case .everytimeTimetable: EverytimeTimetableView()
        }
    }
}

/// sheet → 화면. `AppRouteDestination` 과 같은 이유로 `.sheet(item:)` 클로저는 이 작은 View 만 만든다 (#476).
struct AppSheetContent: View {
    /// 띄울 시트.
    let sheet: AppSheet

    var body: some View {
        switch sheet {
        case let .dayDetail(date): DayDetailSheet(date: date)
        }
    }
}

extension AppRoute {
    /// route 의 화면. `navigationDestination(for: AppRoute.self) { $0.destination }` 로 쓴다.
    var destination: AppRouteDestination { AppRouteDestination(route: self) }
}

extension AppSheet {
    /// sheet 의 화면. `.sheet(item:) { $0.content }` 로 쓴다.
    var content: AppSheetContent { AppSheetContent(sheet: self) }
}

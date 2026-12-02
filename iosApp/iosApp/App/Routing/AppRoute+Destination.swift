import SwiftUI

extension AppRoute {
    /// route → 화면. 기능 화면은 `Features/<Name>/` 에 있고, 여기서는 연관값을 넘기기만 한다.
    /// 새 route 를 추가하면 이 switch 에 한 줄 추가한다.
    @ViewBuilder
    var destination: some View {
        switch self {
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
        case let .photoViewer(photoID): PhotoViewerView(photoID: photoID)
        case .more: MoreView()
        case .notifications: NotificationsView()
        case .releaseNotes: ReleaseNotesView()
        case .everytimeTimetable: EverytimeTimetableView()
        }
    }
}

extension AppSheet {
    /// sheet → 화면.
    @ViewBuilder
    var content: some View {
        switch self {
        case let .dayDetail(date): DayDetailSheet(date: date)
        case .yearMonthPicker: YearMonthPickerSheet()
        }
    }
}

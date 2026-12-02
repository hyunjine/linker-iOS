import SwiftUI

/// 디데이 화면 (Kotlin `DdayRoute`, #329). 드로어 "기념일" 진입.
///
/// 상태별로 스켈레톤 (``DdayLoadingContent``) · 미설정 (``DdayEmptyContent``) · 설정됨 (``DdayFilledContent``) ·
/// 조회 실패 (``LoadFailedContent``) 를 그린다.
/// 진입할 때와 포그라운드로 돌아올 때 다시 조회한다 (Kotlin `LifecycleResumeEffect`).
struct DdayView: View {
    @State private var model: DdayModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(MainModel.self) private var mainModel: MainModel?

    /// - Parameter model: 화면 모델. nil 이면 실제 Repository 를 쓰는 모델.
    init(model: DdayModel? = nil) {
        _model = State(initialValue: model ?? DdayModel())
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinkerColor.surfaceGray)
            .linkerNavigationBar(title: "디데이")
            .task { await model.refresh() }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                Task { await model.refresh() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            DdayLoadingContent()
        case .empty:
            DdayEmptyContent(onConfirmDate: save)
        case let .filled(filled):
            DdayFilledContent(filled: filled, onEditAnchor: save)
        case .failed:
            LoadFailedContent("디데이를 불러오지 못했어요") {
                Task { await model.retry() }
            }
        }
    }

    private func save(_ day: CalendarDate) {
        Task {
            await model.saveAnchor(day)
            // milestone 이 공동 캘린더에 다시 쓰였으니 메인 달력도 다시 받는다.
            mainModel?.refreshSchedules()
            WidgetSync.requestRefresh()  // 디데이 위젯
        }
    }
}

/// 디데이 날짜 선택 범위: 과거 100년 1월 1일 ~ 오늘 (미래 디데이 = 카운트다운은 Kotlin 에서도 후속).
///
/// - Parameter today: 오늘.
/// - Returns: 피커 범위.
func ddayPickerRange(today: CalendarDate) -> ClosedRange<Date> {
    CalendarDate(year: today.year - 100, month: 1, day: 1).date...today.date
}

#if DEBUG
#Preview("Loading") {
    NavigationStack { DdayView(model: DdayModel(previewState: .loading)) }
}

#Preview("Empty") {
    NavigationStack { DdayView(model: DdayModel(previewState: .empty)) }
}

#Preview("Failed") {
    NavigationStack { DdayView(model: DdayModel(previewState: .failed)) }
}

#Preview("Filled") {
    NavigationStack {
        DdayView(model: DdayModel(previewState: .filled(.init(
            anchor: CalendarDate(year: 2025, month: 3, day: 22),
            today: CalendarDate(year: 2025, month: 6, day: 27),
            myImageURL: nil, myName: "현진",
            partnerImageURL: nil, partnerName: "민교"
        ))))
    }
}
#endif

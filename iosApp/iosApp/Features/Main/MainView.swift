import SwiftUI

/// 메인 (캘린더) 화면. #450 에서 캘린더로 채운다. 지금은 셸 동작 확인용으로 프로필 닉네임과 이동 버튼만 둔다.
struct MainView: View {
    @Environment(AppRouter.self) private var router
    @State private var model = MainModel()

    var body: some View {
        List {
            Section("내 프로필") {
                switch model.state {
                case .loading:
                    ProgressView()
                case let .loaded(profile):
                    Text(profile?.nickname ?? "(닉네임 없음)")
                case let .failed(message):
                    Text(message).foregroundStyle(.red)
                }
            }
            Section("셸 확인") {
                Button("일정 추가") { router.push(.createSchedule(initialDate: .now, initialType: .schedule)) }
                Button("날짜 상세 시트") { router.present(.dayDetail(date: .now)) }
                Button("연 · 월 선택 시트") { router.present(.yearMonthPicker) }
            }
        }
        .navigationTitle("캘린더")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("메뉴", systemImage: "line.3.horizontal") { router.openDrawer() }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("검색", systemImage: "magnifyingglass") { router.push(.search) }
                Button("알림", systemImage: "bell") { router.push(.notifications) }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
    }
}

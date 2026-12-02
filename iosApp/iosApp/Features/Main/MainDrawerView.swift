import SwiftUI

/// 메인 좌측 드로어 내용. Kotlin `MainDrawer.kt` 의 진입점 목록 대응 — #450 이 실제 내용 (프로필 · 표시 설정 등) 으로 채운다.
struct MainDrawerView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        List {
            Section {
                Button("프로필 편집") { router.push(.profileEdit) }
                Button("상대방 연결") { router.push(.coupleLink) }
            }
            Section {
                Button("할 일") { router.push(.tasks) }
                Button("사진첩") { router.push(.photos) }
                Button("에브리타임 시간표") { router.push(.everytimeTimetable) }
            }
            Section {
                Button("기념일") { router.push(.dday) }
                Button("더보기") { router.push(.more) }
            }
        }
    }
}

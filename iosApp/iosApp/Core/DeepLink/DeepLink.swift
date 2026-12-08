import Foundation
import Observation
import SwiftUI

/// 앱 밖 (푸시 알림 탭 · 위젯 탭) 에서 들어온 이동 요청 (#456). [DeepLinkCenter] 에 쌓였다가 메인 단계가 준비되면 [AppRouter] 로 적용된다.
enum DeepLink: Hashable, Sendable {
    /// 오늘 날짜 상세 시트.
    case today
    /// 특정 날짜 상세 시트.
    case day(Date)
    /// 일정 · 할 일 하나 — 조회해서 그 날짜 상세로 간다. 삭제됐거나 안 보이면 알림 내역.
    case schedule(id: UUID)
    /// 알림 내역.
    case notifications
    /// 릴리즈 노트.
    case releaseNotes
    /// 디데이.
    case dday
    /// 할 일.
    case tasks
    /// 사진첩 (#526 상대방 사진 추가 알림).
    case photos

    /// 위젯 · 내부 URL (`linker://widget/<target>`) 해석.
    ///
    /// | URL | 이동 |
    /// | --- | --- |
    /// | `linker://widget/today` · `calendar` | 오늘 날짜 상세 |
    /// | `linker://widget/tasks` | 할 일 |
    /// | `linker://widget/dday` | 디데이 |
    /// | `linker://widget/photos` | 사진첩 (「우리 사진」 위젯, #561) |
    ///
    /// - Parameter url: 열린 URL. 다른 스킴 (Google · MSAL 콜백) 이면 nil.
    init?(url: URL) {
        guard url.scheme == "linker", url.host() == "widget" else { return nil }
        switch url.pathComponents.dropFirst().first {
        case "today", "calendar": self = .today
        case "tasks": self = .tasks
        case "dday": self = .dday
        case "photos": self = .photos
        default: return nil
        }
    }

    /// 푸시 data payload 해석. 서버 Edge Function 이 보내는 키 기준:
    /// - `send-schedule-push`: `schedule_id` · `couple_id` · `action` (insert/update/delete) 또는 `reason = start_reminder`
    /// - `send-announcement`: `reason = announcement`
    /// - `broadcast-release-note`: `reason = release_note` · `version`
    /// - `send-photo-push`: `reason = photo_added` · `couple_id` · `photo_id` · `taken_on` · `count` (#526)
    ///
    /// - Parameter data: FCM data (문자열 값만).
    /// - Returns: 이동 요청. 해당 없으면 nil (앱만 연다).
    init?(pushData data: [String: String]) {
        switch data["reason"] {
        case "release_note":
            self = .releaseNotes
            return
        case "announcement":
            self = .notifications
            return
        case "photo_added":
            self = .photos
            return
        default:
            break
        }
        guard let raw = data["schedule_id"], let id = UUID(uuidString: raw) else { return nil }
        self = data["action"] == "delete" ? .notifications : .schedule(id: id)
    }
}

/// 처리 대기 중인 딥링크 보관소. 앱에 하나 ([shared]) — 푸시 delegate · `onOpenURL` 이 넣고 [DeepLinkHandler] 가 꺼낸다.
/// 콜드 스타트 (알림 탭으로 실행) 에선 로그인 · 부트스트랩이 끝난 뒤에 적용된다.
@MainActor
@Observable
final class DeepLinkCenter {

    /// 앱 공유 인스턴스.
    static let shared = DeepLinkCenter()

    /// 적용 대기 중인 링크. 새 링크가 오면 덮어쓴다.
    private(set) var pending: DeepLink?

    /// 링크를 넣는다.
    ///
    /// - Parameter link: 이동 요청.
    func open(_ link: DeepLink) {
        print("[DeepLink] open \(link)")
        pending = link
    }

    /// 대기 중인 링크를 꺼낸다.
    ///
    /// - Returns: 링크. 없으면 nil.
    func take() -> DeepLink? {
        defer { pending = nil }
        return pending
    }
}

/// 메인 단계가 준비되면 대기 중인 딥링크를 라우터에 적용한다. `RootView` 에 붙인다 (`.handlesDeepLinks()`).
struct DeepLinkHandler: ViewModifier {
    @Environment(AppRouter.self) private var router
    @State private var center = DeepLinkCenter.shared
    private let schedules = SchedulesRepository()

    func body(content: Content) -> some View {
        content.task(id: Trigger(link: center.pending, ready: router.phase == .main && router.bootstrapped)) {
            guard router.phase == .main, router.bootstrapped, let link = center.take() else { return }
            // take() 가 pending 을 비우면 이 task 가 취소되므로 적용 (일정 조회 포함) 은 별도 Task 로.
            Task { await apply(link) }
        }
    }

    /// 링크 → 라우터 이동.
    ///
    /// - Parameter link: 이동 요청.
    private func apply(_ link: DeepLink) async {
        switch link {
        case .today:
            showDay(Calendar.current.startOfDay(for: Date()))
        case let .day(date):
            showDay(date)
        case let .schedule(id):
            let row = try? await schedules.schedule(id: id)
            if let row, let date = Self.localDate(row.startDate) {
                showDay(date)
            } else {
                print("[DeepLink] 일정 \(id) 조회 불가 — 알림 내역으로")
                push(.notifications)
            }
        case .notifications: push(.notifications)
        case .releaseNotes: push(.releaseNotes)
        case .dday: push(.dday)
        case .tasks: push(.tasks)
        case .photos: push(.photos)
        }
    }

    /// 스택을 비우고 날짜 상세 시트를 띄운다.
    ///
    /// - Parameter date: 날짜 (기기 시간대 자정).
    private func showDay(_ date: Date) {
        router.popToRoot()
        router.present(.dayDetail(date: date))
    }

    /// 시트 · 스택을 비우고 화면 하나를 쌓는다.
    ///
    /// - Parameter route: 쌓을 화면.
    private func push(_ route: AppRoute) {
        router.dismissSheet()
        router.popToRoot()
        router.push(route)
    }

    /// `yyyy-MM-dd` → 기기 시간대 자정.
    ///
    /// - Parameter string: 날짜 문자열.
    /// - Returns: 날짜. 형식 오류면 nil.
    private static func localDate(_ string: String) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// `.task(id:)` 재시작 키.
    private struct Trigger: Equatable {
        let link: DeepLink?
        let ready: Bool
    }
}

extension View {
    /// 대기 중인 딥링크 (푸시 · 위젯 탭) 를 메인 단계에서 적용한다.
    ///
    /// - Returns: 딥링크를 처리하는 뷰.
    func handlesDeepLinks() -> some View {
        modifier(DeepLinkHandler())
    }
}

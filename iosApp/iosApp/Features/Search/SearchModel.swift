import SwiftUI
import Observation

/// 검색 결과 — 스케줄 한 건. 탭하면 편집 화면.
struct SearchScheduleItem: Identifiable, Hashable {
    let id: UUID
    let title: String
    let date: CalendarDate
    let ownerColor: Color
}

/// 검색 결과 — 기념일 한 건. 탭하면 기념일 목록.
struct SearchAnniversaryItem: Identifiable, Hashable {
    let id: UUID
    let title: String
    let date: CalendarDate
    let repeatYearly: Bool
}

/// 스케줄 · 기념일 통합 검색 상태. Kotlin `SearchViewModel.kt` · `SearchScreen.kt` 의 debounce 로직 이식.
@MainActor
@Observable
final class SearchModel {

    /// 화면 상태.
    enum State: Equatable {
        /// 검색어 없음 — 안내 문구.
        case hint
        /// 첫 결과를 기다리는 중.
        case loading
        /// 결과 없음.
        case empty
        /// 결과 있음.
        case results
    }

    /// 입력 중인 검색어.
    var query = ""
    private(set) var schedules: [SearchScheduleItem] = []
    private(set) var anniversaries: [SearchAnniversaryItem] = []
    private(set) var busy = false

    /// 입력 후 검색까지 대기.
    static let debounce: Duration = .milliseconds(300)

    /// 지금 그릴 상태. 검색 중이어도 이전 결과가 있으면 결과를 유지한다 (Kotlin 과 같음).
    var state: State {
        if query.trimmingCharacters(in: .whitespaces).isEmpty { return .hint }
        let isEmpty = schedules.isEmpty && anniversaries.isEmpty
        if busy && isEmpty { return .loading }
        return isEmpty ? .empty : .results
    }

    @ObservationIgnored private let schedulesRepository: SchedulesRepository
    @ObservationIgnored private let anniversariesRepository: AnniversariesRepository
    @ObservationIgnored private let users: UsersRepository
    @ObservationIgnored private var colors = OwnerColors.default
    @ObservationIgnored private var viewerID: UUID?
    @ObservationIgnored private var colorsLoaded = false

    /// - Parameters:
    ///   - schedules: 일정 Repository.
    ///   - anniversaries: 기념일 Repository.
    ///   - users: 프로필 Repository (소유자 색).
    init(
        schedules: SchedulesRepository = SchedulesRepository(),
        anniversaries: AnniversariesRepository = AnniversariesRepository(),
        users: UsersRepository = UsersRepository()
    ) {
        self.schedulesRepository = schedules
        self.anniversariesRepository = anniversaries
        self.users = users
    }

    /// 소유자 색을 정한다. 메인 캘린더 색을 받으면 그대로 쓰고, 없으면 프로필을 읽는다.
    ///
    /// - Parameters:
    ///   - ownerColors: 메인 캘린더가 이미 계산한 색. nil 이면 직접 조회.
    ///   - viewerID: 보는 유저 id.
    func loadColors(ownerColors: OwnerColors?, viewerID: UUID?) async {
        guard !colorsLoaded else { return }
        colorsLoaded = true
        if let ownerColors, let viewerID {
            colors = ownerColors
            self.viewerID = viewerID
            return
        }
        let mine = try? await users.myProfile()
        let partner = try? await users.partnerProfile()
        colors = OwnerColors(
            me: LinkerColor.calendarColor(for: mine?.calendarColor),
            partner: LinkerColor.calendarColor(for: partner?.calendarColor ?? "pink"),
            us: LinkerColor.calendarPurple
        )
        self.viewerID = mine?.id
    }

    /// 검색어가 바뀌면 300ms 뒤 검색한다. 화면의 `.task(id: query)` 에서 불러 이전 입력은 자동 취소된다.
    func searchDebounced() async {
        let q = query
        guard !q.trimmingCharacters(in: .whitespaces).isEmpty else {
            schedules = []
            anniversaries = []
            busy = false
            return
        }
        do { try await Task.sleep(for: Self.debounce) } catch { return }
        busy = true
        async let s = searchSchedules(q)
        async let a = searchAnniversaries(q)
        let (scheduleItems, anniversaryItems) = await (s, a)
        guard !Task.isCancelled else { return }
        schedules = scheduleItems
        anniversaries = anniversaryItems
        busy = false
    }

    private func searchSchedules(_ q: String) async -> [SearchScheduleItem] {
        do {
            return try await schedulesRepository.search(q).compactMap { row in
                guard let date = CalendarDate(iso: row.startDate) else { return nil }
                return SearchScheduleItem(
                    id: row.id, title: row.title, date: date,
                    ownerColor: colors.color(for: row.ownerKind(forViewer: viewerID))
                )
            }
        } catch {
            print("[Search] schedules 실패: \(error)")
            return []
        }
    }

    private func searchAnniversaries(_ q: String) async -> [SearchAnniversaryItem] {
        do {
            return try await anniversariesRepository.search(q).compactMap { row in
                guard let date = CalendarDate(iso: row.date) else { return nil }
                return SearchAnniversaryItem(id: row.id, title: row.title, date: date, repeatYearly: row.repeatYearly)
            }
        } catch {
            print("[Search] anniversaries 실패: \(error)")
            return []
        }
    }
}

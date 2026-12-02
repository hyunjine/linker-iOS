import Foundation
import Observation
import Supabase

/// 할 일 내역 화면 (#304) 상태 · 로딩. Kotlin `TasksViewModel` 이식.
///
/// - "남은 일" = 오늘까지 마감인 미완료 할 일 (``SchedulesRepository/listOpenTasks(upTo:)`` — 위젯과 같은 기준).
/// - "끝낸 일" = 완료된 할 일 전체 (``SchedulesRepository/listDoneTasks()``).
/// - 보는 사람 관점 owner 가 `me` · `us` 인 것만 노출. 상대방 할 일은 뺀다.
///
/// 두 탭 데이터를 한 번에 받아 두고 탭 전환 · 정렬은 로컬에서만 한다 (재조회 없음).
@MainActor
@Observable
final class TasksModel {

    /// 상단 세그먼트 탭.
    enum Tab: CaseIterable, Hashable {
        case open
        case done

        /// 탭 라벨.
        var label: String {
            switch self {
            case .open: "남은 일"
            case .done: "끝낸 일"
            }
        }
    }

    /// 정렬 기준. 기준 날짜는 할 일 날짜 (start_date).
    enum Sort: CaseIterable, Hashable {
        case newest
        case oldest

        /// 메뉴 라벨.
        var label: String {
            switch self {
            case .newest: "최신순"
            case .oldest: "과거순"
            }
        }
    }

    /// 리스트 한 줄.
    struct Item: Identifiable, Hashable {
        /// schedules.id — 편집 진입 · 토글에 사용.
        let id: UUID
        /// 제목.
        let title: String
        /// 할 일 날짜 (start_date).
        let date: TaskDay
        /// 완료 여부. 어느 탭에 속할지 정한다.
        var isDone: Bool
    }

    /// 최초 (스켈레톤) 로딩 중.
    private(set) var isLoading = true
    /// 로딩 실패 메시지. nil 이면 정상.
    private(set) var errorMessage: String?
    /// 두 탭 전체 할 일. 화면 표시는 ``visibleItems``.
    private(set) var items: [Item] = []
    /// 현재 탭.
    var tab: Tab = .open
    /// 현재 정렬.
    var sort: Sort = .newest

    /// 한 번이라도 목록을 받아 왔는지. 이후 화면 복귀 (편집 후 등) 는 조용히 갱신한다.
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private let schedules: SchedulesRepository
    @ObservationIgnored private let viewerID: @Sendable () -> UUID?

    /// - Parameters:
    ///   - schedules: 할 일 조회 · 토글에 쓸 Repository.
    ///   - viewerID: 보는 유저 id. 기본은 현재 로그인 유저.
    ///
    /// `nonisolated` — 화면 init 기본 인자 (비격리 문맥) 에서 만들 수 있도록. 저장 프로퍼티 대입만 한다.
    nonisolated init(
        schedules: SchedulesRepository = SchedulesRepository(),
        viewerID: @escaping @Sendable () -> UUID? = { SupabaseProvider.client.auth.currentUser?.id }
    ) {
        self.schedules = schedules
        self.viewerID = viewerID
    }

    /// 현재 탭 · 정렬이 적용된 리스트. 같은 날짜끼리는 제목순으로 고정해 순서가 튀지 않게 한다.
    var visibleItems: [Item] {
        items
            .filter { $0.isDone == (tab == .done) }
            .sorted { a, b in
                if a.date != b.date {
                    return sort == .newest ? a.date > b.date : a.date < b.date
                }
                return a.title < b.title
            }
    }

    /// 화면이 나타날 때마다 부른다. 첫 진입은 스켈레톤 로딩, 이후 (편집 화면에서 돌아올 때 등) 는 조용히 갱신.
    /// Kotlin `scheduleRefreshTick` 변경 시 `load(silent = true)` 대응.
    func onAppear() async {
        #if DEBUG
        if isPreview { return }
        #endif
        await load(silent: hasLoaded)
    }

    /// 서버에서 두 탭 데이터를 다시 받는다.
    ///
    /// - Parameter silent: true 면 스켈레톤 없이 백그라운드 갱신. 실패해도 기존 리스트를 유지한다.
    func load(silent: Bool = false) async {
        if !silent {
            isLoading = true
            errorMessage = nil
        }
        do {
            // 스켈레톤을 띄운 로딩만 최소 노출 시간 보장 (#406). silent 갱신은 바로 반영.
            let fetched: [Item]
            if silent {
                fetched = try await fetchItems()
            } else {
                fetched = try await withSkeletonMinDuration { try await fetchItems() }
            }
            items = fetched
            isLoading = false
            errorMessage = nil
            hasLoaded = true
        } catch is CancellationError {
            return
        } catch {
            if Task.isCancelled { return }
            print("[Tasks] fetch 실패: \(error)")
            if !silent {
                isLoading = false
                let message = error.localizedDescription
                errorMessage = message.trimmingCharacters(in: .whitespaces).isEmpty ? "네트워크 오류" : message
            }
        }
    }

    /// 체크박스 토글. 즉시 반대 탭으로 옮기고 (옵티미스틱), 서버 반영에 실패하면 되돌린다.
    /// 화면을 떠나도 반영이 끝나도록 화면 수명과 분리된 Task 로 보낸다.
    ///
    /// - Parameter id: 토글할 할 일 id.
    func toggleDone(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let before = items[index]
        let done = !before.isDone
        items[index].isDone = done
        Task {
            do {
                try await schedules.setTaskDone(id: id, done: done)
                WidgetSync.refresh()
            } catch {
                print("[Tasks] setTaskDone 실패: \(error)")
                if let i = items.firstIndex(where: { $0.id == id }) { items[i] = before }
            }
        }
    }

    /// 두 탭 rows 를 동시에 받아 화면용 항목으로 바꾼다. 상대방 할 일은 뺀다.
    ///
    /// - Returns: 남은 일 + 끝낸 일.
    private func fetchItems() async throws -> [Item] {
        let schedules = schedules
        async let open = schedules.listOpenTasks(upTo: TaskDay.today.isoString)
        async let done = schedules.listDoneTasks()
        let rows = try await open + done
        let viewer = viewerID()
        return rows
            .filter { $0.ownerKind(forViewer: viewer) != "partner" }
            .compactMap { row in
                guard let day = TaskDay(isoString: row.startDate) else { return nil }
                return Item(id: row.id, title: row.title, date: day, isDone: row.isDone)
            }
    }

    #if DEBUG
    /// 프리뷰 모델이면 조회하지 않는다.
    @ObservationIgnored private var isPreview = false

    /// 프리뷰 · 화면 확인용. 네트워크 없이 로드된 상태를 만든다.
    ///
    /// - Parameter items: 보여 줄 항목.
    /// - Returns: 로드 완료 상태의 모델.
    static func preview(items: [Item]) -> TasksModel {
        let model = TasksModel(viewerID: { nil })
        model.items = items
        model.isLoading = false
        model.hasLoaded = true
        model.isPreview = true
        return model
    }
    #endif
}

/// 시간대 없는 날짜 (Kotlin `LocalDate`). `yyyy-MM-dd` 문자열과 오간다.
struct TaskDay: Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    /// 기기 시간대 기준 오늘.
    static var today: TaskDay {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return TaskDay(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// - Parameters:
    ///   - year: 연.
    ///   - month: 월 (1–12).
    ///   - day: 일.
    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// `yyyy-MM-dd` 문자열에서 만든다. 형식이 다르면 nil.
    ///
    /// - Parameter isoString: DB 날짜 문자열.
    init?(isoString: String) {
        let parts = isoString.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// `yyyy-MM-dd`.
    var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// 며칠 더한 날짜.
    ///
    /// - Parameter days: 더할 일수 (음수면 과거).
    /// - Returns: 결과 날짜.
    func adding(days: Int) -> TaskDay {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let base = calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date()
        let moved = calendar.date(byAdding: .day, value: days, to: base) ?? base
        let c = calendar.dateComponents([.year, .month, .day], from: moved)
        return TaskDay(year: c.year ?? year, month: c.month ?? month, day: c.day ?? day)
    }

    static func < (lhs: TaskDay, rhs: TaskDay) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// 행 우측 날짜 라벨. 오늘 · 어제 · 내일은 단어로, 올해는 `M.d`, 다른 해는 `yy.M.d`.
    ///
    /// - Parameter today: 기준일.
    /// - Returns: 표시 문자열.
    func label(relativeTo today: TaskDay) -> String {
        switch self {
        case today: return "오늘"
        case today.adding(days: -1): return "어제"
        case today.adding(days: 1): return "내일"
        default:
            let md = "\(month).\(day)"
            return year == today.year ? md : String(format: "%02d.", year % 100) + md
        }
    }
}

import Foundation
import Observation

/// 알림 종류. 행 아이콘 · 색을 정한다.
enum NotificationKind: String, Sendable {
    /// 상대방이 일정 · 할 일을 추가 · 수정 · 삭제.
    case partner
    /// 일정 · 할 일 시작 리마인더.
    case reminder
    /// 관리자 공지.
    case announcement
    /// 새 버전 안내.
    case update
}

/// 알림 한 건 (화면 모델).
struct NotificationItem: Identifiable, Hashable, Sendable {
    /// notifications.id.
    let id: UUID
    /// 종류.
    let kind: NotificationKind
    /// 제목.
    let title: String
    /// 본문.
    let body: String
    /// 받은 시각.
    let receivedAt: Date

    /// 서버 row → 화면 모델. 알 수 없는 kind · 깨진 시각이면 nil (건너뛴다).
    ///
    /// - Parameter record: 서버 row.
    init?(record: NotificationRecord) {
        guard let kind = NotificationKind(rawValue: record.kind),
              let at = Self.parseTimestamp(record.createdAt) else { return nil }
        self.init(id: record.id, kind: kind, title: record.title, body: record.body, receivedAt: at)
    }

    /// - Parameters:
    ///   - id: 알림 id.
    ///   - kind: 종류.
    ///   - title: 제목.
    ///   - body: 본문.
    ///   - receivedAt: 받은 시각.
    init(id: UUID, kind: NotificationKind, title: String, body: String, receivedAt: Date) {
        self.id = id
        self.kind = kind
        self.title = title
        self.body = body
        self.receivedAt = receivedAt
    }

    /// timestamptz 문자열 (`2026-09-23T01:37:33.655123+00:00` · 소수초 자릿수 무관 · 없음) → `Date`.
    /// 소수초는 분 단위 라벨에 필요 없어 버리고 파싱한다 (포매터가 6자리 소수초를 못 읽는 경우 방지).
    ///
    /// - Parameter text: ISO 8601 문자열.
    /// - Returns: 파싱한 시각. 형식이 다르면 nil.
    static func parseTimestamp(_ text: String) -> Date? {
        let withoutFraction = text.replacing(/\.\d+/, with: "", maxReplacements: 1)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: withoutFraction)
    }
}

/// 같은 날 받은 알림 묶음.
struct NotificationGroup: Identifiable, Hashable, Sendable {
    /// 그룹 라벨 — `오늘` · `어제` · `9월 20일 (토)`.
    let label: String
    /// 최신순 알림.
    let items: [NotificationItem]
    /// `items` 와 같은 순서의 우측 시간 라벨.
    let timeLabels: [String]

    var id: String { label }
}

/// 알림 내역 화면 (#303) 상태 · 로딩. Kotlin `NotificationsViewModel` 이식.
/// 진입마다 최근 30일치를 새로 받아 날짜별로 묶는다 (캐시 · realtime · 읽음 처리 없음).
@MainActor
@Observable
final class NotificationsModel {

    /// 화면 상태.
    enum State: Equatable {
        /// 최초 로딩 (로딩 스피너).
        case loading
        /// 조회 실패 (다시 시도 버튼).
        case failed(String)
        /// 날짜별 묶음 (최신 날짜 먼저). 비었으면 빈 상태.
        case loaded([NotificationGroup])
    }

    /// 알림 보관 기간. 서버 pg_cron 정리 주기 (30일) 와 맞춘다.
    static let retention: TimeInterval = 30 * 24 * 60 * 60

    /// 당겨서 새로고침 인디케이터 최소 노출 시간 (#365).
    static let minRefreshDuration: Duration = .milliseconds(500)

    /// 현재 화면 상태.
    private(set) var state: State = .loading

    @ObservationIgnored private let repository: NotificationsRepository
    @ObservationIgnored private let now: @Sendable () -> Date

    /// - Parameters:
    ///   - repository: 알림 조회 Repository.
    ///   - now: 현재 시각 (테스트 · 프리뷰 주입용).
    nonisolated init(repository: NotificationsRepository = NotificationsRepository(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.repository = repository
        self.now = now
    }

    /// 화면 전체를 로딩 스피너로 바꾸고 다시 받는다. 실패하면 에러 상태. 로딩 스피너는 최소 0.8초 보인다 (#406).
    func load() async {
        state = .loading
        do {
            let groups = try await withMinLoadingDuration { try await fetch() }
            state = .loaded(groups)
        } catch is CancellationError {
            return
        } catch {
            print("[Notifications] fetch 실패: \(error)")
            state = .failed(error.localizedDescription)
        }
    }

    /// 당겨서 새로고침 (#365). 기존 리스트를 유지한 채 다시 받고, 실패하면 기존 내역을 그대로 둔다.
    /// 조회와 최소 노출 시간 대기를 동시에 돌려 인디케이터가 `max(조회, 0.5초)` 동안 보인다.
    func refresh() async {
        async let fetched = fetchResult()
        try? await Task.sleep(for: Self.minRefreshDuration)
        if case let .success(groups) = await fetched {
            state = .loaded(groups)
        }
    }

    /// ``fetch()`` 결과를 `Result` 로 감싼다 (`async let` 에서 오류를 삼키기 위해).
    private func fetchResult() async -> Result<[NotificationGroup], any Error> {
        do {
            return .success(try await fetch())
        } catch {
            print("[Notifications] refresh 실패: \(error)")
            return .failure(error)
        }
    }

    /// 최근 30일치를 받아 날짜별로 묶는다. 시간 라벨도 호출 시점 기준으로 다시 계산한다.
    private func fetch() async throws -> [NotificationGroup] {
        let now = now()
        let rows = try await repository.listSince(now.addingTimeInterval(-Self.retention))
        return Self.groupByDay(rows.compactMap(NotificationItem.init(record:)), now: now, calendar: .current)
    }

    // MARK: - 묶기 · 라벨 (순수 함수)

    /// 받은 날짜 (로컬) 별로 묶고, 각 알림의 시간 라벨을 만든다.
    ///
    /// - Parameters:
    ///   - items: 알림 (순서 무관).
    ///   - now: 기준 시각.
    ///   - calendar: 날짜 경계 · 시각 표기에 쓸 달력 (타임존 포함).
    /// - Returns: 최신 날짜 먼저인 그룹.
    nonisolated static func groupByDay(_ items: [NotificationItem], now: Date, calendar: Calendar) -> [NotificationGroup] {
        let today = calendar.startOfDay(for: now)
        var groups: [(day: Date, items: [NotificationItem])] = []
        for item in items.sorted(by: { $0.receivedAt > $1.receivedAt }) {
            let day = calendar.startOfDay(for: item.receivedAt)
            if groups.last?.day == day {
                groups[groups.count - 1].items.append(item)
            } else {
                groups.append((day, [item]))
            }
        }
        return groups.map { day, dayItems in
            NotificationGroup(
                label: dayLabel(day, today: today, calendar: calendar),
                items: dayItems,
                timeLabels: dayItems.map { timeLabel($0.receivedAt, now: now, calendar: calendar, isToday: day == today) }
            )
        }
    }

    /// 그룹 라벨. 오늘 · 어제는 단어, 그 외는 `9월 20일 (토)`.
    ///
    /// - Parameters:
    ///   - day: 그룹 날짜 (자정).
    ///   - today: 오늘 (자정).
    ///   - calendar: 달력.
    /// - Returns: 라벨.
    nonisolated static func dayLabel(_ day: Date, today: Date, calendar: Calendar) -> String {
        if day == today { return "오늘" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today), day == yesterday { return "어제" }
        let c = calendar.dateComponents([.month, .day, .weekday], from: day)
        let weekdays = ["일", "월", "화", "수", "목", "금", "토"]
        let weekday = weekdays[((c.weekday ?? 1) - 1) % 7]
        return "\(c.month ?? 0)월 \(c.day ?? 0)일 (\(weekday))"
    }

    /// 행 우측 시간 라벨. 오늘 받은 건 상대 시간 (`방금` · `10분 전` · `2시간 전`), 그 이전은 날짜가 그룹 라벨에
    /// 있으므로 시각만 (`오후 8:40`).
    ///
    /// - Parameters:
    ///   - at: 받은 시각.
    ///   - now: 기준 시각.
    ///   - calendar: 시각 표기용 달력.
    ///   - isToday: 오늘 그룹 여부.
    /// - Returns: 라벨.
    nonisolated static func timeLabel(_ at: Date, now: Date, calendar: Calendar, isToday: Bool) -> String {
        if isToday {
            let minutes = max(0, Int(now.timeIntervalSince(at) / 60))
            if minutes < 1 { return "방금" }
            if minutes < 60 { return "\(minutes)분 전" }
            return "\(minutes / 60)시간 전"
        }
        let c = calendar.dateComponents([.hour, .minute], from: at)
        let hour = c.hour ?? 0
        let ampm = hour < 12 ? "오전" : "오후"
        let h12 = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour)
        return "\(ampm) \(h12):\(String(format: "%02d", c.minute ?? 0))"
    }
}

#if DEBUG
extension NotificationsModel {
    /// 프리뷰 · DEBUG 화면 확인용 — 지정한 상태로 바로 만든다.
    ///
    /// - Parameter state: 초기 상태.
    /// - Returns: 상태가 채워진 모델.
    static func preview(_ state: State) -> NotificationsModel {
        let model = NotificationsModel()
        model.state = state
        return model
    }

    /// 프리뷰용 샘플 그룹 (Kotlin 프리뷰와 같은 4건).
    static var sampleGroups: [NotificationGroup] {
        let now = Date()
        let items = [
            NotificationItem(id: UUID(), kind: .partner, title: "민교 님이 할 일을 추가했어요", body: "장보기 · 9월 23일", receivedAt: now.addingTimeInterval(-10 * 60)),
            NotificationItem(id: UUID(), kind: .reminder, title: "치과 정기검진", body: "오후 3:00 시작", receivedAt: now.addingTimeInterval(-60 * 60)),
            NotificationItem(id: UUID(), kind: .update, title: "v1.5.0 업데이트", body: "새 버전이 출시되었어요. 업데이트하고 출시 노트를 확인해 보세요!", receivedAt: now.addingTimeInterval(-26 * 3600)),
            NotificationItem(id: UUID(), kind: .announcement, title: "서버 점검 안내", body: "9월 25일 새벽 2시부터 30분간 접속이 원활하지 않을 수 있어요", receivedAt: now.addingTimeInterval(-72 * 3600)),
        ]
        return groupByDay(items, now: now, calendar: .current)
    }
}
#endif

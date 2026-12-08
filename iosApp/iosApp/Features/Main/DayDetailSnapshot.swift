import CoreGraphics

/// 일정 · 할 일 화면으로 가느라 잠시 내린 날짜 상세 시트의 모습 (#563).
/// 돌아와 시트가 다시 뜰 때 이 값으로 내용 · 스크롤을 되살려 로딩 스피너 · 맨 위로 튀는 깜빡임 없이 이어 보이게 한다.
/// 보기 (목록 · 타임라인) 는 `@AppStorage` 로 따로 기억되고, 내용은 다시 뜬 뒤 최신으로 다시 읽는다.
struct DayDetailSnapshot: Equatable, Sendable {
    /// 시트가 보던 날짜.
    let date: CalendarDate
    /// 떠나기 직전의 상세. 다시 뜨자마자 그리고, 곧 최신 조회 결과로 바뀐다.
    let detail: DayDetail?
    /// 목록 보기 세로 스크롤 위치.
    let listOffset: CGFloat
    /// 타임라인 보기 세로 스크롤 위치. 타임라인을 본 적 없으면 nil (처음 위치 규칙을 따른다).
    let timelineOffset: CGFloat?
}

/// ``DayDetailSnapshot`` 한 장을 맡아 두는 곳. 메인 셸 수명 동안 ``MainModel`` 이 들고 있다.
///
/// 시트가 떠날 때 ``save(_:)`` 하고, 다시 뜰 때 ``take(for:)`` 로 한 번만 꺼낸다 — 꺼내면 비워서
/// 나중에 사용자가 새로 연 시트가 옛 스크롤 위치를 물려받지 않게 한다.
@MainActor
final class DayDetailSnapshotStore {
    private var snapshot: DayDetailSnapshot?

    /// 떠나는 시트의 모습을 맡긴다. 이전 것은 버린다.
    ///
    /// - Parameter snapshot: 맡길 모습.
    func save(_ snapshot: DayDetailSnapshot) {
        self.snapshot = snapshot
    }

    /// 맡긴 모습을 꺼내고 비운다. 날짜가 다르면 버리고 nil.
    ///
    /// - Parameter date: 다시 뜬 시트의 날짜.
    /// - Returns: 같은 날짜로 맡긴 모습, 없으면 nil.
    func take(for date: CalendarDate) -> DayDetailSnapshot? {
        defer { snapshot = nil }
        guard let snapshot, snapshot.date == date else { return nil }
        return snapshot
    }
}

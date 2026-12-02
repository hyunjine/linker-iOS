import Foundation
import Observation

/// 기념일 목록 화면 상태 (Kotlin `AnniversariesViewModel`). 목록 조회 · 추가 · 수정 · 삭제.
///
/// Kotlin 과 같이 저장 · 삭제 실패는 로그만 남기고 (**오류를 삼킨다**) 항상 목록을 다시 불러와 서버 상태로 맞춘다.
@MainActor
@Observable
final class AnniversariesModel {

    /// 기념일 목록 (date 오름차순).
    private(set) var items: [Anniversary] = []
    /// 저장 · 삭제 진행 중. true 면 추가 · 삭제 입력을 무시한다.
    private(set) var busy = false
    /// 첫 조회가 끝났는지. 끝나기 전에는 로딩 스피너를 보여준다 (빈 상태가 잠깐 보이지 않게).
    private(set) var loaded = false
    /// 목록을 한 번도 불러오지 못했는지. true 면 빈 상태 대신 오류 화면을 보여준다 (#469).
    /// 이미 받은 목록이 있으면 재조회 실패는 목록을 유지하므로 세우지 않는다.
    private(set) var loadFailed = false

    @ObservationIgnored private let repository: AnniversariesRepository

    /// - Parameter repository: 기념일 Repository.
    init(repository: AnniversariesRepository = AnniversariesRepository()) {
        self.repository = repository
    }

    #if DEBUG
    /// 미리보기 · 디버그 진입용으로 목록을 바로 넣는다 (서버 호출 없음).
    ///
    /// - Parameter items: 고정할 목록.
    init(previewItems items: [Anniversary]) {
        self.repository = AnniversariesRepository()
        self.items = items
        self.loaded = true
        self.isPreview = true
    }

    @ObservationIgnored private var isPreview = false
    #endif

    /// 목록을 다시 불러온다. 첫 조회는 로딩 스피너 최소 노출 시간 (0.8초) 을 보장한다.
    /// 실패하면 기존 목록을 유지하고, 성공한 적이 없으면 ``loadFailed`` 를 세운다.
    func reload() async {
        #if DEBUG
        if isPreview { return }
        #endif
        do {
            let rows = loaded ? try await repository.list() : try await withMinLoadingDuration { try await repository.list() }
            items = rows
            loaded = true
            loadFailed = false
        } catch is CancellationError {
            return
        } catch {
            print("[Anniv] list 실패: \(error)")
            if !loaded { loadFailed = true }
            loaded = true
        }
    }

    /// "다시 시도" — 로딩 스피너부터 다시 조회한다.
    func retry() async {
        loaded = false
        loadFailed = false
        await reload()
    }

    /// 기념일 추가.
    ///
    /// - Parameter draft: 입력값.
    func add(_ draft: AnniversaryDraft) async {
        await mutate("저장") {
            try await self.repository.create(title: draft.title, date: draft.date.iso, repeatYearly: draft.repeatYearly)
        }
    }

    /// 기념일 수정.
    ///
    /// - Parameters:
    ///   - id: 수정할 기념일 id.
    ///   - draft: 새 입력값.
    func update(id: UUID, _ draft: AnniversaryDraft) async {
        await mutate("수정") {
            try await self.repository.update(id: id, title: draft.title, date: draft.date.iso, repeatYearly: draft.repeatYearly)
        }
    }

    /// 기념일 삭제.
    ///
    /// - Parameter id: 삭제할 기념일 id.
    func delete(id: UUID) async {
        await mutate("삭제") {
            try await self.repository.delete(id: id)
        }
    }

    /// busy 가드 + 실패 로그 + 재조회를 묶는다.
    private func mutate(_ label: String, _ operation: @escaping () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        #if DEBUG
        if isPreview { busy = false; return }
        #endif
        do {
            try await operation()
        } catch {
            print("[Anniv] \(label) 실패: \(error)")
        }
        busy = false
        await reload()
    }
}

/// 기념일 추가 · 수정 시트의 입력값.
struct AnniversaryDraft: Equatable, Sendable {
    /// 제목 (앞뒤 공백 제거 후 저장).
    var title: String
    /// 날짜.
    var date: CalendarDate
    /// 매년 반복.
    var repeatYearly: Bool
}

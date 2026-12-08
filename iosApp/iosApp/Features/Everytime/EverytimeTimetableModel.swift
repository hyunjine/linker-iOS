import Foundation
import Observation

/// 본인 · 상대방 에브리타임 시간표 화면 (#306) 상태. Kotlin `EverytimeTimetableViewModel` 이식.
///
/// 진입 흐름:
/// 1. 본인 · 상대방 프로필을 조회해 identifier · 닉네임을 얻는다.
/// 2. 첫 탭: 본인만 비었고 상대방은 등록돼 있으면 상대방, 그 외 본인.
/// 3. 활성 탭에 identifier 가 있으면 바로 시간표 조회, 없으면 빈 상태.
/// 4. 탭을 바꾸면 그 탭 시간표가 아직 없을 때만 조회 (탭별로 따로 들고 있는다).
/// 5. 본인 URL 저장 → DB 갱신 → 본인 탭을 비우고 다시 조회.
@MainActor
@Observable
final class EverytimeTimetableModel {

    /// 탭 — 본인 · 상대방.
    enum Owner: Hashable, Sendable {
        case me
        case partner
    }

    /// 탭 하나의 시간표 · 로딩 · 오류 · 학기 목록.
    struct TabPayload: Equatable {
        /// 조회 중.
        var loading = false
        /// 마지막으로 받은 시간표.
        var timetable: EverytimeTimetable?
        /// 학기 스위처 목록. 응답의 `availableSemesters` 가 비면 이전 값 유지.
        var semesters: [EverytimeSemester] = []
        /// 오류 문구.
        var error: String?
    }

    /// 활성 탭. 프로필 조회 뒤 등록 여부에 따라 바뀔 수 있다.
    private(set) var activeOwner: Owner = .me
    /// 프로필 조회 중 (로딩 스피너).
    private(set) var loadingProfiles = true
    /// 내 닉네임.
    private(set) var myNickname = ""
    /// 상대방 닉네임.
    private(set) var partnerNickname = ""
    /// 내 identifier.
    private(set) var myIdentifier: String?
    /// 상대방 identifier.
    private(set) var partnerIdentifier: String?
    /// 본인 탭.
    private(set) var me = TabPayload()
    /// 상대방 탭.
    private(set) var partner = TabPayload()
    /// URL 저장 중.
    private(set) var savingURL = false
    /// URL 저장 실패 문구. 화면이 알림으로 보여주고 ``clearURLSaveError()`` 로 지운다.
    private(set) var urlSaveError: String?

    @ObservationIgnored private let users: UsersRepository
    @ObservationIgnored private let everytime: EverytimeRepository
    @ObservationIgnored private var started = false

    /// - Parameters:
    ///   - users: 프로필 조회 · identifier 저장 Repository.
    ///   - everytime: 시간표 조회 Repository.
    nonisolated init(users: UsersRepository = UsersRepository(), everytime: EverytimeRepository = EverytimeRepository()) {
        self.users = users
        self.everytime = everytime
    }

    /// 탭 페이로드.
    ///
    /// - Parameter owner: 탭.
    /// - Returns: 그 탭의 상태.
    func tab(_ owner: Owner) -> TabPayload {
        owner == .me ? me : partner
    }

    /// 탭 identifier.
    ///
    /// - Parameter owner: 탭.
    /// - Returns: 등록된 identifier. 없으면 nil.
    func identifier(of owner: Owner) -> String? {
        owner == .me ? myIdentifier : partnerIdentifier
    }

    /// 탭 라벨 — 닉네임, 비었으면 "내 시간표" · "상대방 시간표".
    ///
    /// - Parameter owner: 탭.
    /// - Returns: 라벨.
    func tabLabel(_ owner: Owner) -> String {
        switch owner {
        case .me: myNickname.isEmpty ? "내 시간표" : myNickname
        case .partner: partnerNickname.isEmpty ? "상대방 시간표" : partnerNickname
        }
    }

    /// 화면 진입 시 1회 — 본인 · 상대방 프로필을 조회하고 활성 탭 시간표를 받는다. 한쪽이 실패해도 다른 쪽은 계속한다.
    func start() async {
        guard !started else { return }
        started = true
        let clock = ContinuousClock()
        let begin = clock.now
        let users = self.users
        async let meResult = Self.capture { try await users.myProfile() }
        async let partnerResult = Self.capture { try await users.partnerProfile() }
        let mine = await meResult
        let theirs = await partnerResult
        if case let .failure(error) = mine { print("[Everytime] 본인 프로필 조회 실패: \(error)") }
        if case let .failure(error) = theirs { print("[Everytime] 파트너 프로필 조회 실패: \(error)") }
        let meProfile = (try? mine.get()) ?? nil
        let partnerProfile = (try? theirs.get()) ?? nil
        let myID = meProfile?.everytimeIdentifier.nonBlank
        let partnerID = partnerProfile?.everytimeIdentifier.nonBlank
        // 첫 진입 시 등록된 사람 탭으로. 둘 다 있거나 없으면 본인.
        let initial: Owner = (myID == nil && partnerID != nil) ? .partner : .me
        // 시간표 조회로 이어지지 않으면 여기서 로딩 스피너가 끝나므로 최소 노출 시간을 보장한다 (#406).
        // 이어지면 조회 쪽이 로딩 스피너를 이어받아 보장한다.
        if (initial == .me ? myID : partnerID) == nil {
            let remaining = minLoadingDuration - (clock.now - begin)
            if remaining > .zero { try? await Task.sleep(for: remaining) }
        }
        myNickname = meProfile?.nickname ?? ""
        partnerNickname = partnerProfile?.nickname ?? ""
        myIdentifier = myID
        partnerIdentifier = partnerID
        activeOwner = initial
        loadingProfiles = false
        fetchActiveIfNeeded()
    }

    /// 탭을 바꾼다. 그 탭 시간표가 아직 없으면 조회한다.
    ///
    /// - Parameter owner: 고른 탭.
    func selectTab(_ owner: Owner) {
        guard activeOwner != owner else { return }
        activeOwner = owner
        fetchActiveIfNeeded()
    }

    /// 학기를 바꾼다. 이미 보고 있는 학기면 무시. 기존 표를 유지한 채 바로 바꾼다 (로딩 스피너 없음).
    ///
    /// - Parameter semester: 고른 학기.
    func selectSemester(_ semester: EverytimeSemester) {
        guard tab(activeOwner).timetable?.identifier != semester.identifier else { return }
        fetch(activeOwner, identifier: semester.identifier)
    }

    /// URL 시트에서 받은 문자열을 파싱해 본인 identifier 로 저장한다. 빈 문자열이면 NULL 로 되돌려 등록을 취소한다.
    ///
    /// - Parameter rawURL: 사용자가 입력한 문자열.
    func saveMyURL(_ rawURL: String) {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = trimmed.isEmpty ? nil : EverytimeURL.parseIdentifier(trimmed)
        // 시트에서 이미 검증하지만 방어적으로 다시 확인.
        if !trimmed.isEmpty && parsed == nil {
            urlSaveError = "올바른 에브리타임 URL 이 아니에요."
            return
        }
        savingURL = true
        urlSaveError = nil
        Task { [users] in
            do {
                try await users.updateEverytimeIdentifier(parsed)
                savingURL = false
                myIdentifier = parsed
                // 새 identifier 로 다시 받도록 본인 탭을 비운다.
                me = TabPayload()
                if let parsed { fetch(.me, identifier: parsed) }
            } catch {
                print("[Everytime] URL 저장 실패: \(error)")
                savingURL = false
                urlSaveError = "URL 을 저장하지 못했어요. 잠시 후 다시 시도해주세요."
            }
        }
    }

    /// URL 저장 실패 문구를 지운다.
    func clearURLSaveError() {
        urlSaveError = nil
    }

    // MARK: - 내부

    /// 활성 탭에 identifier 가 있는데 시간표가 없고 조회 중도 아니면 조회한다.
    private func fetchActiveIfNeeded() {
        guard let id = identifier(of: activeOwner) else { return }
        let payload = tab(activeOwner)
        if payload.timetable == nil && !payload.loading {
            fetch(activeOwner, identifier: id)
        }
    }

    private func fetch(_ owner: Owner, identifier: String) {
        // 시간표가 아직 없으면 로딩 스피너가 뜨므로 최소 노출 시간 보장 (#406). 학기 전환은 기존 표 유지라 바로 반영.
        let showsLoading = tab(owner).timetable == nil
        update(owner) { $0.loading = true; $0.error = nil }
        Task { [everytime] in
            let load = { () async -> Result<EverytimeTimetable, any Error> in
                await Self.capture { try await everytime.fetchTimetable(identifier: identifier) }
            }
            let result = showsLoading ? await withMinLoadingDuration { await load() } : await load()
            switch result {
            case let .success(data):
                update(owner) { tab in
                    tab.loading = false
                    tab.timetable = data
                    if !data.availableSemesters.isEmpty { tab.semesters = data.availableSemesters }
                }
            case let .failure(error):
                print("[Everytime] fetch 실패 (owner=\(owner)): \(error)")
                update(owner) { tab in
                    tab.loading = false
                    tab.error = (error as? EverytimeError)?.errorDescription ?? "시간표를 불러오지 못했어요."
                }
            }
        }
    }

    private func update(_ owner: Owner, _ change: (inout TabPayload) -> Void) {
        switch owner {
        case .me: change(&me)
        case .partner: change(&partner)
        }
    }

    /// 오류를 `Result` 로 감싼다 (`async let` · 분기용).
    private nonisolated static func capture<T>(_ operation: () async throws -> T) async -> Result<T, any Error> {
        do { return .success(try await operation()) } catch { return .failure(error) }
    }
}

private extension Optional where Wrapped == String {
    /// 공백뿐이면 nil.
    var nonBlank: String? {
        guard let self, !self.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return self
    }
}

#if DEBUG
extension EverytimeTimetableModel {
    /// 프리뷰 · DEBUG 화면 확인용 — 프로필 조회를 건너뛰고 상태를 채운다.
    ///
    /// - Parameters:
    ///   - active: 활성 탭.
    ///   - myIdentifier: 내 identifier.
    ///   - partnerIdentifier: 상대방 identifier.
    ///   - me: 본인 탭 상태.
    ///   - loadingProfiles: 프로필 조회 중 (로딩 스피너) 으로 둘지.
    /// - Returns: 상태가 채워진 모델.
    static func preview(
        active: Owner = .me,
        myIdentifier: String? = nil,
        partnerIdentifier: String? = nil,
        me: TabPayload = TabPayload(),
        loadingProfiles: Bool = false
    ) -> EverytimeTimetableModel {
        let model = EverytimeTimetableModel()
        model.started = true
        model.loadingProfiles = loadingProfiles
        model.activeOwner = active
        model.myNickname = "현진"
        model.partnerNickname = "민교"
        model.myIdentifier = myIdentifier
        model.partnerIdentifier = partnerIdentifier
        model.me = me
        return model
    }

    /// 프리뷰용 샘플 시간표.
    static let sampleTimetable = EverytimeTimetable(
        ownerName: "현진",
        year: 2026,
        semester: 2,
        identifier: "sample2",
        lectures: [
            EverytimeLecture(id: "1", name: "운영체제", professor: "", credit: 3, defaultPlace: "공학관-301", slots: [
                EverytimeTimeSlot(day: 0, startSlot: 108, endSlot: 132, place: ""),
                EverytimeTimeSlot(day: 1, startSlot: 108, endSlot: 120, place: ""),
            ]),
            EverytimeLecture(id: "2", name: "데이터베이스", professor: "", credit: 3, defaultPlace: "AI관-307", slots: [
                EverytimeTimeSlot(day: 4, startSlot: 180, endSlot: 216, place: ""),
            ]),
            EverytimeLecture(id: "3", name: "JAVA", professor: "", credit: 3, defaultPlace: "", slots: [
                EverytimeTimeSlot(day: 1, startSlot: 120, endSlot: 132, place: "화상강의"),
                EverytimeTimeSlot(day: 2, startSlot: 120, endSlot: 144, place: "화상강의"),
            ]),
            EverytimeLecture(id: "4", name: "고급웹프로그래밍", professor: "", credit: 3, defaultPlace: "", slots: [
                EverytimeTimeSlot(day: 0, startSlot: 168, endSlot: 180, place: ""),
                EverytimeTimeSlot(day: 1, startSlot: 132, endSlot: 156, place: "본관-201"),
            ]),
            EverytimeLecture(id: "5", name: "데이터통신", professor: "", credit: 3, defaultPlace: "", slots: [
                EverytimeTimeSlot(day: 3, startSlot: 108, endSlot: 132, place: "IT관-105"),
            ]),
            EverytimeLecture(id: "6", name: "C언어", professor: "", credit: 3, defaultPlace: "", slots: [
                EverytimeTimeSlot(day: 2, startSlot: 156, endSlot: 180, place: ""),
            ]),
        ],
        availableSemesters: [
            EverytimeSemester(year: 2026, semester: 2, identifier: "sample2"),
            EverytimeSemester(year: 2026, semester: 1, identifier: "sample1"),
            EverytimeSemester(year: 2025, semester: 2, identifier: "sample0"),
        ]
    )
}
#endif

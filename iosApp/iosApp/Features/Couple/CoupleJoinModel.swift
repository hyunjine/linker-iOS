import Foundation
import Observation

/// 상대 초대코드 입력 · 커플 합류 상태. Kotlin `CoupleJoinViewModel.kt` 이식.
@MainActor
@Observable
final class CoupleJoinModel {

    /// 합류 요청 진행 중.
    private(set) var linking = false

    @ObservationIgnored private let couples: CouplesRepository

    /// - Parameter couples: 합류 RPC 에 쓸 Repository.
    init(couples: CouplesRepository = CouplesRepository()) {
        self.couples = couples
    }

    /// 초대코드로 상대 커플에 합류한다. 실패 (없는 코드 · 서버 오류) 는 Kotlin 과 같이 로그만 남긴다.
    ///
    /// - Parameter code: 입력한 초대코드 (앞뒤 공백 제거된 값). 대소문자 정규화는 서버가 한다.
    /// - Returns: 성공 여부.
    func link(code: String) async -> Bool {
        guard !linking else { return false }
        linking = true
        defer { linking = false }
        do {
            let coupleID = try await couples.join(inviteCode: code)
            print("[Couple] joined couple \(coupleID) → 홈으로 이동")
            return true
        } catch {
            print("[Couple] join 실패: \(error)")
            return false
        }
    }
}

import Foundation

/// 닉네임 인라인 편집 규칙 (#549). 입력 중 길이 제한과 편집 종료 시 확정 값을 정한다.
enum NicknameInput {

    /// 최대 길이 — DB `users.nickname VARCHAR(30)`. Postgres 는 문자 (코드 포인트) 단위로 세므로 유니코드 스칼라로 센다.
    static let maxLength = 30

    /// 편집 종료 결과.
    enum Commit: Equatable {
        /// 확정 — 앞뒤 공백을 뺀 값.
        case accepted(String)
        /// 빈 값이라 이전 닉네임으로 되돌림.
        case revertedEmpty(String)
    }

    /// 입력 중인 값을 최대 길이에 맞춘다. 넘치면 글자 (이모지 · 조합형 포함) 단위로 뒤를 자른다.
    ///
    /// - Parameter text: 입력 값.
    /// - Returns: 최대 길이 이하의 값. 이미 맞으면 그대로.
    static func limited(_ text: String) -> String {
        guard text.unicodeScalars.count > maxLength else { return text }
        var result = ""
        var scalars = 0
        for character in text {
            let count = character.unicodeScalars.count
            guard scalars + count <= maxLength else { break }
            result.append(character)
            scalars += count
        }
        return result
    }

    /// 편집을 끝낼 때 (키보드 완료 · 포커스 해제 · 저장 CTA) 확정할 값을 정한다.
    ///
    /// - Parameters:
    ///   - draft: 텍스트필드의 현재 값.
    ///   - previous: 편집을 시작할 때의 닉네임.
    /// - Returns: 공백을 뺀 값이 있으면 `.accepted`, 비었으면 이전 값으로 `.revertedEmpty`.
    ///   이전 값도 비어 있으면 (온보딩에서 provider 이름이 없을 때) 되돌릴 게 없으므로 `.accepted("")`.
    static func commit(draft: String, previous: String) -> Commit {
        let trimmed = limited(draft.trimmingCharacters(in: .whitespacesAndNewlines))
        if !trimmed.isEmpty { return .accepted(trimmed) }
        let fallback = previous.trimmingCharacters(in: .whitespacesAndNewlines)
        return fallback.isEmpty ? .accepted("") : .revertedEmpty(fallback)
    }
}

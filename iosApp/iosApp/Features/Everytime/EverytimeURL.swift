import Foundation

/// 에브리타임 시간표 공유 URL 파서 (#306). Kotlin `EverytimeUrl.kt` 이식.
///
/// 지원 입력: `https://everytime.kr/@abc123` · `http://…` · `everytime.kr/@abc123` · identifier 만 (`abc123`).
/// identifier 형식은 base62 4~32자 (`^[A-Za-z0-9]{4,32}$`, DB CHECK 제약과 같음).
enum EverytimeURL {

    /// 붙여넣은 자유 형식 텍스트에서 identifier 만 뽑는다. 공백 · 쿼리스트링 · 프래그먼트 · 끝 슬래시는 무시한다.
    ///
    /// - Parameter raw: 사용자가 입력한 문자열.
    /// - Returns: identifier. 형식에 맞지 않으면 nil.
    static func parseIdentifier(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // `@` 가 있으면 마지막 `@` 뒤를 후보로.
        let candidate = trimmed.lastIndex(of: "@").map { String(trimmed[trimmed.index(after: $0)...]) } ?? trimmed
        var head = candidate.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        head = head.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        while head.hasSuffix("/") { head.removeLast() }
        return head.wholeMatch(of: /[A-Za-z0-9]{4,32}/) != nil ? head : nil
    }

    /// 저장된 identifier 로 공유 URL 을 다시 만든다.
    ///
    /// - Parameter identifier: identifier.
    /// - Returns: `https://everytime.kr/@<identifier>`.
    static func shareURL(for identifier: String) -> String {
        "https://everytime.kr/@\(identifier)"
    }
}

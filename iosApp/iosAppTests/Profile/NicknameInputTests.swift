import Foundation
import Testing
@testable import Linker

/// 닉네임 인라인 편집 규칙 (#549).
struct NicknameInputTests {

    @Test func trimsWhitespaceOnCommit() {
        #expect(NicknameInput.commit(draft: "  현진 \n", previous: "민교") == .accepted("현진"))
    }

    @Test func emptyDraftRevertsToPrevious() {
        #expect(NicknameInput.commit(draft: "", previous: "현진") == .revertedEmpty("현진"))
    }

    @Test func whitespaceOnlyDraftRevertsToPrevious() {
        #expect(NicknameInput.commit(draft: "   ", previous: "현진") == .revertedEmpty("현진"))
    }

    @Test func emptyDraftWithEmptyPreviousStaysEmpty() {
        #expect(NicknameInput.commit(draft: " ", previous: "") == .accepted(""))
    }

    @Test func shortTextIsUnchanged() {
        #expect(NicknameInput.limited("도사전우치") == "도사전우치")
    }

    @Test func exactlyMaxLengthIsKept() {
        let text = String(repeating: "가", count: NicknameInput.maxLength)
        #expect(NicknameInput.limited(text) == text)
    }

    @Test func overMaxLengthIsCut() {
        let text = String(repeating: "가", count: NicknameInput.maxLength + 5)
        #expect(NicknameInput.limited(text) == String(repeating: "가", count: NicknameInput.maxLength))
    }

    /// 여러 스칼라로 된 이모지가 경계에 걸리면 반쪽으로 자르지 않고 통째로 뺀다.
    @Test func doesNotSplitMultiScalarCharacter() {
        let base = String(repeating: "a", count: NicknameInput.maxLength - 1)
        let family = "👨‍👩‍👧" // 스칼라 5개
        let result = NicknameInput.limited(base + family)
        #expect(result == base)
        #expect(result.unicodeScalars.count <= NicknameInput.maxLength)
    }

    @Test func commitAlsoAppliesLimit() {
        let text = String(repeating: "나", count: 40)
        #expect(NicknameInput.commit(draft: text, previous: "") == .accepted(String(repeating: "나", count: 30)))
    }
}

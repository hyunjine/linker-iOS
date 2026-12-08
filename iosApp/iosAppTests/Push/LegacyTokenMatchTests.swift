import Foundation
import Testing
@testable import Linker

/// FID 전환 시 이 기기의 레거시 토큰 row 식별 (#178). FCM 등록 토큰은 `<FID>:<APA91…>` 형식.
struct LegacyTokenMatchTests {

    @Test func tokenIssuedForSameFIDMatches() {
        let fid = "eu_jY8MLq02Vrb6tGvKrw1"
        #expect(UserDevicesRepository.isToken("\(fid):APA91bF19yty09QMlcZAzE", of: fid))
    }

    @Test func tokenOfOtherInstallationDoesNotMatch() {
        let fid = "dAIFCpiP-Up0qdMSDb0gjO"
        #expect(!UserDevicesRepository.isToken("cDdPZWaom0oirClEi9kT5b:APA91b", of: fid))
        // 접두어만 같고 `:` 가 바로 이어지지 않으면 다른 설치.
        #expect(!UserDevicesRepository.isToken("\(fid)X:APA91b", of: fid))
    }

    @Test func likePatternEscapesUnderscoreWildcard() {
        #expect(UserDevicesRepository.legacyTokenPattern(fid: "eu_jY8MLq02Vrb6tGvKrw1") == "eu\\_jY8MLq02Vrb6tGvKrw1:%")
    }

    @Test func likePatternKeepsDashAndAlnum() {
        #expect(UserDevicesRepository.legacyTokenPattern(fid: "dAIFCpiP-Up0qdMSDb0gjO") == "dAIFCpiP-Up0qdMSDb0gjO:%")
    }
}

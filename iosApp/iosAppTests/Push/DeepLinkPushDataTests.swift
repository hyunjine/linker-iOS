import Foundation
import Testing
@testable import Linker

/// 푸시 data payload → 딥링크 해석 (#456 · #526).
struct DeepLinkPushDataTests {

    @Test func photoAddedOpensPhotoAlbum() {
        let data = [
            "reason": "photo_added",
            "couple_id": "7d0f9a43-6a0b-4f43-9a35-1f3b8f6a2c11",
            "photo_id": "0b6c2d3e-1111-4a6b-9c1d-2e3f4a5b6c7d",
            "taken_on": "2026-12-08",
            "count": "3",
        ]
        #expect(DeepLink(pushData: data) == .photos)
    }

    @Test func scheduleInsertOpensSchedule() {
        let id = UUID()
        let data = ["schedule_id": id.uuidString.lowercased(), "action": "insert"]
        #expect(DeepLink(pushData: data) == .schedule(id: id))
    }

    @Test func scheduleDeleteOpensNotifications() {
        let data = ["schedule_id": UUID().uuidString, "action": "delete"]
        #expect(DeepLink(pushData: data) == .notifications)
    }

    @Test func announcementAndReleaseNote() {
        #expect(DeepLink(pushData: ["reason": "announcement"]) == .notifications)
        #expect(DeepLink(pushData: ["reason": "release_note", "version": "2.0.0"]) == .releaseNotes)
    }

    @Test func unknownReasonOnlyOpensApp() {
        #expect(DeepLink(pushData: ["reason": "something_new"]) == nil)
        #expect(DeepLink(pushData: [:]) == nil)
    }

    /// 위젯 탭 URL (#456 · #561 「우리 사진」 위젯 → 사진첩).
    @Test func widgetURLs() {
        #expect(DeepLink(url: URL(string: "linker://widget/photos")!) == .photos)
        #expect(DeepLink(url: URL(string: "linker://widget/dday")!) == .dday)
        #expect(DeepLink(url: URL(string: "linker://widget/calendar")!) == .today)
        #expect(DeepLink(url: URL(string: "linker://widget/unknown")!) == nil)
    }
}

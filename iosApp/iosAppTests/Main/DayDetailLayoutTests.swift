import Testing
@testable import Linker

/// 날짜 상세 시트 추가 chip · 사진 섹션 표시 규칙 (#518).
struct DayDetailLayoutTests {

    @Test func chipsAreTaskScheduleThenPhotoWhenCoupled() {
        #expect(DayAddAction.available(hasPartner: true) == [.task, .schedule, .photo])
    }

    @Test func photoChipIsHiddenWithoutPartner() {
        #expect(DayAddAction.available(hasPartner: false) == [.task, .schedule])
    }

    @Test func chipLabels() {
        #expect(DayAddAction.allCases.map(\.label) == ["할 일", "일정", "사진"])
    }

    @Test func photoSectionShowsEmptyBoxWhenCoupled() {
        #expect(DayDetailLayout.showsPhotoSection(hasPartner: true, photoCount: 0, busy: false))
    }

    @Test func photoSectionHiddenWithoutPartnerAndPhotos() {
        #expect(!DayDetailLayout.showsPhotoSection(hasPartner: false, photoCount: 0, busy: false))
    }

    @Test func photoSectionKeepsRemainingPhotosAfterUnlink() {
        #expect(DayDetailLayout.showsPhotoSection(hasPartner: false, photoCount: 2, busy: false))
    }

    @Test func photoSectionShownWhileUploading() {
        #expect(DayDetailLayout.showsPhotoSection(hasPartner: false, photoCount: 0, busy: true))
    }
}

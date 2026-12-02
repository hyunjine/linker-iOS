import Foundation
import Testing
@testable import Linker

/// ``OutlookSyncService`` 의 순수 규칙 (범위 · 미러 매핑 · 원본 반영 PATCH) 테스트.
/// Kotlin `OutlookSyncRangeTest.kt` + `OutlookSyncService` 매핑 헬퍼 대응.
struct OutlookSyncLogicTests {

    private let coupleId = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
    private let uid = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

    private func event(_ subject: String?, start: String = "2026-09-10T09:00:00.0000000", end: String = "2026-09-10T18:00:00.0000000") -> OutlookEventDTO {
        OutlookEventDTO(
            id: "evt-1",
            subject: subject,
            start: OutlookDateTime(dateTime: start, timeZone: "Asia/Seoul"),
            end: OutlookDateTime(dateTime: end, timeZone: "Asia/Seoul")
        )
    }

    // MARK: - 범위

    @Test func defaultRangeIsSixtyOneDaysBackToNinetyThreeDaysAhead() {
        let range = OutlookSyncService.defaultRange(today: "2026-10-28")
        #expect(range.from == "2026-08-28")
        #expect(range.to == "2027-01-29")
    }

    @Test func defaultRangeCrossesLeapDay() {
        let range = OutlookSyncService.defaultRange(today: "2028-02-29")
        #expect(range.from == "2027-12-30")
        #expect(range.to == "2028-06-01")
    }

    @Test func defaultRangeUsesGivenTimeZoneForToday() {
        // 2026-10-27T16:00:00Z = 서울 2026-10-28 01:00
        let now = Date(timeIntervalSince1970: 1_793_116_800)
        let range = OutlookSyncService.defaultRange(now: now, timeZone: TimeZone(identifier: "Asia/Seoul")!)
        #expect(range.from == "2026-08-28")
        let utc = OutlookSyncService.defaultRange(now: now, timeZone: TimeZone(identifier: "UTC")!)
        #expect(utc.from == "2026-08-27")
    }

    // MARK: - 미러 매핑

    @Test func mirrorsOnlyMyRemoteWork() throws {
        let mine = try #require(OutlookSyncService.mirrorPayload(
            for: event("재택(양 현진) 9:30 ~ 18:30 (오후 반차)"),
            coupleId: coupleId,
            uid: uid,
            myName: "양현진"
        ))
        #expect(mine == OutlookMirrorSchedule(
            coupleId: coupleId,
            createdBy: uid,
            type: "schedule",
            ownerKind: "me",
            title: "재택",
            startDate: "2026-09-10",
            endDate: "2026-09-10",
            allDay: false,
            startTime: "09:30:00",
            endTime: "18:30:00",
            isPrivate: false,
            source: "outlook",
            externalId: "evt-1"
        ))
        #expect(OutlookSyncService.mirrorPayload(for: event("재택(김다혜) 09:00-18:00"), coupleId: coupleId, uid: uid, myName: "양현진") == nil)
        #expect(OutlookSyncService.mirrorPayload(for: event("주간회의"), coupleId: coupleId, uid: uid, myName: "양현진") == nil)
        #expect(OutlookSyncService.mirrorPayload(for: event(nil), coupleId: coupleId, uid: uid, myName: "양현진") == nil)
    }

    @Test func mirrorDateIsStartDayEvenForAllDayMultiDayEvent() {
        let payload = OutlookSyncService.mirrorPayload(
            for: event("재택(양현진) 09:00-18:00", start: "2026-09-10T00:00:00.0000000", end: "2026-09-12T00:00:00.0000000"),
            coupleId: coupleId,
            uid: uid,
            myName: "양현진"
        )
        #expect(payload?.startDate == "2026-09-10")
        #expect(payload?.endDate == "2026-09-10")
    }

    @Test func mirrorPayloadEncodesSnakeCaseColumns() throws {
        let payload = try #require(OutlookSyncService.mirrorPayload(for: event("재택(양현진) 09:00-18:00"), coupleId: coupleId, uid: uid, myName: "양현진"))
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(payload)) as? [String: Any])
        #expect(Set(json.keys) == [
            "couple_id", "created_by", "type", "owner_kind", "title", "start_date", "end_date",
            "all_day", "start_time", "end_time", "is_private", "source", "external_id",
        ])
        #expect(json["source"] as? String == "outlook")
        #expect(json["start_time"] as? String == "09:00:00")
    }

    @Test func parsesGraphDateTime() {
        #expect(OutlookSyncService.parseGraphDateTime("2026-09-10T09:00:00.0000000").map { [$0.date, $0.time] } == ["2026-09-10", "09:00:00"])
        #expect(OutlookSyncService.parseGraphDateTime("2026-09-10T09:00").map { [$0.date, $0.time] } == ["2026-09-10", "09:00:00"])
        #expect(OutlookSyncService.parseGraphDateTime("2026-09-10") == nil)
    }

    // MARK: - 원본 반영

    @Test func editPatchRewritesTimesKeepingStyle() {
        let patch = OutlookSyncService.editPatch(
            original: event("재택(양현진) 08:30 ~ 17:30 (메모)"),
            previousDate: "2026-09-10",
            newDate: "2026-09-10",
            startTime: "09:00",
            endTime: "18:00"
        )
        #expect(patch == OutlookEventPatch(subject: "재택(양현진) 09:00 ~ 18:00 (메모)", start: nil, end: nil))
    }

    @Test func editPatchShiftsDatesKeepingTimeOfDay() {
        let patch = OutlookSyncService.editPatch(
            original: event("재택(양현진) 09:00-18:00"),
            previousDate: "2026-09-10",
            newDate: "2026-09-08",
            startTime: "09:00",
            endTime: "18:00"
        )
        #expect(patch == OutlookEventPatch(
            subject: nil,
            start: OutlookDateTime(dateTime: "2026-09-08T09:00:00.0000000", timeZone: "Asia/Seoul"),
            end: OutlookDateTime(dateTime: "2026-09-08T18:00:00.0000000", timeZone: "Asia/Seoul")
        ))
    }

    @Test func editPatchKeepsTitleTimesWhenAllDay() {
        // 종일로 바꾸면 시각은 nil → 원본 제목 시각 유지 → 날짜만 같으면 보낼 게 없다.
        #expect(OutlookSyncService.editPatch(
            original: event("재택(양현진) 09:00-18:00"),
            previousDate: "2026-09-10",
            newDate: "2026-09-10",
            startTime: nil,
            endTime: nil
        ) == nil)
    }

    @Test func editPatchShiftsAcrossMonthAndYear() {
        let shifted = OutlookSyncService.shiftDays(OutlookDateTime(dateTime: "2026-12-31T09:00:00.0000000", timeZone: "Asia/Seoul"), by: 1)
        #expect(shifted.dateTime == "2027-01-01T09:00:00.0000000")
        #expect(OutlookDay.days(from: "2028-02-28", to: "2028-03-01") == 2)
    }

    @Test func patchBodyOmitsNilFields() throws {
        let data = try JSONEncoder().encode(OutlookEventPatch(subject: "재택(양현진) 09:00-18:00"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["subject"])
    }

    // MARK: - Graph DTO

    @Test func decodesGraphCalendarViewPage() throws {
        let json = """
        {
          "@odata.context": "https://graph.microsoft.com/v1.0/$metadata#Collection(event)",
          "value": [{
            "@odata.etag": "W/\\"abc\\"",
            "id": "AAMk-1",
            "subject": "재택(양현진) 09:00-18:00",
            "bodyPreview": "",
            "isAllDay": false,
            "type": "occurrence",
            "seriesMasterId": "AAMk-master",
            "start": {"dateTime": "2026-09-10T09:00:00.0000000", "timeZone": "Asia/Seoul"},
            "end": {"dateTime": "2026-09-10T18:00:00.0000000", "timeZone": "Asia/Seoul"},
            "location": {"displayName": ""}
          }, {
            "id": "AAMk-2",
            "start": {"dateTime": "2026-09-11T00:00:00.0000000", "timeZone": "Asia/Seoul"},
            "end": {"dateTime": "2026-09-12T00:00:00.0000000", "timeZone": "Asia/Seoul"}
          }],
          "@odata.nextLink": "https://graph.microsoft.com/v1.0/me/calendars/x/calendarView?$skip=200"
        }
        """
        let page = try JSONDecoder().decode(GraphListResponse<OutlookEventDTO>.self, from: Data(json.utf8))
        #expect(page.value.count == 2)
        #expect(page.value[0].subject == "재택(양현진) 09:00-18:00")
        #expect(page.value[0].seriesMasterId == "AAMk-master")
        #expect(page.value[1].subject == nil)
        #expect(page.value[1].isAllDay == false)
        #expect(page.nextLink?.hasSuffix("$skip=200") == true)
    }

    @Test func graphURLKeepsODataQueryNames() {
        let url = OutlookGraphClient.url("/me/calendars/abc/calendarView", query: [("startDateTime", "2026-09-01T00:00:00"), ("$top", "200")])
        #expect(url.absoluteString == "https://graph.microsoft.com/v1.0/me/calendars/abc/calendarView?startDateTime=2026-09-01T00:00:00&$top=200")
    }
}

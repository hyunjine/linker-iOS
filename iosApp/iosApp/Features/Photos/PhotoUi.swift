import Foundation

/// 화면에서 쓰는 사진 한 장 (Kotlin `PhotoUi`). `couple_photos` row + signed URL + 올린 사람 라벨을 합친 값.
///
/// [thumbPath] · [originalPath] 는 Storage 경로이자 이미지 캐시 키다 (``PhotoImageCache``).
struct PhotoItem: Identifiable, Hashable, Sendable {
    /// 사진 id.
    let id: UUID
    /// 사진 날짜 (`yyyy-MM-dd`).
    let takenOn: String
    /// 촬영 시각 (#613). EXIF 에 시각이 없던 사진 · 2.2.0 이전 사진은 nil.
    let takenAt: PhotoTakenAt?
    /// 썸네일 Storage 경로.
    let thumbPath: String
    /// 썸네일 signed URL. 발급 전이면 nil.
    var thumbURL: URL?
    /// 원본 Storage 경로.
    let originalPath: String
    /// 원본 signed URL. 전체 보기에서만 발급한다.
    var originalURL: URL?
    /// "나" 또는 상대 닉네임.
    let uploaderLabel: String
    /// 내가 올린 사진인지. true 일 때만 삭제 버튼을 보여준다 (서버는 RLS 로 강제).
    let deletable: Bool
    /// 원본 row. 삭제 요청에 그대로 쓴다.
    let row: CouplePhoto

    /// - Parameters:
    ///   - row: `couple_photos` row.
    ///   - myUserID: 현재 유저 id. 라벨 · 삭제 가능 판정에 쓴다.
    ///   - partnerNickname: 파트너 닉네임. 비어 있으면 "상대방".
    ///   - thumbURL: 썸네일 signed URL.
    ///   - originalURL: 원본 signed URL.
    init(row: CouplePhoto, myUserID: UUID?, partnerNickname: String?, thumbURL: URL? = nil, originalURL: URL? = nil) {
        let mine = myUserID != nil && row.uploadedBy == myUserID
        let partner = partnerNickname?.trimmingCharacters(in: .whitespaces).isEmpty == false ? partnerNickname! : "상대방"
        id = row.id
        takenOn = row.takenOn
        takenAt = row.takenAt.flatMap(NotificationItem.parseTimestamp).flatMap { date in
            row.takenAtOffsetMinutes.map { PhotoTakenAt(date: date, utcOffsetMinutes: $0) }
        }
        thumbPath = row.thumbPath
        self.thumbURL = thumbURL
        originalPath = row.storagePath
        self.originalURL = originalURL
        uploaderLabel = mine ? "나" : partner
        deletable = mine
        self.row = row
    }
}

extension CouplePhotosRepository {
    /// row → ``PhotoItem``. 썸네일 signed URL 을 한 번의 요청으로 모두 발급받아 채운다 (원본은 전체 보기에서만).
    /// 발급에 실패하면 URL 없이 (캐시에 있는 썸네일만 보이게) 돌려준다. 사진첩 · 사진 지도가 함께 쓴다.
    ///
    /// - Parameters:
    ///   - rows: `couple_photos` row 목록.
    ///   - partnerNickname: 파트너 닉네임. 올린 사람 라벨에 쓴다.
    /// - Returns: 입력과 같은 순서의 화면용 사진.
    func photoItems(from rows: [CouplePhoto], partnerNickname: String?) async -> [PhotoItem] {
        guard !rows.isEmpty else { return [] }
        let urls: [String: URL]
        do {
            urls = try await signedURLs(paths: rows.map(\.thumbPath))
        } catch {
            print("[Photo] 썸네일 signed URL 발급 실패: \(error)")
            urls = [:]
        }
        let me = currentUserID
        return rows.map {
            PhotoItem(row: $0, myUserID: me, partnerNickname: partnerNickname, thumbURL: urls[$0.thumbPath])
        }
    }
}

/// 사진첩 그리드의 한 달 섹션. [label] 은 "2026년 11월" 형태.
struct PhotoMonthSection: Identifiable, Hashable, Sendable {
    /// 섹션 제목.
    let label: String
    /// 그 달의 사진 (최신순).
    let photos: [PhotoItem]

    var id: String { label }
}

extension Array where Element == PhotoItem {
    /// 월별 섹션으로 묶는다. 입력이 이미 최신순 (taken_on desc) 이라 섹션도 최신 달이 위에 온다 — 다시 정렬하지 않는다.
    ///
    /// - Returns: 섹션 목록.
    func monthSections() -> [PhotoMonthSection] {
        var sections: [PhotoMonthSection] = []
        var currentKey: String?
        var bucket: [PhotoItem] = []
        for photo in self {
            let key = String(photo.takenOn.prefix(7))  // yyyy-MM
            if key != currentKey, let previous = currentKey {
                sections.append(PhotoMonthSection(label: PhotoDate.monthLabel(previous), photos: bucket))
                bucket = []
            }
            currentKey = key
            bucket.append(photo)
        }
        if let currentKey { sections.append(PhotoMonthSection(label: PhotoDate.monthLabel(currentKey), photos: bucket)) }
        return sections
    }
}

/// 사진 날짜 표기 · 변환. DB 는 `yyyy-MM-dd` 문자열, 피커는 `Date` (그레고리력 · 현재 시간대 0시).
enum PhotoDate {
    private static var calendar: Calendar { Calendar(identifier: .gregorian) }

    /// `yyyy-MM-dd` → "2026. 11. 03." (전체 보기 · 날짜 확인 시트 공통 표기).
    ///
    /// - Parameter iso: `yyyy-MM-dd`.
    /// - Returns: 표시 문자열. 형식이 다르면 입력 그대로.
    static func display(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        guard parts.count == 3 else { return iso }
        return "\(parts[0]). \(parts[1]). \(parts[2])."
    }

    /// 사진 상세의 날짜 — 촬영 시각이 있으면 함께 ("2026. 11. 03. 오후 3:24"), 없으면 날짜만 (#613).
    ///
    /// - Parameter photo: 표시할 사진.
    /// - Returns: 표시 문자열.
    static func displayWithTime(_ photo: PhotoItem) -> String {
        guard let takenAt = photo.takenAt else { return display(photo.takenOn) }
        return "\(display(photo.takenOn)) \(takenAt.time)"
    }

    /// `yyyy-MM` → "2026년 11월".
    ///
    /// - Parameter yearMonth: `yyyy-MM`.
    /// - Returns: 섹션 제목.
    static func monthLabel(_ yearMonth: String) -> String {
        let parts = yearMonth.split(separator: "-")
        guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]) else { return yearMonth }
        return "\(year)년 \(month)월"
    }

    /// `Date` → `yyyy-MM-dd` (현재 시간대 기준 날짜).
    ///
    /// - Parameter date: 날짜.
    /// - Returns: DB `date` 문자열.
    static func iso(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 날짜 피커 범위 (Kotlin: 1900-01-01 ~ 고른 연도 + 100 년 12월 31일).
    ///
    /// - Parameter date: 현재 고른 날짜.
    /// - Returns: 선택 가능한 범위.
    static func pickerRange(around date: Date) -> ClosedRange<Date> {
        let year = calendar.component(.year, from: date)
        let lower = calendar.date(from: DateComponents(year: 1900, month: 1, day: 1)) ?? .distantPast
        let upper = calendar.date(from: DateComponents(year: year + 100, month: 12, day: 31)) ?? .distantFuture
        return lower...upper
    }
}

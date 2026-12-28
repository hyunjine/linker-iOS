import Foundation

/// `public.couple_photos` row. 사진 메타만 담고 파일은 private `couple-photos` 버킷에 있다.
///
/// 날짜 · 시각 컬럼은 DB 문자열 그대로 둔다 — `taken_on` 은 `yyyy-MM-dd`, `created_at` · `taken_at` 은 ISO 8601 (timestamptz).
struct CouplePhoto: Codable, Identifiable, Hashable, Sendable {
    /// 사진 id. Storage 경로에 들어가므로 업로드 시 클라이언트가 먼저 만든다.
    let id: UUID

    /// 소유 커플 id.
    let coupleID: UUID

    /// 올린 사람 (`public.users.id`).
    let uploadedBy: UUID

    /// 사진을 붙인 날짜 (`yyyy-MM-dd`).
    let takenOn: String

    /// 원본 Storage 경로 (`{coupleId}/{photoId}.jpg`).
    let storagePath: String

    /// 썸네일 Storage 경로 (`{coupleId}/{photoId}_thumb.jpg`).
    let thumbPath: String

    /// 올린 시각 (timestamptz 문자열).
    let createdAt: String

    /// 촬영 위도 (#613). 위치 없는 사진 · 2.2.0 이전 사진은 nil.
    let latitude: Double?

    /// 촬영 경도 (#613). ``latitude`` 와 함께 있거나 함께 없다.
    let longitude: Double?

    /// 촬영 시각 (timestamptz 문자열, #613). EXIF 에 시각이 없던 사진은 nil — 날짜는 ``takenOn`` 에만 있다.
    let takenAt: String?

    /// 촬영지 UTC 오프셋 (분, #613). ``takenAt`` 을 촬영지 벽시계로 보여줄 때 쓴다.
    let takenAtOffsetMinutes: Int?

    /// 촬영 위치. 위치 없는 사진이면 nil.
    var coordinate: PhotoCoordinate? {
        guard let latitude, let longitude else { return nil }
        return PhotoCoordinate(latitude: latitude, longitude: longitude)
    }

    enum CodingKeys: String, CodingKey {
        case id
        case coupleID = "couple_id"
        case uploadedBy = "uploaded_by"
        case takenOn = "taken_on"
        case storagePath = "storage_path"
        case thumbPath = "thumb_path"
        case createdAt = "created_at"
        case latitude
        case longitude
        case takenAt = "taken_at"
        case takenAtOffsetMinutes = "taken_at_offset_minutes"
    }
}

/// 사진 촬영 위치 (WGS 84, 십진 도).
struct PhotoCoordinate: Hashable, Sendable {
    /// 위도 (-90 ~ 90, 남위는 음수).
    let latitude: Double
    /// 경도 (-180 ~ 180, 서경은 음수).
    let longitude: Double

    /// 범위를 벗어난 값과 GPS 를 못 잡은 기기가 남기는 (0, 0) 은 위치로 보지 않는다.
    ///
    /// - Parameters:
    ///   - latitude: 위도.
    ///   - longitude: 경도.
    init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude),
              latitude != 0 || longitude != 0
        else { return nil }
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// 사진 촬영 시각 (#613). 절대 시각과 촬영지 UTC 오프셋을 함께 들고 있어, 보는 기기의 시간대와 무관하게 "찍은 곳의
/// 벽시계" 날짜 · 시각을 낸다.
struct PhotoTakenAt: Hashable, Sendable {
    /// 촬영한 절대 시각.
    let date: Date
    /// 촬영지 UTC 오프셋 (분).
    let utcOffsetMinutes: Int

    /// 촬영지 벽시계 날짜 (`yyyy-MM-dd`). `taken_on` 에 그대로 쓴다.
    var day: String {
        let c = components
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// 촬영지 벽시계 시각 ("오후 3:24").
    var time: String {
        let c = components
        let hour = c.hour ?? 0
        let clock = hour % 12 == 0 ? 12 : hour % 12
        return "\(hour < 12 ? "오전" : "오후") \(clock):\(String(format: "%02d", c.minute ?? 0))"
    }

    private var components: DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: utcOffsetMinutes * 60) ?? .gmt
        return calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }
}

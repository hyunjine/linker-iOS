import Foundation

/// 날짜 확인 시트에 올라온 사진 한 장 (#539). 한 번에 여러 장 고를 수 있어 시트는 이 배열을 받는다.
struct PendingPhoto: Identifiable, Sendable {
    /// 시트 안에서만 쓰는 식별자 (업로드 사진 id 와 무관).
    let id: UUID
    /// 업로드 규격으로 인코딩된 사진.
    let photo: PreparedPhoto
    /// 직전 업로드에서 실패했는지. 실패한 사진만 시트에 남아 다시 시도 · 건너뛰기를 고른다.
    var failed = false

    /// - Parameters:
    ///   - photo: 인코딩된 사진.
    ///   - id: 시트 식별자. 기본은 새 UUID.
    init(photo: PreparedPhoto, id: UUID = UUID()) {
        self.photo = photo
        self.id = id
    }

    /// 시트가 처음 보여줄 날짜 — EXIF 촬영일, 없으면 `today`.
    ///
    /// - Parameter today: 촬영일이 없을 때 쓸 날짜 (오늘 0시).
    /// - Returns: 기본 날짜.
    func defaultDate(today: Date) -> Date {
        photo.takenAt.map { Calendar(identifier: .gregorian).startOfDay(for: $0) } ?? today
    }
}

/// 여러 장 업로드 진행 상황 (n/N).
struct PhotoUploadProgress: Equatable, Sendable {
    /// 끝난 (성공 · 실패 모두) 장수.
    var done: Int
    /// 이번에 올리는 전체 장수.
    let total: Int

    /// 지금 올리고 있는 사진의 순번 표기 ("2/5"). 다 끝났으면 "5/5".
    var label: String { "\(min(done + 1, total))/\(total)" }
}

/// 여러 장 업로드의 날짜 · 문구 계산 (#539). 화면 · 모델에서 분리해 단위 테스트한다.
enum PhotoBatch {
    /// 한 번에 고를 수 있는 최대 장수. 파트너 푸시 묶음 (`send-photo-push`: 20초 이내 연속 업로드를 한 번에) 과
    /// 업로드 시간을 고려해 20장으로 둔다.
    static let maxSelection = 20

    /// 사진별로 올릴 날짜 (`yyyy-MM-dd`).
    ///
    /// - Parameters:
    ///   - items: 올릴 사진.
    ///   - individual: 사진별 날짜 (시트가 EXIF 기본값으로 채운 값). 없으면 `today`.
    ///   - shared: "모든 사진에 같은 날짜" 가 켜져 있으면 그 날짜. nil 이면 사진별 날짜.
    ///   - today: 기본 날짜 (오늘 0시).
    /// - Returns: 시트 id → 날짜 문자열.
    static func takenOn(
        for items: [PendingPhoto],
        individual: [UUID: Date],
        shared: Date?,
        today: Date
    ) -> [UUID: String] {
        var result: [UUID: String] = [:]
        for item in items {
            result[item.id] = PhotoDate.iso(shared ?? individual[item.id] ?? item.defaultDate(today: today))
        }
        return result
    }

    /// 업로드 실패 안내 문구.
    ///
    /// - Parameters:
    ///   - attempted: 직전에 올리려던 장수.
    ///   - failed: 그중 실패한 장수.
    /// - Returns: 안내 문구.
    static func failureMessage(attempted: Int, failed: Int) -> String {
        if attempted <= 1 { return "사진을 올리지 못했어요. 다시 시도해 주세요." }
        if failed >= attempted { return "사진 \(attempted)장을 모두 올리지 못했어요." }
        return "\(attempted)장 중 \(failed)장을 올리지 못했어요."
    }

    /// 시트 하단 버튼 라벨.
    ///
    /// - Parameters:
    ///   - count: 시트에 남은 사진 수.
    ///   - progress: 업로드 중이면 진행 상황.
    ///   - failed: 직전 업로드가 실패했는지 (남은 사진이 모두 실패분).
    /// - Returns: 버튼 라벨.
    static func buttonTitle(count: Int, progress: PhotoUploadProgress?, failed: Bool) -> String {
        if let progress {
            return progress.total <= 1 ? "올리는 중…" : "올리는 중… \(progress.label)"
        }
        if failed { return count <= 1 ? "다시 시도" : "실패한 \(count)장 다시 시도" }
        return count <= 1 ? "사진첩에 올리기" : "사진 \(count)장 올리기"
    }
}

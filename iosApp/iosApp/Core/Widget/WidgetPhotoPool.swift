import Foundation

// 위젯 사진 풀 (#339) — 앱 · 위젯 extension 이 **같이 컴파일하는** 파일.
// 앱 (`WidgetPhotoSync`) 이 사진첩에서 고른 사진을 App Group 에 내려 두고 manifest 를 쓰면, 「우리 사진」 위젯
// (`PhotoProvider`, #561) 이 manifest 를 읽어 1시간마다 다른 사진을 보여준다. Foundation 만 쓴다 (위젯은 Supabase 를 링크하지 않는다).

/// App Group 에 저장된 위젯 사진 풀 목록. 파일: `group.com.hyunjine.linker/widget-photos/manifest.json`.
struct WidgetPhotoManifest: Codable, Hashable, Sendable {

    /// 풀의 사진 한 장.
    struct Entry: Codable, Hashable, Sendable {
        /// `couple_photos.id` (소문자 uuid).
        let id: String
        /// `widget-photos/` 아래 파일 이름 (`{id}.jpg`).
        let fileName: String
    }

    /// 사진을 고른 커플 id (소문자 uuid). 커플이 바뀌면 풀을 통째로 버린다 (다른 커플 사진 노출 방지).
    let coupleID: String
    /// 풀을 새로 섞은 날짜 `yyyy-MM-dd`. 날이 바뀌면 다시 무작위로 고른다.
    let selectedOn: String
    /// 풀 사진 목록.
    let photos: [Entry]
}

/// 위젯 사진 풀 규칙 — 어떤 사진을 고르고 · 버리고 · 몇 시에 무엇을 보여줄지. 순수 함수라 단위 테스트한다.
enum WidgetPhotoPool {

    /// 사진 풀을 보여주는 위젯 kind (「우리 사진」 `PhotoWidget`, #561). 풀이 바뀌면 이 kind 만 reload 한다.
    static let widgetKind = "PhotoWidget"
    /// 위젯과 공유하는 App Group.
    static let appGroupID = "group.com.hyunjine.linker"
    /// App Group 아래 사진 폴더.
    static let directoryName = "widget-photos"
    /// manifest 파일 이름.
    static let manifestFileName = "manifest.json"

    /// 풀 최대 장수. 위젯 extension 메모리 (~30MB) 를 생각해 파일은 작게 · 개수는 적게.
    static let poolSize = 10
    /// 저장 이미지 긴 변 최대 px. medium 위젯 (@3x 약 1100×500px) 배경으로 충분하고 파일당 200KB 안팎.
    static let maxPixelSize = 1000
    /// 저장 JPEG 품질.
    static let jpegQuality: Double = 0.7
    /// 사진 교체 주기 (초) — 1시간.
    static let rotationInterval: TimeInterval = 60 * 60

    /// 풀 갱신 계획.
    struct Plan: Equatable, Sendable {
        /// 그대로 두는 사진 id (이미 파일이 있다).
        let keep: [String]
        /// 새로 내려받을 사진 id.
        let add: [String]
        /// 지울 사진 id (파일 삭제).
        let remove: [String]
    }

    /// 지금 풀과 사진첩 목록으로 다음 풀을 정한다.
    ///
    /// - 커플이 바뀌었으면 기존 풀을 모두 지운다.
    /// - 사진첩에서 지워진 사진은 풀에서 뺀다.
    /// - 날이 바뀌었으면 사진첩 전체에서 다시 무작위로 고른다 (이미 받은 사진이 다시 뽑히면 재사용).
    /// - 같은 날이면 남은 사진을 유지하고 모자란 만큼만 무작위로 채운다 (새로 올린 사진이 있으면 들어갈 수 있다).
    ///
    /// - Parameters:
    ///   - current: 지금 manifest. 없으면 nil.
    ///   - available: 사진첩에 있는 사진 id 전체.
    ///   - coupleID: 내 커플 id.
    ///   - today: 오늘 `yyyy-MM-dd`.
    ///   - limit: 풀 최대 장수.
    ///   - shuffle: 무작위 섞기 (테스트에서 고정).
    /// - Returns: 유지 · 추가 · 삭제 id.
    static func plan(
        current: WidgetPhotoManifest?,
        available: [String],
        coupleID: String,
        today: String,
        limit: Int = poolSize,
        shuffle: ([String]) -> [String] = { $0.shuffled() }
    ) -> Plan {
        let currentIDs = current?.coupleID == coupleID ? (current?.photos.map(\.id) ?? []) : []
        let allCurrent = current?.photos.map(\.id) ?? []
        let availableSet = Set(available)
        let survivors = currentIDs.filter { availableSet.contains($0) }

        let selection: [String]
        if current?.coupleID == coupleID, current?.selectedOn == today {
            let kept = Array(survivors.prefix(limit))
            let keptSet = Set(kept)
            let fill = shuffle(available.filter { !keptSet.contains($0) }).prefix(max(0, limit - kept.count))
            selection = kept + fill
        } else {
            selection = Array(shuffle(available).prefix(limit))
        }

        let survivorSet = Set(survivors)
        let keep = selection.filter { survivorSet.contains($0) }
        let keepSet = Set(keep)
        return Plan(
            keep: keep,
            add: selection.filter { !survivorSet.contains($0) },
            remove: allCurrent.filter { !keepSet.contains($0) }
        )
    }

    /// 위젯 timeline 용 — `now` 가 속한 시간대부터 `end` 직전까지 매 시 정각에 보여줄 사진.
    ///
    /// 같은 시간대엔 몇 번 다시 불러도 같은 사진이 나오게 (앱이 포그라운드마다 timeline 을 다시 읽혀도 깜빡이지 않게)
    /// 날짜로 시드를 고정해 섞고 시간 번호로 돌린다. 하루 안에서는 풀을 한 바퀴씩 돈다.
    ///
    /// - Parameters:
    ///   - photoIDs: 풀 사진 id (manifest 순서).
    ///   - now: 현재 시각.
    ///   - end: 마지막 슬롯 상한 (보통 다음 자정). 이 시각 이후 슬롯은 만들지 않는다.
    ///   - interval: 교체 주기 (초).
    ///   - calendar: 날짜 계산 달력.
    /// - Returns: (시작 시각, 사진 id) 목록. 첫 항목 시각은 `now`. 풀이 비면 빈 배열.
    static func schedule(
        photoIDs: [String],
        now: Date,
        end: Date,
        interval: TimeInterval = rotationInterval,
        calendar: Calendar = .current
    ) -> [(date: Date, photoID: String)] {
        guard !photoIDs.isEmpty, interval > 0 else { return [] }
        let dayStart = calendar.startOfDay(for: now)
        let order = seededShuffle(photoIDs.sorted(), seed: daySeed(dayStart, calendar: calendar))
        let firstSlot = Int(now.timeIntervalSince(dayStart) / interval)
        var result: [(date: Date, photoID: String)] = []
        var slot = firstSlot
        while true {
            let slotStart = dayStart.addingTimeInterval(Double(slot) * interval)
            if slot != firstSlot && slotStart >= end { break }
            result.append((slot == firstSlot ? now : slotStart, order[slot % order.count]))
            slot += 1
            if result.count >= 48 { break }  // 안전 상한
        }
        return result
    }

    /// 날짜 → 시드 (`yyyyMMdd`). `hashValue` 는 프로세스마다 달라 쓰지 않는다.
    static func daySeed(_ date: Date, calendar: Calendar = .current) -> UInt64 {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return UInt64((c.year ?? 0) * 10000 + (c.month ?? 0) * 100 + (c.day ?? 0))
    }

    /// 시드 고정 Fisher–Yates 섞기 (SplitMix64).
    ///
    /// - Parameters:
    ///   - items: 섞을 목록.
    ///   - seed: 시드.
    /// - Returns: 섞인 목록. 같은 입력 · 시드면 항상 같다.
    static func seededShuffle<T>(_ items: [T], seed: UInt64) -> [T] {
        var state = seed
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        var result = items
        guard result.count > 1 else { return result }
        for i in stride(from: result.count - 1, to: 0, by: -1) {
            let j = Int(next() % UInt64(i + 1))
            result.swapAt(i, j)
        }
        return result
    }

    // MARK: - 파일 위치

    /// App Group 아래 사진 폴더. App Group 권한이 없으면 nil.
    static var directoryURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent(directoryName, isDirectory: true)
    }

    /// 지금 manifest. 없거나 형식이 다르면 nil.
    static func readManifest() -> WidgetPhotoManifest? {
        guard let url = directoryURL?.appendingPathComponent(manifestFileName),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetPhotoManifest.self, from: data)
    }

    /// 풀 사진 파일 위치.
    ///
    /// - Parameter fileName: manifest 의 파일 이름.
    /// - Returns: 파일 URL. App Group 권한이 없으면 nil.
    static func fileURL(_ fileName: String) -> URL? {
        directoryURL?.appendingPathComponent(fileName)
    }
}

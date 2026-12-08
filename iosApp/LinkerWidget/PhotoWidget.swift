import WidgetKit
import SwiftUI

// MARK: - Timeline

/// 「우리 사진」 위젯 (#561) timeline entry. 그 시각에 보여줄 사진 한 장.
struct PhotoEntry: TimelineEntry {
    let date: Date
    /// App Group `widget-photos/` 의 사진 파일 이름. nil 이면 풀이 비어 안내 문구를 보여준다.
    let fileName: String?
}

/// 사진 풀 (#339) manifest 로 매 시 정각 사진을 돌리는 provider.
///
/// 앱 `WidgetPhotoSync` 가 하루 한 번 사진첩에서 최대 10장을 무작위로 골라 내려 두고,
/// 여기서는 ``WidgetPhotoPool/schedule(photoIDs:now:end:)`` 로 자정 전까지 1시간마다 다른 사진을 고른다.
struct PhotoProvider: TimelineProvider {
    func placeholder(in context: Context) -> PhotoEntry {
        PhotoEntry(date: Date(), fileName: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (PhotoEntry) -> Void) {
        // 위젯 갤러리 · 추가 미리보기에도 지금 시간대 사진을 보여준다.
        let now = Date()
        completion(PhotoEntry(date: now, fileName: Self.schedule(now: now, end: now).first?.fileName))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PhotoEntry>) -> Void) {
        let now = Date()
        // 자정에 풀을 다시 읽는다 (앱이 날마다 새로 섞는다). 풀이 바뀌면 앱이 이 kind 를 reload 한다.
        let midnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime,
        ) ?? now.addingTimeInterval(60 * 60 * 6)
        let slots = Self.schedule(now: now, end: midnight)
        let entries = slots.isEmpty
            ? [PhotoEntry(date: now, fileName: nil)]
            : slots.map { PhotoEntry(date: $0.date, fileName: $0.fileName) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }

    /// App Group manifest 로 시간별 사진을 정한다.
    ///
    /// - Parameters:
    ///   - now: 현재 시각.
    ///   - end: 마지막 슬롯 상한.
    /// - Returns: (시각, 파일 이름). manifest 가 없거나 비면 빈 배열.
    private static func schedule(now: Date, end: Date) -> [(date: Date, fileName: String)] {
        guard let manifest = WidgetPhotoPool.readManifest() else { return [] }
        let files = Dictionary(manifest.photos.map { ($0.id, $0.fileName) }, uniquingKeysWith: { first, _ in first })
        return WidgetPhotoPool.schedule(photoIDs: manifest.photos.map(\.id), now: now, end: end)
            .compactMap { slot in files[slot.photoID].map { (slot.date, $0) } }
    }
}

// MARK: - Widget

/// 「우리 사진」 홈 위젯 (#561). 사진첩 사진을 글자 없이 꽉 채워 1시간마다 바꿔 보여준다.
struct PhotoWidget: Widget {
    let kind: String = WidgetPhotoPool.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PhotoProvider()) { entry in
            PhotoWidgetView(entry: entry)
                // 탭 → 앱의 사진첩 화면 (앱 DeepLink `.photos`).
                .widgetURL(URL(string: "linker://widget/photos"))
                // 빈 상태 · Tinted 모드 바탕은 다른 위젯과 같은 글래스 (#556) — 라이트 흰 면 · 다크 `#1C1C1E` (#579).
                .widgetGlassStyle()
        }
        .configurationDisplayName("우리 사진")
        .description("사진첩 사진을 랜덤으로 보여줘요.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        // 사진은 위젯 가장자리까지 꽉 채운다. 빈 상태 문구는 뷰에서 직접 여백을 준다.
        .contentMarginsDisabled()
    }
}

// MARK: - Views

/// 사진이 있으면 꽉 찬 사진, 없으면 글래스 위 안내 문구.
///
/// 사진은 `containerBackground` 가 아니라 컨텐츠로 그린다 — Tinted · Clear 모드에서 시스템이 배경을 걷어내도
/// 사진이 (흑백으로) 남도록 (``WidgetPhotoBackground`` 의 `.widgetAccentedRenderingMode(.desaturated)`).
private struct PhotoWidgetView: View {
    let entry: PhotoEntry

    var body: some View {
        if let fileName = entry.fileName {
            WidgetPhotoBackground(fileName: fileName)
        } else {
            PhotoEmptyView()
        }
    }
}

/// 풀이 빈 상태 (사진 없음 · 로그아웃 · 커플 없음).
private struct PhotoEmptyView: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.glassSecondary)
                .widgetAccentable()
            Text("사진첩에 사진을\n올려보세요")
                .font(.system(size: 13, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.primary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

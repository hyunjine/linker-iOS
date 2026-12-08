import WidgetKit
import SwiftUI

// MARK: - Timeline

/// 디데이 위젯 timeline entry. anchor + 다음 milestone 을 payload 에서 읽어 계산 결과를 담는다.
struct DdayEntry: TimelineEntry {
    let date: Date
    /// anchor 부터 오늘까지 경과 일수 (당일=1일째). anchor 미설정이면 nil.
    let daysCount: Int?
    /// anchor "yyyy. MM. dd 부터" 표시 문자열.
    let anchorDisplay: String?
    /// 다음 milestone 라벨 (예: "100일", "1주년"). 없으면 nil.
    let nextLabel: String?
    /// 다음 milestone 도래일 "yyyy. MM. dd".
    let nextDateDisplay: String?
    /// 다음 milestone 까지 D-N 라벨 ("D-3" · "D-DAY").
    let nextDBadge: String?
    /// 커플 us 색 hex (예 "#008AFF"). 카운터 · 배지 컬러에 사용. nil 이면 기본 브랜드 블루.
    let usColorHex: String?
    /// 배경 사진 파일 이름 (App Group `widget-photos/`, #339). nil 이면 글래스 배경.
    var photoFileName: String? = nil

    /// 같은 내용에 시각 · 배경 사진만 바꾼 entry (시간별 사진 교체용).
    ///
    /// - Parameters:
    ///   - date: entry 시각.
    ///   - photoFileName: 배경 사진 파일 이름.
    /// - Returns: 새 entry.
    func with(date: Date, photoFileName: String?) -> DdayEntry {
        var copy = DdayEntry(
            date: date,
            daysCount: daysCount,
            anchorDisplay: anchorDisplay,
            nextLabel: nextLabel,
            nextDateDisplay: nextDateDisplay,
            nextDBadge: nextDBadge,
            usColorHex: usColorHex
        )
        copy.photoFileName = photoFileName
        return copy
    }
}

struct DdayProvider: TimelineProvider {
    /// 사진첩 사진을 배경으로 돌려 보여줄지 (#339). 홈 위젯만 true — 잠금화면 accessory 는 사진을 쓰지 않는다.
    var rotatesPhotos = false

    func placeholder(in context: Context) -> DdayEntry {
        DdaySample.filled
    }

    func getSnapshot(in context: Context, completion: @escaping (DdayEntry) -> Void) {
        let entry = makeEntry() ?? DdaySample.filled
        // 위젯 갤러리 · 추가 미리보기에도 지금 시간대 사진을 보여준다.
        let photo = rotatesPhotos ? photoSchedule(now: Date(), end: Date()).first?.fileName : nil
        completion(entry.with(date: entry.date, photoFileName: photo))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DdayEntry>) -> Void) {
        let now = Date()
        let entry = makeEntry() ?? DdaySample.empty
        // 자정에 카운터 · D-N 갱신 트리거.
        let midnight = Calendar.current.nextDate(
            after: now,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime,
        ) ?? now.addingTimeInterval(60 * 60 * 6)
        // 사진 배경 (#339): 지금부터 자정 전까지 매 시 정각에 다른 사진. 풀이 비면 사진 없는 entry 하나 (글래스 배경).
        let photos = rotatesPhotos ? photoSchedule(now: now, end: midnight) : []
        let entries = photos.isEmpty
            ? [entry]
            : photos.map { entry.with(date: $0.date, photoFileName: $0.fileName) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }

    /// App Group manifest 로 시간별 배경 사진을 정한다.
    ///
    /// - Parameters:
    ///   - now: 현재 시각.
    ///   - end: 마지막 슬롯 상한.
    /// - Returns: (시각, 파일 이름). manifest 가 없거나 비면 빈 배열.
    private func photoSchedule(now: Date, end: Date) -> [(date: Date, fileName: String)] {
        guard let manifest = WidgetPhotoPool.readManifest() else { return [] }
        let files = Dictionary(manifest.photos.map { ($0.id, $0.fileName) }, uniquingKeysWith: { first, _ in first })
        return WidgetPhotoPool.schedule(photoIDs: manifest.photos.map(\.id), now: now, end: end)
            .compactMap { slot in files[slot.photoID].map { (slot.date, $0) } }
    }

    /// payload → entry 변환. payload 자체가 없거나 anchor 미설정이면 nil 반환해 caller 가 폴백 처리.
    private func makeEntry() -> DdayEntry? {
        guard let payload = SharedTodayStore.read() else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone.current
        // payload.date 가 오늘이 아니면 stale — 그래도 anchor · milestone 정보는 여전히 유효할 수 있으니
        // 그대로 사용 (카운터 자체는 오늘 기준으로 다시 계산). 앱 open 이후 refresh 되면 정확 값 반영.
        let today = f.date(from: f.string(from: Date())) ?? Date()

        // Days count (앵커 없으면 nil → 위젯이 폴백 UI 노출).
        let anchorDate = payload.ddayAnchorDate.flatMap(f.date(from:))
        let daysCount: Int? = anchorDate.map { anchor in
            let comps = Calendar.current.dateComponents([.day], from: anchor, to: today)
            return (comps.day ?? 0) + 1 // 당일 = 1일째
        }
        let anchorDisplay = anchorDate.map { formatAnchor($0) }

        // 다음 milestone
        let nextDate = payload.ddayNextMilestoneDate.flatMap(f.date(from:))
        let nextLabel = payload.ddayNextMilestoneLabel
        let nextDisplay = nextDate.map { formatAnchor($0, withSuffix: false) }
        let nextDelta = payload.ddayNextMilestoneDelta
        let nextBadge: String? = nextDelta.map { delta in
            switch delta {
            case 0: return "D-DAY"
            case ..<0: return "D+\(-delta)"
            default: return "D-\(delta)"
            }
        }

        return DdayEntry(
            date: Date(),
            daysCount: daysCount,
            anchorDisplay: anchorDisplay,
            nextLabel: nextLabel,
            nextDateDisplay: nextDisplay,
            nextDBadge: nextBadge,
            usColorHex: payload.usColorHex,
        )
    }
}

private func formatAnchor(_ date: Date, withSuffix: Bool = true) -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy. MM. dd"; f.timeZone = TimeZone.current
    let s = f.string(from: date)
    return withSuffix ? "\(s) 부터" : s
}

// MARK: - Widget definitions

/// 홈 스크린 D-day 위젯. systemSmall (2×2) + systemMedium (4×2) 두 가지 지원.
struct DdayHomeWidget: Widget {
    let kind: String = "DdayHomeWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DdayProvider(rotatesPhotos: true)) { entry in
            DdayHomeView(entry: entry)
                // 탭 → 앱의 디데이 화면 (#456, 앱 DeepLink).
                .widgetURL(URL(string: "linker://widget/dday"))
                // 틴트 글래스 톤 배경 (#529). 사진첩 사진이 있으면 그 사진이 1시간마다 바뀌며 배경이 된다 (#339).
                .widgetGlassStyle(photoFileName: entry.photoFileName)
        }
        .configurationDisplayName("디데이")
        .description("함께한 지, 다음 기념일까지. 사진첩 사진이 1시간마다 배경으로 바뀌어요.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// 잠금화면 accessoryCircular D-day 위젯. iOS 가 자동으로 mono tint 처리.
struct DdayLockWidget: Widget {
    let kind: String = "DdayLockWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: DdayProvider()) { entry in
            DdayLockView(entry: entry)
                // 탭 → 앱의 디데이 화면 (#456, 앱 DeepLink).
                .widgetURL(URL(string: "linker://widget/dday"))
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("디데이")
        .description("잠금화면에서 함께한 지.")
        .supportedFamilies([.accessoryCircular])
    }
}

// MARK: - Views

/// payload hex ("#RRGGBB") → SwiftUI Color. 잘못된 값이면 브랜드 블루 (`LinkerColor.calendarBlue`) 로 폴백.
///
/// - Parameter hex: 커플 us 색 hex 문자열.
/// - Returns: 배지 배경에 쓸 색.
private func colorFromHex(_ hex: String?) -> Color {
    LinkerColor.calendarColor(for: hex)
}

private struct DdayHomeView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DdayEntry

    var body: some View {
        switch family {
        case .systemSmall: DdaySmallView(entry: entry)
        case .systemMedium: DdayMediumView(entry: entry)
        default: DdaySmallView(entry: entry)
        }
    }
}

/// systemSmall (Figma 4204:78284). 좌상 라벨 · 큰 카운터 · 하단 앵커 날짜.
private struct DdaySmallView: View {
    let entry: DdayEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("함께한 지")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.glassSecondary)
            Spacer(minLength: 0)
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(entry.daysCount.map { "\($0)" } ?? "-")
                    .font(.system(size: 48, weight: .bold))
                    .foregroundStyle(.primary)
                Text("일")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.primary)
            }
            .widgetAccentable()
            Spacer(minLength: 0)
            Text(entry.anchorDisplay ?? "앵커를 설정해주세요")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.glassSecondary)
        }
    }
}

/// systemMedium (Figma 4204:78289). 좌측 카운터 · 세로 divider · 우측 다음 milestone.
private struct DdayMediumView: View {
    let entry: DdayEntry
    var body: some View {
        let brand = colorFromHex(entry.usColorHex)
        HStack(alignment: .top, spacing: 0) {
            // 좌 절반
            VStack(alignment: .leading, spacing: 0) {
                Text("함께한 지")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.glassSecondary)
                Spacer(minLength: 0)
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(entry.daysCount.map { "\($0)" } ?? "-")
                        .font(.system(size: 56, weight: .bold))
                        .foregroundStyle(.primary)
                    Text("일")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.primary)
                }
                .widgetAccentable()
                Spacer(minLength: 0)
                Text(entry.anchorDisplay ?? "앵커를 설정해주세요")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.glassSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider().overlay(LinkerColor.widgetGlassHairline).frame(width: 1)
                .padding(.vertical, 4)

            // 우 절반
            VStack(alignment: .leading, spacing: 0) {
                Text("🎉 다음 기념일")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.glassSecondary)
                Spacer(minLength: 0).frame(height: 8)
                Text(entry.nextLabel ?? "—")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.primary)
                Text(entry.nextDateDisplay ?? " ")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.glassSecondary)
                    .padding(.top, 4)
                Spacer(minLength: 0)
                HStack {
                    Spacer(minLength: 0)
                    if let badge = entry.nextDBadge {
                        Text(badge)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(LinkerColor.onPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                // 글래스 위 대비를 위해 커플 us 색을 꽉 채운 배지 + 흰 글자 (#529).
                                // Tinted 모드에선 배지 면만 틴트 색으로 강조.
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(brand)
                                    .widgetAccentable()
                            )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 20)
        }
    }
}

/// accessoryCircular (Figma 4204:78301). "♡" + 큰 카운터. 시스템이 mono tint 처리하지만
/// Figma 스펙대로 반투명 흰 원 fill + 얇은 흰 링 stroke 를 명시 (containerBackground clear 라
/// 뒤 잠금화면 배경이 은은히 비침).
private struct DdayLockView: View {
    let entry: DdayEntry
    var body: some View {
        VStack(spacing: 0) {
            Text("♡")
                .font(.system(size: 10, weight: .bold))
                .kerning(0.4)
            Text(entry.daysCount.map { "\($0)" } ?? "-")
                .font(.system(size: 26, weight: .bold))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Circle().fill(Color.white.opacity(0.20))
        }
        .overlay {
            Circle().stroke(Color.white.opacity(0.35), lineWidth: 1)
        }
    }
}

// MARK: - Sample data

private enum DdaySample {
    static let filled = DdayEntry(
        date: Date(),
        daysCount: 97,
        anchorDisplay: "2025. 03. 22 부터",
        nextLabel: "100일",
        nextDateDisplay: "2026. 06. 29",
        nextDBadge: "D-3",
        usColorHex: "#008AFF",
    )
    static let empty = DdayEntry(
        date: Date(),
        daysCount: nil,
        anchorDisplay: nil,
        nextLabel: nil,
        nextDateDisplay: nil,
        nextDBadge: nil,
        usColorHex: "#008AFF",
    )
}

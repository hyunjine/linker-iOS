import WidgetKit
import SwiftUI

// 「함께한 날」 홈 화면 위젯 (systemSmall, #519 · Figma Final 477:2853).
// ♥ 함께한 지 / 큰 일수 / 다음 기념일까지 D-N + 진행 바.
// Default 는 로고 코랄 그라디언트, Tinted · Clear 는 숫자 · 하트 · 바 채움만 `.widgetAccentable()` 단색 (그라디언트는 단색에서 뭉개진다).

// MARK: - Timeline

/// 「함께한 날」 entry.
struct TogetherEntry: TimelineEntry {
    /// entry 가 표시될 시각.
    let date: Date
    /// 계산 결과. 디데이 시작일이 없으면 nil (설정 안내).
    let together: WidgetGlance.Together?
}

/// 디데이 시작일 (`ddayAnchorDate`) 하나로 일수 · 기념일 · 진행률을 계산한다. 자정마다 다시 계산.
struct TogetherProvider: TimelineProvider {

    func placeholder(in context: Context) -> TogetherEntry {
        TogetherEntry(date: Date(), together: TogetherSample.together)
    }

    func getSnapshot(in context: Context, completion: @escaping (TogetherEntry) -> Void) {
        let now = Date()
        let together = Self.together(now: now) ?? (context.isPreview ? TogetherSample.together : nil)
        completion(TogetherEntry(date: now, together: together))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TogetherEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(6 * 60 * 60)
        completion(Timeline(entries: [TogetherEntry(date: now, together: Self.together(now: now))], policy: .after(midnight)))
    }

    /// App Group 스냅샷의 디데이 시작일로 오늘 값을 계산한다. payload 날짜가 지났어도 시작일은 유효하므로 그대로 쓴다.
    ///
    /// - Parameter now: 지금.
    /// - Returns: 계산 결과. 시작일 미설정이면 nil.
    static func together(now: Date) -> WidgetGlance.Together? {
        guard let anchor = SharedTodayStore.read()?.ddayAnchorDate else { return nil }
        return WidgetGlance.together(anchorISO: anchor, todayISO: WidgetGlance.todayISO(now: now))
    }
}

// MARK: - Widget

/// 「함께한 날」 — 함께한 일수 + 다음 기념일 (systemSmall).
struct TogetherWidget: Widget {
    let kind: String = "TogetherWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TogetherProvider()) { entry in
            TogetherView(entry: entry)
                .widgetURL(URL(string: "linker://widget/dday"))
                .containerBackground(for: .widget) { LinkerColor.widgetBackground }
        }
        .configurationDisplayName("함께한 날")
        .description("함께한 일수와 다음 기념일까지.")
        .supportedFamilies([.systemSmall])
    }
}

// MARK: - Views

/// 「함께한 날」 본문.
struct TogetherView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    /// 표시할 entry.
    let entry: TogetherEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accentStyle)
                    .widgetAccentable()
                Text("함께한 지")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let together = entry.together {
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(WidgetGlance.grouped(together.days))
                        .font(.system(size: 44, weight: .semibold))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                    Text("일")
                        .font(.system(size: 17, weight: .semibold))
                }
                .foregroundStyle(accentStyle)
                .widgetAccentable()
                Spacer(minLength: 0)
                footer(together)
            } else {
                Text("디데이를\n설정해 주세요")
                    .font(.system(size: 17, weight: .semibold))
                    .widgetAccentable()
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func footer(_ together: WidgetGlance.Together) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let next = together.next, let delta = together.daysUntilNext {
                HStack {
                    Text("\(next.label)까지")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(WidgetGlance.dBadge(delta))
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(accentStyle)
                        .widgetAccentable()
                }
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(LinkerColor.widgetCardOpacity))
                    Capsule()
                        .fill(accentStyle)
                        .frame(width: max(4, proxy.size.width * together.progress))
                        .widgetAccentable()
                }
            }
            .frame(height: 4)
        }
    }

    /// 강조 스타일 — Default 는 코랄 그라디언트, Tinted · Clear 는 primary (시스템이 틴트 · 흰색으로 바꾼다).
    private var accentStyle: AnyShapeStyle {
        renderingMode == .fullColor ? AnyShapeStyle(LinkerColor.widgetTogetherGradient) : AnyShapeStyle(.primary)
    }
}

// MARK: - Sample

/// 위젯 갤러리 · 프리뷰 샘플.
enum TogetherSample {
    /// 1,024일째 · 3주년까지 D-73 근처 샘플.
    static let together = WidgetGlance.together(anchorISO: "2024-02-14", todayISO: "2026-12-03")
}

#Preview("함께한 날", as: .systemSmall) {
    TogetherWidget()
} timeline: {
    TogetherEntry(date: Date(), together: TogetherSample.together)
    TogetherEntry(date: Date(), together: nil)
}

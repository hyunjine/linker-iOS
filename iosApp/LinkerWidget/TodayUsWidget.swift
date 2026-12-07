import WidgetKit
import SwiftUI

// 「오늘의 우리」 홈 화면 위젯 (systemMedium, #519 · Figma Final 477:2853).
// 좌: 다음 일정 카드 (주인 · 시각 · 제목 · 남은 시간) / 우: 날짜 헤더 + 오늘 목록.
// iOS 26 Tinted · Clear 홈 화면에서는 시스템이 배경을 글래스로 바꾸고 색을 단색으로 렌더하므로
// 주인 구분을 색 대신 모양 (● 나 · ○ 상대 · ●○ 우리) 으로도 표시하고, 강조할 요소만 `.widgetAccentable()` 로 묶는다.

// MARK: - Timeline

/// 「오늘의 우리」 entry. 같은 payload 로 시각만 달리한 entry 를 여러 개 만들어 남은 시간을 갱신한다.
struct TodayUsEntry: TimelineEntry {
    /// entry 가 표시될 시각.
    let date: Date
    /// 오늘 payload. 없거나 날짜가 지났으면 nil (빈 상태).
    let payload: WidgetTodayPayload?
}

/// App Group 스냅샷을 읽어 「오늘의 우리」 timeline 을 만든다. 네트워크 · 인증을 쓰지 않는다.
struct TodayUsProvider: TimelineProvider {

    /// 남은 시간 라벨을 다시 그리는 간격.
    static let refreshStep: TimeInterval = 5 * 60
    /// 한 timeline 에 담는 최대 길이. 이후엔 WidgetKit 이 다시 timeline 을 요청한다.
    static let horizon: TimeInterval = 3 * 60 * 60

    func placeholder(in context: Context) -> TodayUsEntry {
        TodayUsEntry(date: Date(), payload: TodayUsSample.payload(now: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayUsEntry) -> Void) {
        let now = Date()
        let payload = Self.todayPayload(now: now) ?? (context.isPreview ? TodayUsSample.payload(now: now) : nil)
        completion(TodayUsEntry(date: now, payload: payload))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayUsEntry>) -> Void) {
        let now = Date()
        let payload = Self.todayPayload(now: now)
        let dates = Self.entryDates(now: now, calendar: .current)
        let entries = dates.map { TodayUsEntry(date: $0, payload: payload) }
        completion(Timeline(entries: entries, policy: .after(dates.last ?? now.addingTimeInterval(Self.horizon))))
    }

    /// entry 시각 목록 — 지금, 이후 5분 경계마다, 최대 3시간 또는 자정까지.
    ///
    /// - Parameters:
    ///   - now: 지금.
    ///   - calendar: 자정을 정할 달력.
    /// - Returns: 오름차순 시각. 마지막 값이 다음 timeline 요청 시점.
    static func entryDates(now: Date, calendar: Calendar) -> [Date] {
        let midnight = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(horizon)
        let end = min(midnight, now.addingTimeInterval(horizon))
        var dates = [now]
        var next = (now.timeIntervalSinceReferenceDate / refreshStep).rounded(.down) * refreshStep + refreshStep
        while next < end.timeIntervalSinceReferenceDate {
            dates.append(Date(timeIntervalSinceReferenceDate: next))
            next += refreshStep
        }
        dates.append(end)
        return dates
    }

    /// 오늘 날짜의 payload. 자정이 지나 앱이 아직 갱신하지 않았으면 어제 목록을 보여주지 않도록 nil.
    ///
    /// - Parameter now: 지금.
    /// - Returns: payload.
    static func todayPayload(now: Date) -> WidgetTodayPayload? {
        guard let payload = SharedTodayStore.read(), payload.date == WidgetGlance.todayISO(now: now) else { return nil }
        return payload
    }
}

// MARK: - Widget

/// 「오늘의 우리」 — 다음 일정 + 오늘 목록 (systemMedium).
struct TodayUsWidget: Widget {
    let kind: String = "TodayUsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TodayUsProvider()) { entry in
            TodayUsView(entry: entry)
                .widgetURL(URL(string: "linker://widget/today"))
                // Default 에선 시스템 배경, Tinted · Clear 에선 시스템이 이 배경을 지우고 글래스로 바꾼다.
                .containerBackground(for: .widget) { LinkerColor.widgetBackground }
        }
        .configurationDisplayName("오늘의 우리")
        .description("다음 일정과 오늘 우리 둘의 일정을 한눈에.")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: - Views

/// 「오늘의 우리」 본문.
struct TodayUsView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    /// 표시할 entry.
    let entry: TodayUsEntry

    var body: some View {
        let payload = entry.payload
        let colors = OwnerColors(payload: payload)
        let items = payload?.items ?? []
        let nowMinutes = Self.minutesOfDay(entry.date)
        let next = WidgetGlance.nextItem(items.map { .init(startTime: $0.startTime, endTime: $0.endTime) }, nowMinutes: nowMinutes)

        HStack(alignment: .top, spacing: 12) {
            NextScheduleCard(
                item: next.map { items[$0.index] },
                state: next?.state,
                colors: colors,
                fullColor: renderingMode == .fullColor
            )
            .frame(width: 138)

            TodayListColumn(
                header: payload.flatMap { WidgetGlance.dateHeader($0.date) } ?? WidgetGlance.dateHeader(WidgetGlance.todayISO(now: entry.date)) ?? "",
                items: items,
                colors: colors
            )
        }
    }

    /// 기기 달력 기준 자정부터 분.
    ///
    /// - Parameter date: 시각.
    /// - Returns: 분.
    static func minutesOfDay(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }
}

/// 좌측 다음 일정 카드. Tinted 에선 카드 · 글자가 틴트 색 (`widgetAccentable`), 바탕은 primary 반투명.
private struct NextScheduleCard: View {
    /// 다음 일정. 없으면 "남은 일정 없음".
    let item: WidgetSchedule?
    /// 남은 시간 상태.
    let state: WidgetGlance.NextState?
    /// 주인 색.
    let colors: OwnerColors
    /// Default(fullColor) 렌더링인지.
    let fullColor: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                // 노랑 · 민트 같은 밝은 주인 색은 연한 카드 위에서 글자로 읽기 어려워, 라벨은 secondary 로 두고 색은 카드 · 표식에만 쓴다.
                Text("다음 일정")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let item {
                    OwnerMark(kind: item.ownerKind, colors: colors).frame(width: 11, height: 7)
                    Text(ownerName(item.ownerKind))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if let item {
                Text(WidgetGlance.clock(item.startTime) ?? item.timeLabel ?? "")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                Text(item.title)
                    .font(.system(size: 17, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let state {
                    Text(WidgetGlance.remainingLabel(state))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
            } else {
                Text("남은 일정이 없어요")
                    .font(.system(size: 14, weight: .semibold))
                Text("오늘도 수고했어요")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
        .widgetAccentable()
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(fullColor ? AnyShapeStyle(accent.opacity(LinkerColor.widgetCardOpacity)) : AnyShapeStyle(.primary.opacity(LinkerColor.widgetCardOpacity)))
        }
    }

    /// 카드 강조 색 — 다음 일정 주인 색, 없으면 우리 색.
    private var accent: Color { colors.color(for: item?.ownerKind ?? "us") }

    private func ownerName(_ kind: String) -> String {
        switch kind {
        case "partner": "상대"
        case "us": "우리"
        default: "나"
        }
    }
}

/// 우측 날짜 헤더 + 오늘 목록 (최대 4줄 · 넘치면 개수만).
private struct TodayListColumn: View {
    /// "12월 3일 목요일".
    let header: String
    /// 오늘 항목 (payload 순서 = 할 일 → 시각순 → 종일).
    let items: [WidgetSchedule]
    /// 주인 색.
    let colors: OwnerColors

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(header)
                    .font(.system(size: 12, weight: .semibold))
                    .widgetAccentable()
                Spacer(minLength: 0)
                if !items.isEmpty {
                    Text("\(items.count)개")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            if items.isEmpty {
                Text("오늘은 일정이 없어요")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
            } else {
                ForEach(items.prefix(4)) { item in
                    row(item)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ item: WidgetSchedule) -> some View {
        HStack(spacing: 6) {
            Text(item.isTask ? "할 일" : (WidgetGlance.clock(item.startTime) ?? item.timeLabel ?? "종일"))
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .leading)
                .lineLimit(1)
            if item.isTask {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(.primary, lineWidth: 1.2)
                    .frame(width: 10, height: 10)
                    .frame(width: 13)
            } else {
                OwnerMark(kind: item.ownerKind, colors: colors).frame(width: 13, height: 8)
            }
            Text(item.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
        }
    }
}

/// 주인 표식. 색 (Default) 과 모양 (모든 모드) 을 같이 쓴다 — ● 나 · ○ 상대 · ●○ 우리.
struct OwnerMark: View {
    /// `me` · `partner` · `us`.
    let kind: String
    /// 주인 색.
    let colors: OwnerColors

    var body: some View {
        let color = colors.color(for: kind)
        GeometryReader { proxy in
            let d = min(proxy.size.height, proxy.size.width)
            switch kind {
            case "partner":
                Circle().strokeBorder(color, lineWidth: max(1.2, d * 0.18)).frame(width: d, height: d)
            case "us":
                HStack(spacing: -d * 0.35) {
                    Circle().fill(color).frame(width: d, height: d)
                    Circle().strokeBorder(color, lineWidth: max(1.2, d * 0.18)).frame(width: d, height: d)
                }
            default:
                Circle().fill(color).frame(width: d, height: d)
            }
        }
    }
}

// MARK: - Sample

/// 위젯 갤러리 · 프리뷰 샘플.
enum TodayUsSample {
    /// 지금 기준 오늘 샘플 payload.
    ///
    /// - Parameter now: 지금.
    /// - Returns: payload.
    static func payload(now: Date) -> WidgetTodayPayload {
        WidgetTodayPayload(
            date: WidgetGlance.todayISO(now: now),
            items: [
                WidgetSchedule(id: "t1", title: "꽃 예약하기", timeLabel: nil, ownerKind: "me", isTask: true, isDone: false),
                WidgetSchedule(id: "s1", title: "치과", timeLabel: "오전 11:00", ownerKind: "partner", isTask: false, isDone: false, startTime: "11:00", endTime: "12:00"),
                WidgetSchedule(id: "s2", title: "카페 데이트", timeLabel: "오후 02:00", ownerKind: "us", isTask: false, isDone: false, startTime: "14:00", endTime: "16:00"),
                WidgetSchedule(id: "s3", title: "팀 회식", timeLabel: "오후 07:30", ownerKind: "me", isTask: false, isDone: false, startTime: "19:30", endTime: nil),
            ]
        )
    }
}

#Preview("오늘의 우리", as: .systemMedium) {
    TodayUsWidget()
} timeline: {
    TodayUsEntry(date: Calendar.current.date(bySettingHour: 12, minute: 40, second: 0, of: Date())!, payload: TodayUsSample.payload(now: Date()))
    TodayUsEntry(date: Date(), payload: nil)
}

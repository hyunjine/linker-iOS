import SwiftUI
import UIKit

// 휠 피커 계열.
//
// Compose 쪽은 LazyColumn + snap fling + 알파 감쇠 + 중앙 하이라이트 바 + 상하 fade 로 UIPickerView 를
// 흉내냈지만, iOS 에서는 네이티브 휠 (`Picker(.wheel)` · `UIDatePicker(.wheels)`) 을 그대로 쓴다.
// 범위 제한 (min/max) · 5분 단위 · 윤년 처리도 UIDatePicker 가 담당한다.

/// 문자열 목록 휠 피커 (Compose `WheelPicker`). 네이티브 `Picker(.wheel)` 래퍼.
///
/// 여러 개를 `HStack` 에 나란히 둘 수 있다 (각 컬럼은 균등 폭으로 잘려 터치 영역이 겹치지 않는다).
struct WheelPicker: View {
    /// 표시할 항목 (위 → 아래).
    let items: [String]
    /// 선택 인덱스 바인딩. 스크롤이 멈출 때 갱신된다.
    @Binding var selectedIndex: Int

    var body: some View {
        Picker("", selection: $selectedIndex) {
            ForEach(items.indices, id: \.self) { index in
                Text(items[index])
                    .font(.pretendard(22))
                    .foregroundStyle(LinkerColor.textPrimary)
                    .tag(index)
            }
        }
        .pickerStyle(.wheel)
        .labelsHidden()
        .frame(maxWidth: .infinity)
        .clipped()
    }
}

/// 네이티브 `UIDatePicker` 휠 (ko_KR). 년/월 · 년/월/일 · 시각 모드를 하나로 감싼다.
///
/// SwiftUI `DatePicker` 는 `minuteInterval` · `.yearAndMonth` 모드를 노출하지 않아 UIKit 을 감싼다.
struct DateWheelPicker: UIViewRepresentable {
    /// 휠 구성.
    enum Mode {
        /// 년 · 월 (iOS 17.4+ `UIDatePicker.Mode.yearAndMonth`).
        case yearMonth
        /// 년 · 월 · 일.
        case date
        /// 오전/오후 · 시 · 분.
        case time
    }

    /// 선택 값 바인딩.
    @Binding var date: Date
    /// 휠 구성.
    var mode: Mode = .date
    /// 선택 가능한 최소값 (포함). 범위 밖 값은 휠이 자동으로 되돌린다.
    var minimum: Date?
    /// 선택 가능한 최대값 (포함).
    var maximum: Date?
    /// 분 휠 간격 (``Mode/time`` 에서만 의미). 기본 5분.
    var minuteInterval: Int = 5

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.preferredDatePickerStyle = .wheels
        picker.locale = Locale(identifier: "ko_KR")
        picker.calendar = Calendar(identifier: .gregorian)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.date = $date
        switch mode {
        case .yearMonth: picker.datePickerMode = .yearAndMonth
        case .date: picker.datePickerMode = .date
        case .time:
            picker.datePickerMode = .time
            picker.minuteInterval = minuteInterval
        }
        picker.minimumDate = minimum
        picker.maximumDate = maximum
        if picker.date != date {
            picker.setDate(date, animated: false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    /// `UIDatePicker` 값 변경 → 바인딩 전달.
    final class Coordinator: NSObject {
        /// 최신 바인딩.
        var date: Binding<Date>

        init(date: Binding<Date>) { self.date = date }

        @objc func changed(_ sender: UIDatePicker) {
            date.wrappedValue = sender.date
        }
    }
}

// MARK: - 피커 시트

/// 피커 시트 공통 본문: 휠 + 하단 "완료" CTA.
private struct PickerSheetBody<Wheel: View>: View {
    @ViewBuilder let wheel: () -> Wheel
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            wheel()
                .frame(maxWidth: .infinity)
            PrimaryButton("완료", action: onDone)
                .padding(.horizontal, 16)
        }
        .padding(.bottom, 8)
    }
}

/// 확정 / 취소를 구분하는 피커 시트 modifier. CTA = 확정, 드래그 다운 · 스크림 = 취소.
private struct DatePickerSheetModifier: ViewModifier {
    @Binding var isPresented: Bool
    let initial: () -> Date
    let mode: DateWheelPicker.Mode
    let minimum: Date?
    let maximum: Date?
    let onConfirm: (Date) -> Void
    let onCancel: () -> Void

    @State private var draft = Date()
    @State private var confirmed = false

    func body(content: Content) -> some View {
        content
            .appBottomSheet(isPresented: $isPresented, onDismiss: {
                if !confirmed { onCancel() }
            }) {
                PickerSheetBody {
                    DateWheelPicker(date: $draft, mode: mode, minimum: minimum, maximum: maximum)
                } onDone: {
                    confirmed = true
                    onConfirm(clamped(draft))
                    isPresented = false
                }
            }
            .onChange(of: isPresented, initial: true) { _, shown in
                guard shown else { return }
                confirmed = false
                draft = clamped(initial())
            }
    }

    private func clamped(_ date: Date) -> Date {
        var d = date
        if let minimum, d < minimum { d = minimum }
        if let maximum, d > maximum { d = maximum }
        return d
    }
}

/// `"HH:mm"` ↔ 오늘 날짜의 `Date` 변환 (시각 피커 전용).
private enum HourMinute {
    static func date(from text: String?) -> Date? {
        guard let text else { return nil }
        let parts = text.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Date())
    }

    static func string(from date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    /// 5분 슬롯으로 반올림 (`roundUp` 이면 올림, `roundDown` 이면 내림, 둘 다 아니면 가장 가까운 슬롯).
    static func snapped(_ date: Date, mode: FloatingPointRoundingRule) -> Date {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let total = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        let snapped = min(Int((total / 5).rounded(mode)) * 5, 23 * 60 + 55)
        return Calendar.current.date(bySettingHour: snapped / 60, minute: snapped % 60, second: 0, of: date) ?? date
    }
}

extension View {
    /// 년 · 월 피커 시트 (Compose `YearMonthPickerSheet`). 확정 값은 선택 월 1일 0시.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩.
    ///   - date: 처음 보여줄 날짜 (범위 밖이면 경계로 맞춘다).
    ///   - range: 선택 가능한 날짜 범위. 일 (day) 은 무시하고 년/월만 본다.
    ///   - onConfirm: "완료" 탭 시 선택 월의 1일.
    ///   - onCancel: 드래그 다운 · 스크림 탭으로 닫혔을 때.
    /// - Returns: 시트가 붙은 뷰.
    func yearMonthPickerSheet(
        isPresented: Binding<Bool>,
        date: Date,
        in range: ClosedRange<Date>,
        onConfirm: @escaping (Date) -> Void,
        onCancel: @escaping () -> Void = {}
    ) -> some View {
        let calendar = Calendar.current
        let monthStart = { (d: Date) in calendar.date(from: calendar.dateComponents([.year, .month], from: d)) ?? d }
        return modifier(DatePickerSheetModifier(
            isPresented: isPresented,
            initial: { date },
            mode: .yearMonth,
            minimum: monthStart(range.lowerBound),
            maximum: monthStart(range.upperBound),
            onConfirm: { onConfirm(monthStart($0)) },
            onCancel: onCancel
        ))
    }

    /// 년 · 월 · 일 피커 시트 (Compose `YearMonthDayPickerSheet`). 범위 밖 날짜는 휠에서 선택되지 않는다.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩.
    ///   - date: 처음 보여줄 날짜.
    ///   - range: 선택 가능한 날짜 범위.
    ///   - onConfirm: "완료" 탭 시 선택 날짜 (0시).
    ///   - onCancel: 드래그 다운 · 스크림 탭으로 닫혔을 때.
    /// - Returns: 시트가 붙은 뷰.
    func yearMonthDayPickerSheet(
        isPresented: Binding<Bool>,
        date: Date,
        in range: ClosedRange<Date>,
        onConfirm: @escaping (Date) -> Void,
        onCancel: @escaping () -> Void = {}
    ) -> some View {
        let calendar = Calendar.current
        return modifier(DatePickerSheetModifier(
            isPresented: isPresented,
            initial: { date },
            mode: .date,
            minimum: calendar.startOfDay(for: range.lowerBound),
            maximum: calendar.startOfDay(for: range.upperBound),
            onConfirm: { onConfirm(calendar.startOfDay(for: $0)) },
            onCancel: onCancel
        ))
    }

    /// 시각 피커 시트 (Compose `TimePickerSheet`). 오전/오후 · 시 · 분 (5분 단위) 휠.
    ///
    /// 5분 단위가 아닌 초기값은 가장 가까운 슬롯으로, `minTime` 은 올림 · `maxTime` 은 내림으로 맞춘다.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩.
    ///   - time: 처음 보여줄 24h `"HH:mm"`. `nil` · 파싱 실패면 `"10:00"`.
    ///   - minTime: 선택 가능한 최소 시각 `"HH:mm"` (포함).
    ///   - maxTime: 선택 가능한 최대 시각 `"HH:mm"` (포함).
    ///   - onConfirm: "완료" 탭 시 24h `"HH:mm"`.
    ///   - onCancel: 드래그 다운 · 스크림 탭으로 닫혔을 때.
    /// - Returns: 시트가 붙은 뷰.
    func timePickerSheet(
        isPresented: Binding<Bool>,
        time: String?,
        minTime: String? = nil,
        maxTime: String? = nil,
        onConfirm: @escaping (String) -> Void,
        onCancel: @escaping () -> Void = {}
    ) -> some View {
        modifier(DatePickerSheetModifier(
            isPresented: isPresented,
            initial: {
                HourMinute.snapped(HourMinute.date(from: time) ?? HourMinute.date(from: "10:00") ?? Date(), mode: .toNearestOrAwayFromZero)
            },
            mode: .time,
            minimum: HourMinute.date(from: minTime).map { HourMinute.snapped($0, mode: .up) },
            maximum: HourMinute.date(from: maxTime).map { HourMinute.snapped($0, mode: .down) },
            onConfirm: { onConfirm(HourMinute.string(from: $0)) },
            onCancel: onCancel
        ))
    }
}

#Preview("Wheel pickers") {
    @Previewable @State var year = 2
    @Previewable @State var month = 7
    @Previewable @State var date = Date()
    ScrollView {
        VStack(spacing: 24) {
            HStack(spacing: 0) {
                WheelPicker(items: (2024...2030).map { "\($0)년" }, selectedIndex: $year)
                WheelPicker(items: (1...12).map { "\($0)월" }, selectedIndex: $month)
            }
            .padding(.horizontal, 40)
            DateWheelPicker(date: $date, mode: .yearMonth)
            DateWheelPicker(date: $date, mode: .date)
            DateWheelPicker(date: $date, mode: .time)
        }
    }
}

#Preview("Time picker sheet") {
    @Previewable @State var shown = true
    @Previewable @State var time = "14:30"
    Button("시작 \(time)") { shown = true }
        .timePickerSheet(isPresented: $shown, time: time, minTime: "09:00", maxTime: "18:00") { time = $0 }
}

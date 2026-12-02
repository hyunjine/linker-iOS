import SwiftUI
import UIKit

// 날짜 · 시각 피커 (#472). 커스텀 휠 시트 대신 iOS 기본 피커를 그대로 쓴다.
//
// - 폼 행 안의 날짜 · 시각: ``AppDatePicker`` (`DatePicker` `.compact`) — 탭하면 시스템 달력 · 시각 팝업.
// - 고르는 즉시 저장되는 단독 선택 (디데이 기준일): `.calendarPickerSheet` (`DatePicker` `.graphical` + "완료").
//   compact 는 달력 칸을 누를 때마다 값이 바뀌어 매번 저장되므로, 확정 버튼이 있는 시트로 한 번만 넘긴다.
// - 연 · 월 이동 (메인 캘린더 제목): ``YearMonthWheelPicker`` (`UIDatePicker` `.yearAndMonth` 휠).
//   SwiftUI `DatePicker` 에는 연 · 월 모드가 없어 UIKit 을 감싼다.
//
// 시각 피커의 5분 단위는 ``AppDatePicker/configureAppearance()`` 의 `UIDatePicker.appearance().minuteInterval`
// 로 건다 (SwiftUI `DatePicker` 는 `minuteInterval` 을 노출하지 않는다). 앱의 모든 시각 피커는 5분 단위다.

/// 한국어 · 그레고리력 피커 환경 (기기 언어와 무관하게 "2026년 12월 2일" · "오후 2:05").
private extension View {
    func koreanPickerEnvironment() -> some View {
        environment(\.locale, Locale(identifier: "ko_KR"))
            .environment(\.calendar, Calendar(identifier: .gregorian))
    }
}

/// 폼 행에 넣는 iOS 기본 compact 날짜 · 시각 피커. 라벨은 숨기고 (행이 그린다) 접근성 라벨로만 쓴다.
///
/// 값은 팝업에서 고르는 즉시 바인딩에 반영된다. 범위 밖 값은 시스템 피커가 고를 수 없게 막는다.
struct AppDatePicker: View {
    /// 접근성 라벨 (예: "시작일").
    let label: String
    /// 선택 값.
    @Binding var selection: Date
    /// 선택 가능 범위 (포함). nil 이면 제한 없음.
    let range: ClosedRange<Date>?
    /// 표시 구성 (`.date` · `.hourAndMinute`).
    let components: DatePickerComponents

    /// - Parameters:
    ///   - label: 접근성 라벨.
    ///   - selection: 선택 값 바인딩.
    ///   - range: 선택 가능 범위. nil 이면 제한 없음.
    ///   - displayedComponents: 표시 구성. 기본 날짜.
    init(
        _ label: String,
        selection: Binding<Date>,
        in range: ClosedRange<Date>? = nil,
        displayedComponents: DatePickerComponents = .date
    ) {
        self.label = label
        _selection = selection
        self.range = range
        components = displayedComponents
    }

    var body: some View {
        Group {
            if let range {
                DatePicker(label, selection: $selection, in: range, displayedComponents: components)
            } else {
                DatePicker(label, selection: $selection, displayedComponents: components)
            }
        }
        .datePickerStyle(.compact)
        .labelsHidden()
        .tint(LinkerColor.primaryBlue)
        .koreanPickerEnvironment()
    }

    /// 앱 전역 `UIDatePicker` 외형 설정. 앱 시작 시 한 번 부른다.
    ///
    /// SwiftUI `DatePicker` 는 내부적으로 `UIDatePicker` 를 쓰므로 appearance 의 분 간격 (5분) 이 compact 시각 팝업에도 걸린다.
    static func configureAppearance() {
        UIDatePicker.appearance().minuteInterval = 5
    }
}

// MARK: - 달력 시트

/// 달력 (`.graphical`) + "완료" 시트. 드래그 다운 · 스크림은 취소.
private struct CalendarPickerSheetModifier: ViewModifier {
    @Binding var isPresented: Bool
    let initial: Date
    let range: ClosedRange<Date>
    let onConfirm: (Date) -> Void

    @State private var draft = Date()

    func body(content: Content) -> some View {
        content
            .appBottomSheet(isPresented: $isPresented) {
                VStack(spacing: 12) {
                    DatePicker("날짜", selection: $draft, in: range, displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .tint(LinkerColor.primaryBlue)
                        .koreanPickerEnvironment()
                        .padding(.horizontal, 16)
                    PrimaryButton("완료") {
                        onConfirm(Calendar.current.startOfDay(for: clamped(draft)))
                        isPresented = false
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.bottom, 8)
            }
            .onChange(of: isPresented, initial: true) { _, shown in
                if shown { draft = clamped(initial) }
            }
    }

    private func clamped(_ date: Date) -> Date {
        min(max(date, range.lowerBound), range.upperBound)
    }
}

extension View {
    /// iOS 기본 달력 (`DatePicker` `.graphical`) 시트. "완료" 로만 확정한다.
    ///
    /// 폼 안이면 ``AppDatePicker`` 가 낫다. 고르는 즉시 저장되는 곳처럼 확정 단계가 필요할 때 쓴다.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩.
    ///   - date: 처음 보여줄 날짜 (범위 밖이면 경계로 맞춘다).
    ///   - range: 선택 가능 범위 (포함).
    ///   - onConfirm: "완료" 탭 시 선택 날짜 (0시).
    /// - Returns: 시트가 붙은 뷰.
    func calendarPickerSheet(
        isPresented: Binding<Bool>,
        date: Date,
        in range: ClosedRange<Date>,
        onConfirm: @escaping (Date) -> Void
    ) -> some View {
        modifier(CalendarPickerSheetModifier(isPresented: isPresented, initial: date, range: range, onConfirm: onConfirm))
    }
}

// MARK: - 연 · 월 휠

/// iOS 기본 연 · 월 휠 (`UIDatePicker` `.yearAndMonth`, ko_KR). 값은 휠이 멈출 때마다 바인딩에 반영된다.
///
/// SwiftUI `DatePicker` 에 연 · 월 모드가 없어 UIKit 을 감싼다. 바인딩 값은 선택 월 안의 임의 시각이므로
/// 호출부가 월 단위로 해석한다.
struct YearMonthWheelPicker: UIViewRepresentable {
    /// 선택 값 바인딩.
    @Binding var selection: Date
    /// 선택 가능 범위 (포함). 일 (day) 은 무시된다.
    var range: ClosedRange<Date>?

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .yearAndMonth
        picker.preferredDatePickerStyle = .wheels
        picker.locale = Locale(identifier: "ko_KR")
        picker.calendar = Calendar(identifier: .gregorian)
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.selection = $selection
        picker.minimumDate = range?.lowerBound
        picker.maximumDate = range?.upperBound
        if picker.date != selection {
            picker.setDate(selection, animated: false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(selection: $selection) }

    /// `UIDatePicker` 값 변경 → 바인딩 전달.
    final class Coordinator: NSObject {
        /// 최신 바인딩.
        var selection: Binding<Date>

        init(selection: Binding<Date>) { self.selection = selection }

        @objc func changed(_ sender: UIDatePicker) {
            selection.wrappedValue = sender.date
        }
    }
}

#Preview("Pickers") {
    @Previewable @State var date = Date()
    @Previewable @State var sheet = false
    VStack(spacing: 24) {
        HStack {
            Text("날짜")
            Spacer()
            AppDatePicker("날짜", selection: $date)
        }
        HStack {
            Text("시각")
            Spacer()
            AppDatePicker("시각", selection: $date, displayedComponents: .hourAndMinute)
        }
        YearMonthWheelPicker(selection: $date)
        Button("달력 시트") { sheet = true }
    }
    .padding()
    .calendarPickerSheet(isPresented: $sheet, date: date, in: Date.distantPast...Date.now) { date = $0 }
}

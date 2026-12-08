import SwiftUI
import UIKit

/// 팔레트 끝의 "커스텀 색상" 스와치 (Compose `CustomColorSwatch`). 무지개 링 + 안쪽 흰 원.
///
/// 커스텀 hex 가 현재 선택된 색이면 `ringColor` 로 바깥 선택 링을 그려 프리셋 스와치와 같은 하이라이트를 준다.
struct CustomColorSwatch: View {
    /// 선택 링 색. `nil` 이면 링 없음 (rest 상태).
    let ringColor: Color?
    /// 탭 콜백 — 보통 커스텀 색상 시트를 연다.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if let ringColor {
                    Circle().strokeBorder(ringColor, lineWidth: 2)
                    rainbow(outer: 22, inner: 14)
                } else {
                    rainbow(outer: 28, inner: 18)
                }
            }
            .frame(width: 32, height: 32)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("커스텀 색상")
    }

    private func rainbow(outer: CGFloat, inner: CGFloat) -> some View {
        Circle()
            .fill(AngularGradient(colors: LinkerColor.customSwatchRainbow, center: .center))
            .frame(width: outer, height: outer)
            .overlay { Circle().fill(LinkerColor.surfaceCard).frame(width: inner, height: inner) }
    }
}

extension View {
    /// 캘린더 커스텀 색상 편집 시트 (Compose `CustomColorSheet`, #247).
    ///
    /// 색상휠 (색조 · 채도) + 밝기 슬라이더 + HEX 입력. 상단은 ✕ / 타이틀 / ✓ ``SheetToolbar`` (#550).
    /// 시스템 `ColorPicker` 는 별도 모달이 한 번 더 떠서 확정 / 취소 흐름이 맞지 않아 직접 구성한다.
    ///
    /// - Parameters:
    ///   - isPresented: 표시 여부 바인딩.
    ///   - initialHex: 처음 표시할 hex (`#` 유무 · 6/8 자리 무관).
    ///   - onConfirm: 저장 탭 시 `"#RRGGBB"` (대문자). 시트 닫기는 이 modifier 가 처리.
    /// - Returns: 시트가 붙은 뷰.
    func customColorSheet(
        isPresented: Binding<Bool>,
        initialHex: String,
        onConfirm: @escaping (String) -> Void
    ) -> some View {
        appBottomSheet(isPresented: isPresented, background: LinkerColor.surfaceGray, showsDragIndicator: false) {
            CustomColorSheetContent(initialHex: initialHex) {
                isPresented.wrappedValue = false
            } onConfirm: { hex in
                onConfirm(hex)
                isPresented.wrappedValue = false
            }
        }
    }
}

/// 커스텀 색상 시트 본문. 시트 밖 (카탈로그 등) 에 그대로 놓을 수도 있다.
struct CustomColorSheetContent: View {
    /// 처음 표시할 hex.
    let initialHex: String
    /// ✕ 탭.
    let onCancel: () -> Void
    /// 저장 탭. `"#RRGGBB"`.
    let onConfirm: (String) -> Void

    /// `#` 없는 대문자 hex (최대 6자리). 휠 · 슬라이더 · 입력 모두 이 값을 중심으로 동기화된다.
    @State private var hex = ""
    @State private var hsb = HSB(hue: 0, saturation: 1, brightness: 1)

    var body: some View {
        VStack(spacing: 16) {
            SheetToolbar(
                title: "커스텀 색상",
                confirmStyle: .checkmark,
                confirmEnabled: hex.count == 6,
                onCancel: onCancel
            ) {
                if hex.count == 6 { onConfirm("#\(hex)") }
            }

            HueSaturationWheel(hsb: $hsb)
                .frame(height: 240)
                .padding(.horizontal, 8)

            BrightnessSlider(hsb: $hsb)
                .frame(height: 32)
                .padding(.horizontal, 8)

            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(hexString: hex.padding(toLength: 6, withPad: "0", startingAt: 0)) ?? LinkerColor.calendarBlue)
                    .frame(width: 48, height: 48)
                AppInputCard(label: "HEX", text: $hex, placeholder: "RRGGBB")
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .onSubmit { if hex.count == 6 { onConfirm("#\(hex)") } }
            }
        }
        .padding(16)
        .onAppear {
            hex = Self.sanitize(initialHex)
            hsb = HSB(hex: hex)
        }
        .onChange(of: hex) { _, newValue in
            let clean = Self.sanitize(newValue)
            if clean != newValue {
                hex = clean
            } else if clean.count == 6, HSB(hex: clean).hex != hsb.hex {
                hsb = HSB(hex: clean)
            }
        }
        .onChange(of: hsb) { _, newValue in
            if newValue.hex != hex { hex = newValue.hex }
        }
    }

    /// hex 로 유효한 문자만 남겨 대문자 6자리로 자른다.
    private static func sanitize(_ input: String) -> String {
        String(input.uppercased().filter { $0.isHexDigit }.prefix(6))
    }
}

/// 색조 · 채도 · 밝기 (0...1).
private struct HSB: Equatable {
    var hue: Double
    var saturation: Double
    var brightness: Double

    init(hue: Double, saturation: Double, brightness: Double) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
    }

    init(hex: String) {
        let color = UIColor(Color(hexString: hex) ?? LinkerColor.calendarBlue)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        self.init(hue: h, saturation: s, brightness: b)
    }

    var color: Color { Color(hue: hue, saturation: saturation, brightness: brightness) }

    var hex: String { String(color.rgbHexString().dropFirst()) }
}

/// 원형 색상휠. 각도 = 색조, 중심 거리 = 채도. 밝기는 휠 전체에 어둡게 덮는다.
private struct HueSaturationWheel: View {
    @Binding var hsb: HSB

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let radius = size / 2
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2)
            let angle = hsb.hue * 2 * .pi
            let knob = CGPoint(
                x: center.x + cos(angle) * hsb.saturation * radius,
                y: center.y - sin(angle) * hsb.saturation * radius
            )

            ZStack {
                Circle()
                    .fill(AngularGradient(
                        colors: stride(from: 1.0, through: 0.0, by: -1.0 / 12).map { Color(hue: $0, saturation: 1, brightness: 1) },
                        center: .center
                    ))
                Circle()
                    .fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
                Circle()
                    .fill(Color.black.opacity(1 - hsb.brightness))
            }
            .frame(width: size, height: size)
            .position(center)
            .overlay {
                Circle()
                    .fill(hsb.color)
                    .stroke(.white, lineWidth: 3)
                    .shadow(radius: 2)
                    .frame(width: 26, height: 26)
                    .position(knob)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                let dx = value.location.x - center.x
                let dy = center.y - value.location.y
                var hue = atan2(dy, dx) / (2 * .pi)
                if hue < 0 { hue += 1 }
                hsb.hue = hue
                hsb.saturation = min(1, hypot(dx, dy) / radius)
            })
        }
    }
}

/// 현재 색조 · 채도에서 밝기만 조절하는 가로 슬라이더.
private struct BrightnessSlider: View {
    @Binding var hsb: HSB

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            Capsule()
                .fill(LinearGradient(
                    colors: [.black, Color(hue: hsb.hue, saturation: hsb.saturation, brightness: 1)],
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                .overlay(alignment: .leading) {
                    Circle()
                        .fill(hsb.color)
                        .stroke(.white, lineWidth: 3)
                        .shadow(radius: 2)
                        .frame(width: height - 4, height: height - 4)
                        .offset(x: (width - height) * hsb.brightness + 2)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    hsb.brightness = min(1, max(0, (value.location.x - height / 2) / (width - height)))
                })
        }
    }
}

#Preview("Custom color") {
    @Previewable @State var shown = true
    @Previewable @State var picked = "#FF77A9"
    VStack(spacing: 24) {
        HStack(spacing: 12) {
            ForEach(LinkerColor.calendarPresets, id: \.id) { preset in
                Circle().fill(preset.color).frame(width: 28, height: 28)
            }
            CustomColorSwatch(ringColor: nil) { shown = true }
            CustomColorSwatch(ringColor: LinkerColor.calendarColor(for: picked)) { shown = true }
        }
        Text(picked).font(.linker(15))
    }
    .customColorSheet(isPresented: $shown, initialHex: picked) { picked = $0 }
}

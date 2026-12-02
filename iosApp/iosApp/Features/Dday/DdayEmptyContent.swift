import SwiftUI

/// 디데이 미설정 상태 (Kotlin `DdayEmptyScreen`, #329). 아이콘 · 안내 문구 · "디데이 설정하기" CTA → 달력 시트 (iOS 기본 `.graphical`, #472).
struct DdayEmptyContent: View {
    /// 피커에서 날짜를 확정했을 때. 저장은 상위 (화면 모델) 몫.
    let onConfirmDate: (CalendarDate) -> Void

    @State private var pickerShown = false
    /// 시트 기본값 — 화면 진입 시점의 오늘.
    @State private var today = CalendarDate.today

    var body: some View {
        VStack(spacing: 0) {
            DdayEmptyIcon()
            Text("아직 디데이가 없어요")
                .font(.pretendard(18, weight: .bold))
                .foregroundStyle(LinkerColor.textPrimary)
                .padding(.top, 20)
            Text("특별한 날을 설정하고\n함께한 시간을 확인해보세요")
                .font(.pretendard(14, weight: .medium))
                .lineSpacing(21 - 14 * 1.19)
                .foregroundStyle(LinkerColor.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            Button {
                pickerShown = true
            } label: {
                Text("디데이 설정하기")
                    .font(.pretendard(15, weight: .bold))
                    .foregroundStyle(LinkerColor.onPrimary)
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.roundedRectangle(radius: 16))
            .controlSize(.large)
            .tint(LinkerColor.primaryBlue)
            .padding(.top, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 40)
        .calendarPickerSheet(
            isPresented: $pickerShown,
            date: today.date,
            in: ddayPickerRange(today: today),
            onConfirm: { onConfirmDate(CalendarDate($0)) }
        )
    }
}

/// 80pt 회색 정사각 위 캘린더 프레임 + 상단 구분선 + 중앙 "D" (Figma 4180:63389 좌표 그대로).
private struct DdayEmptyIcon: View {
    /// Kotlin `EmptyMuted` (#BDBDC3) 에 가장 가까운 팔레트 색.
    private let muted = LinkerColor.chevron

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 20)
                .fill(LinkerColor.surfaceGray)
                .frame(width: 80, height: 80)
            // 캘린더 본체 48x44 at (16, 22).
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(muted, lineWidth: 2)
                .frame(width: 48, height: 44)
                .offset(x: 16, y: 22)
            // 좌 · 우 고리 3x10 at (26, 16) · (51, 16).
            Capsule().fill(muted).frame(width: 3, height: 10).offset(x: 26, y: 16)
            Capsule().fill(muted).frame(width: 3, height: 10).offset(x: 51, y: 16)
            // 상단 구분선 48x2 at (16, 33).
            Rectangle().fill(muted).frame(width: 48, height: 2).offset(x: 16, y: 33)
            // "D" — 본체 영역 가운데에서 6pt 아래.
            Text("D")
                .font(.pretendard(16, weight: .bold))
                .foregroundStyle(muted)
                .offset(y: 6)
                .frame(width: 48, height: 44)
                .offset(x: 16, y: 22)
        }
        .frame(width: 80, height: 80)
        .accessibilityHidden(true)
    }
}

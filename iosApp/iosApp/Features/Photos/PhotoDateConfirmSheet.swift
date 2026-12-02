import SwiftUI
import UIKit

/// 사진을 고른 뒤 뜨는 날짜 확인 시트 내용 (Kotlin `PhotoDateConfirmSheet`). 미리보기 + 날짜 행 + 올리기 버튼.
///
/// 업로드가 끝날 때까지 시트를 닫지 않는다 — 진행 · 실패를 보던 자리에서 보여주고, 실패하면 같은 버튼으로 바로
/// 다시 시도하게 하려는 의도. 띄우는 쪽이 `.appBottomSheet` 로 감싼다. 날짜 상세 시트 (#450) 도 같은 뷰를
/// 그 날짜로 seed 해 쓴다.
struct PhotoDateConfirmSheet: View {
    /// 고른 사진 미리보기. nil 이면 회색 자리만.
    let preview: UIImage?
    /// 업로드 진행 중. 버튼이 "올리는 중…" 으로 바뀌고 탭을 무시한다.
    let busy: Bool
    /// 업로드 실패. 안내 문구 + 버튼 라벨이 "다시 시도" 로 바뀐다.
    let failed: Bool
    /// 올리기 탭 — 고른 날짜를 넘긴다.
    let onConfirm: (Date) -> Void

    /// 고른 날짜. 시트를 새로 띄울 때마다 `initialDate` 로 시작한다 (시트 내용이 매번 새로 만들어진다).
    @State private var date: Date
    @State private var showDatePicker = false

    /// - Parameters:
    ///   - preview: 고른 사진 미리보기.
    ///   - initialDate: 기본 날짜. 사진첩에서 올리면 오늘, 날짜 상세에서 올리면 그 날짜.
    ///   - busy: 업로드 진행 중.
    ///   - failed: 업로드 실패.
    ///   - onConfirm: 올리기 탭 콜백.
    init(preview: UIImage?, initialDate: Date, busy: Bool, failed: Bool, onConfirm: @escaping (Date) -> Void) {
        self.preview = preview
        self.busy = busy
        self.failed = failed
        self.onConfirm = onConfirm
        _date = State(initialValue: initialDate)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("사진 추가")
                .font(.pretendard(17, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)

            // 미리보기 — 사진첩 그리드와 같은 1:1 크롭으로 결과를 예상할 수 있게 한다.
            LinkerColor.avatarPlaceholderBg
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFill()
                    }
                }
                .clipShape(.rect(cornerRadius: 18))
                .containerRelativeFrame(.horizontal) { width, _ in width * 0.7 }
                .accessibilityLabel("고른 사진")

            Button {
                showDatePicker = true
            } label: {
                HStack(spacing: 6) {
                    Text("날짜")
                        .font(.pretendard(16, weight: .medium))
                        .foregroundStyle(LinkerColor.textPrimary)
                    Spacer()
                    Text(PhotoDate.display(date))
                        .font(.pretendard(16))
                        .foregroundStyle(LinkerColor.textSecondary)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LinkerColor.chevron)
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(LinkerColor.surfaceGray, in: .rect(cornerRadius: 14))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(busy)

            if failed {
                Text("사진을 올리지 못했어요. 다시 시도해 주세요.")
                    .font(.pretendard(13))
                    .foregroundStyle(LinkerColor.destructiveRed)
            }

            PrimaryButton(busy ? "올리는 중…" : failed ? "다시 시도" : "사진첩에 올리기") {
                if !busy { onConfirm(date) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 24)
        .yearMonthDayPickerSheet(
            isPresented: $showDatePicker,
            date: date,
            in: PhotoDate.pickerRange(around: date),
            onConfirm: { date = $0 }
        )
    }
}

#Preview("PhotoDateConfirmSheet") {
    @Previewable @State var shown = true
    Color.clear.appBottomSheet(isPresented: $shown) {
        PhotoDateConfirmSheet(preview: nil, initialDate: .now, busy: false, failed: true) { _ in }
    }
}

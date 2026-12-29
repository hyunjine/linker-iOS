import SwiftUI
import UIKit

/// 사진을 고른 뒤 뜨는 날짜 확인 시트 내용 (Kotlin `PhotoDateConfirmSheet`).
///
/// 찍은 날짜 (EXIF) 가 있는 사진은 그 날짜로 올리고, **없는 사진에만** 날짜를 직접 고른다 (#613). 고르는 날짜의 기본값은 오늘.
/// - 한 장: 미리보기 + 날짜 행 (찍은 날짜면 읽기 전용) + 안내 + 올리기 버튼.
/// - 여러 장 (#539): 썸네일 줄 (사진별 날짜 캡션, 직접 고르는 날짜는 파랑) + 날짜 없는 사진이 있으면 날짜 행 + 안내 +
///   진행 막대 + 올리기 버튼.
///
/// 업로드가 끝날 때까지 시트를 닫지 않는다 — 진행 · 실패를 보던 자리에서 보여주고, 실패하면 실패한 사진만 남겨
/// 같은 버튼으로 다시 시도하거나 "건너뛰기" 로 버리게 하려는 의도. 띄우는 쪽 (사진첩) 이 `.appBottomSheet` 로 감싼다.
struct PhotoDateConfirmSheet: View {
    /// 시트에 남은 사진 (고른 순서). 실패 후에는 실패한 사진만.
    let items: [PendingPhoto]
    /// 업로드 진행 상황. nil 이면 업로드 중이 아니다.
    let progress: PhotoUploadProgress?
    /// 직전 업로드에서 실패한 사진이 있는지.
    let failed: Bool
    /// 직전 업로드에서 올리려던 장수 (실패 안내용).
    let attempted: Int
    /// 올리기 · 다시 시도 탭 — 찍은 날짜가 없는 사진에 붙일 날짜.
    let onConfirm: (Date) -> Void
    /// 건너뛰기 탭 (여러 장 실패 후) — 남은 사진을 버리고 닫는다.
    let onSkip: () -> Void

    /// 찍은 날짜가 없는 사진에 붙일 날짜. 여러 장이면 모두 같은 날짜를 쓴다.
    @State private var undatedDate: Date
    /// 피커 범위 기준 (Kotlin: 1900 ~ 기준 연도 + 100년). 고를 때마다 범위가 바뀌지 않게 처음 날짜로 고정한다.
    private let rangeAnchor: Date

    /// - Parameters:
    ///   - items: 올릴 사진 (고른 순서).
    ///   - now: 올리는 시각. 찍은 날짜가 없는 사진의 기본 날짜.
    ///   - progress: 업로드 진행 상황.
    ///   - failed: 직전 업로드 실패 여부.
    ///   - attempted: 직전에 올리려던 장수.
    ///   - onConfirm: 올리기 탭 콜백.
    ///   - onSkip: 건너뛰기 탭 콜백.
    init(
        items: [PendingPhoto],
        now: Date,
        progress: PhotoUploadProgress?,
        failed: Bool,
        attempted: Int,
        onConfirm: @escaping (Date) -> Void,
        onSkip: @escaping () -> Void
    ) {
        self.items = items
        self.progress = progress
        self.failed = failed
        self.attempted = attempted
        self.onConfirm = onConfirm
        self.onSkip = onSkip
        _undatedDate = State(initialValue: now)
        rangeAnchor = now
    }

    private var busy: Bool { progress != nil }
    private var isBatch: Bool { items.count > 1 || attempted > 1 }

    var body: some View {
        VStack(spacing: 16) {
            Text(items.count > 1 ? "사진 \(items.count)장 추가" : "사진 추가")
                .font(.linker(17, weight: .semibold))
                .foregroundStyle(LinkerColor.textPrimary)

            if items.count > 1 {
                thumbnailStrip
            } else if let item = items.first {
                singlePreview(item)
            }
            dateSection
            notes

            if let progress, progress.total > 1 {
                ProgressView(value: Double(progress.done), total: Double(progress.total))
                    .tint(LinkerColor.primaryBlue)
                    .accessibilityLabel("업로드 진행 \(progress.done)/\(progress.total)")
            }

            if failed {
                Text(PhotoBatch.failureMessage(attempted: attempted, failed: items.count))
                    .font(.linker(13))
                    .foregroundStyle(LinkerColor.destructiveRed)
            }

            VStack(spacing: 4) {
                PrimaryButton(PhotoBatch.buttonTitle(count: items.count, progress: progress, failed: failed)) {
                    guard !busy else { return }
                    onConfirm(undatedDate)
                }
                if failed && isBatch {
                    Button("건너뛰기", action: onSkip)
                        .font(.linker(15, weight: .medium))
                        .foregroundStyle(LinkerColor.textSecondary)
                        .padding(.vertical, 8)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 24)
    }

    // MARK: - 한 장

    /// 미리보기 — 사진첩 그리드와 같은 1:1 크롭으로 결과를 예상할 수 있게 한다.
    private func singlePreview(_ item: PendingPhoto) -> some View {
        LinkerColor.avatarPlaceholderBg
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let preview = item.photo.previewImage {
                    Image(uiImage: preview).resizable().scaledToFill()
                }
            }
            .clipShape(.rect(cornerRadius: 18))
            .containerRelativeFrame(.horizontal) { width, _ in width * 0.7 }
            .accessibilityLabel("고른 사진")
    }

    // MARK: - 여러 장

    /// 고른 사진 썸네일 줄 — 사진마다 올라갈 날짜를 캡션으로. 실패한 사진에는 빨간 표시.
    private var thumbnailStrip: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    VStack(spacing: 6) {
                        LinkerColor.avatarPlaceholderBg
                            .frame(width: 84, height: 84)
                            .overlay {
                                if let image = item.photo.thumbnailImage {
                                    Image(uiImage: image).resizable().scaledToFill()
                                }
                            }
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) {
                                if item.failed {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .font(.system(size: 18, weight: .semibold))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(LinkerColor.onPrimary, LinkerColor.destructiveRed)
                                        .padding(4)
                                }
                            }
                        Text(displayDate(item))
                            .font(.linker(12))
                            .foregroundStyle(item.photo.takenAt == nil ? LinkerColor.primaryBlue : LinkerColor.textPrimary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(thumbnailAccessibilityLabel(item))
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -16)
    }

    private func thumbnailAccessibilityLabel(_ item: PendingPhoto) -> String {
        let date = displayDate(item)
        return item.failed ? "\(date) 사진, 올리지 못함" : "\(date) 사진"
    }

    // MARK: - 공통

    /// 사진이 올라갈 날짜 표기.
    private func displayDate(_ item: PendingPhoto) -> String {
        PhotoDate.display(PhotoBatch.takenOn(item.photo, undatedDate: undatedDate))
    }

    /// 날짜 행. 찍은 날짜가 없는 사진이 있으면 고르는 행, 한 장이고 찍은 날짜가 있으면 읽기 전용 행.
    /// 여러 장이 모두 찍은 날짜가 있으면 캡션으로 충분해 행을 두지 않는다.
    @ViewBuilder
    private var dateSection: some View {
        let undated = PhotoBatch.undatedCount(items)
        if undated > 0 {
            // iOS 기본 compact 피커 (#472). 탭하면 시스템 달력 팝업.
            dateRow(undated < items.count ? "날짜 없는 사진 \(undated)장" : "날짜") {
                AppDatePicker("날짜", selection: $undatedDate, in: PhotoDate.pickerRange(around: rangeAnchor))
            }
            .disabled(busy)
        } else if items.count == 1, let item = items.first {
            dateRow("날짜") {
                Text(displayDate(item))
                    .font(.linker(16))
                    .foregroundStyle(LinkerColor.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// 회색 바탕 한 줄 — 왼쪽 라벨 · 오른쪽 값.
    ///
    /// - Parameters:
    ///   - label: 왼쪽 라벨.
    ///   - value: 오른쪽 내용 (피커 또는 날짜 글자).
    private func dateRow(_ label: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.linker(16, weight: .medium))
                .foregroundStyle(LinkerColor.textPrimary)
            Spacer()
            value()
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(LinkerColor.surfaceGray, in: .rect(cornerRadius: 14))
    }

    /// 날짜 · 위치 안내.
    private var notes: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(PhotoBatch.notes(for: items), id: \.self) { Text($0) }
        }
        .font(.linker(13))
        .foregroundStyle(LinkerColor.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if DEBUG
extension PendingPhoto {
    /// 프리뷰용 단색 사진.
    ///
    /// - Parameters:
    ///   - color: 채울 색.
    ///   - takenAt: EXIF 촬영 시각.
    ///   - coordinate: EXIF 촬영 위치.
    ///   - failed: 업로드 실패 표시.
    /// - Returns: 프리뷰 사진.
    static func preview(
        _ color: UIColor,
        takenAt: Date? = nil,
        coordinate: PhotoCoordinate? = nil,
        failed: Bool = false
    ) -> PendingPhoto {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 120))
        }
        let data = image.jpegData(compressionQuality: 0.8) ?? Data()
        var item = PendingPhoto(photo: PreparedPhoto(
            original: data,
            thumbnail: data,
            takenAt: takenAt.map { PhotoTakenAt(date: $0, utcOffsetMinutes: 540) },
            coordinate: coordinate
        ))
        item.failed = failed
        return item
    }
}

#Preview("한 장 · 찍은 날짜 · 위치 있음") {
    @Previewable @State var shown = true
    Color.clear.appBottomSheet(isPresented: $shown) {
        PhotoDateConfirmSheet(
            items: [.preview(.systemTeal, takenAt: .now, coordinate: PhotoCoordinate(latitude: 37.54, longitude: 127.04))],
            now: .now, progress: nil, failed: false, attempted: 0,
            onConfirm: { _ in }, onSkip: {}
        )
    }
}

#Preview("한 장 · 찍은 날짜 없음") {
    @Previewable @State var shown = true
    Color.clear.appBottomSheet(isPresented: $shown) {
        PhotoDateConfirmSheet(
            items: [.preview(.systemTeal)], now: .now, progress: nil, failed: false, attempted: 0,
            onConfirm: { _ in }, onSkip: {}
        )
    }
}

#Preview("여러 장 · 섞임") {
    @Previewable @State var shown = true
    Color.clear.appBottomSheet(isPresented: $shown) {
        PhotoDateConfirmSheet(
            items: [.preview(.systemRed, takenAt: .now.addingTimeInterval(-86_400 * 40)), .preview(.systemGreen), .preview(.systemBlue)],
            now: .now, progress: nil, failed: false, attempted: 0,
            onConfirm: { _ in }, onSkip: {}
        )
    }
}

#Preview("여러 장 · 일부 실패") {
    @Previewable @State var shown = true
    Color.clear.appBottomSheet(isPresented: $shown) {
        PhotoDateConfirmSheet(
            items: [.preview(.systemOrange, failed: true), .preview(.systemPurple, failed: true)],
            now: .now, progress: nil, failed: true, attempted: 5,
            onConfirm: { _ in }, onSkip: {}
        )
    }
}
#endif

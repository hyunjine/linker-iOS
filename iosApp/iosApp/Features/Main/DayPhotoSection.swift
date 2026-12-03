import SwiftUI

/// 날짜 상세 사진 썸네일 한 변 (Figma `PhotoStrip` · Kotlin `PHOTO_TILE`).
private let photoTileSize: CGFloat = 76

/// 날짜 상세 시트의 사진 섹션 (Figma "날짜 상세 · 사진" · Kotlin `PhotoSection`).
///
/// "사진 N" 헤더 + 가로 목록. 선두의 "사진 추가" 타일로 사진이 없는 날에도 바로 올릴 수 있다 (커플 연결 상태에서만).
/// 업로드 중에는 추가 타일 자리에 진행 표시를 띄운다.
struct DayPhotoSection: View {
    /// 그날 사진.
    let photos: [PhotoItem]
    /// "사진 추가" 타일 노출 여부. 커플 미연결이면 올릴 대상이 없어 숨긴다.
    let showsAddTile: Bool
    /// 사진을 고른 뒤 인코딩 · 업로드 중. 추가 타일이 진행 표시로 바뀌고 탭을 받지 않는다.
    let busy: Bool
    /// "사진 추가" 타일 탭.
    let onAdd: () -> Void
    /// 썸네일 탭 — 전체 보기로.
    let onSelect: (PhotoItem) -> Void

    /// - Parameters:
    ///   - photos: 그날 사진.
    ///   - showsAddTile: "사진 추가" 타일 노출 여부.
    ///   - busy: 인코딩 · 업로드 진행 중.
    ///   - onAdd: 추가 타일 탭 콜백.
    ///   - onSelect: 썸네일 탭 콜백.
    init(
        photos: [PhotoItem],
        showsAddTile: Bool,
        busy: Bool,
        onAdd: @escaping () -> Void,
        onSelect: @escaping (PhotoItem) -> Void
    ) {
        self.photos = photos
        self.showsAddTile = showsAddTile
        self.busy = busy
        self.onAdd = onAdd
        self.onSelect = onSelect
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("사진 \(photos.count)")
                .font(.linker(13, weight: .semibold))
                .foregroundStyle(LinkerColor.textSecondary)
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 8) {
                    if showsAddTile { addTile }
                    ForEach(photos) { photo in
                        Button { onSelect(photo) } label: {
                            PhotoImage(path: photo.thumbPath, url: photo.thumbURL)
                                .frame(width: photoTileSize, height: photoTileSize)
                                .clipShape(.rect(cornerRadius: 12))
                                .contentShape(.rect(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("이 날 사진")
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: photoTileSize)
        }
    }

    /// 선두 "사진 추가" 타일. 진행 중이면 스피너.
    private var addTile: some View {
        Button(action: onAdd) {
            VStack(spacing: 2) {
                if busy {
                    ProgressView().tint(LinkerColor.textSecondary)
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 16, weight: .medium))
                        .frame(width: 18, height: 18)
                    Text("사진 추가")
                        .font(.linker(11, weight: .semibold))
                }
            }
            .foregroundStyle(LinkerColor.textSecondary)
            .frame(width: photoTileSize, height: photoTileSize)
            .background(LinkerColor.surfaceGray, in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .accessibilityLabel(busy ? "사진 올리는 중" : "사진 추가")
    }
}

#Preview("DayPhotoSection") {
    VStack(spacing: 24) {
        DayPhotoSection(photos: [], showsAddTile: true, busy: false, onAdd: {}, onSelect: { _ in })
        DayPhotoSection(photos: [], showsAddTile: true, busy: true, onAdd: {}, onSelect: { _ in })
    }
    .background(LinkerColor.surfaceCard)
}

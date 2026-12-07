import SwiftUI

/// 날짜 상세 사진 썸네일 한 변 (Figma `PhotoStrip` · Kotlin `PHOTO_TILE`).
private let photoTileSize: CGFloat = 76

/// 날짜 상세 시트의 사진 섹션 박스 (Figma "날짜 상세 · 사진" · Kotlin `PhotoSection`, #509 · #518).
///
/// 다른 섹션과 같은 ``GroupedBox`` 안에 그날 사진을 가로 목록으로 보여준다. 사진 추가는 시트 상단 `사진` chip 이 맡는다.
/// 인코딩 · 업로드 중에는 목록 맨 앞에 진행 타일을 띄우고, 사진도 진행도 없으면 박스 안 안내 문구 한 줄을 보여준다.
/// 섹션 헤더 ("사진 N") 는 시트가 다른 섹션과 같은 방식으로 그린다.
struct DayPhotoSection: View {
    /// 그날 사진.
    let photos: [PhotoItem]
    /// 사진을 고른 뒤 인코딩 · 업로드 중. 목록 앞에 진행 타일을 띄운다.
    let busy: Bool
    /// 썸네일 탭 — 전체 보기로.
    let onSelect: (PhotoItem) -> Void

    /// - Parameters:
    ///   - photos: 그날 사진.
    ///   - busy: 인코딩 · 업로드 진행 중.
    ///   - onSelect: 썸네일 탭 콜백.
    init(photos: [PhotoItem], busy: Bool, onSelect: @escaping (PhotoItem) -> Void) {
        self.photos = photos
        self.busy = busy
        self.onSelect = onSelect
    }

    var body: some View {
        GroupedBox(emptyText: "사진이 없어요") {
            if busy || !photos.isEmpty {
                strip
            }
        }
    }

    /// 썸네일 가로 목록. 박스 안쪽 12pt 여백.
    private var strip: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                if busy { progressTile }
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
            .padding(12)
        }
        .scrollIndicators(.hidden)
        .frame(height: photoTileSize + 24)
    }

    /// 업로드 진행 타일.
    private var progressTile: some View {
        ProgressView()
            .tint(LinkerColor.textSecondary)
            .frame(width: photoTileSize, height: photoTileSize)
            .background(LinkerColor.surfaceCard, in: .rect(cornerRadius: 12))
            .accessibilityLabel("사진 올리는 중")
    }
}

#Preview("DayPhotoSection") {
    VStack(spacing: 24) {
        DayPhotoSection(photos: [], busy: false, onSelect: { _ in })
        DayPhotoSection(photos: [], busy: true, onSelect: { _ in })
    }
    .padding(20)
    .background(LinkerColor.surfaceCard)
}

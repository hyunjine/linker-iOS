import SwiftUI

/// 사진 전체화면 보기 (#583). 사진 상세 (``PhotoViewerView``) 에서 사진을 탭하면 줌 전환으로 열린다.
///
/// 검정 배경에 사진을 화면에 맞춰 보여주고, **확대 (핀치 · 더블 탭) 는 이 화면에서만** 된다. 상세 화면과 같은
/// ``PhotoViewerModel`` 을 공유해 좌우로 넘긴 사진이 닫은 뒤 상세에도 그대로 남고, 파트너 삭제 (#540) 도 상세의
/// 실시간 구독이 그대로 반영한다. 한 번 탭하면 상단 크롬 (닫기 · 날짜) 과 상태 바를 숨기거나 다시 보이고,
/// 1배일 때 아래로 쓸어내리거나 ✕ 를 누르면 닫힌다.
struct PhotoFullScreenView: View {
    /// 상세 화면과 공유하는 모델.
    @Bindable var model: PhotoViewerModel
    /// 닫기 (✕ · 쓸어 닫기).
    let onClose: () -> Void

    /// 상단 크롬 · 상태 바 표시 여부. 한 번 탭으로 토글.
    @State private var chromeVisible = true
    /// 쓸어 닫기 진행도 (0~1). 배경 · 크롬을 그만큼 투명하게 한다.
    @State private var dismissProgress: CGFloat = 0

    /// - Parameters:
    ///   - model: 상세 화면과 공유하는 모델.
    ///   - onClose: 닫기 콜백.
    init(model: PhotoViewerModel, onClose: @escaping () -> Void) {
        self.model = model
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            LinkerColor.photoViewerBackground
                .opacity(1 - dismissProgress)
                .ignoresSafeArea()
            if case let .loaded(items) = model.state {
                TabView(selection: $model.selection) {
                    ForEach(items) { photo in
                        ZoomablePhoto(
                            photo: photo,
                            isActive: photo.id == model.selection,
                            onSingleTap: { chromeVisible.toggle() },
                            onDismissProgress: { dismissProgress = $0 },
                            onDismiss: onClose
                        )
                        .tag(photo.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .ignoresSafeArea()
            }
        }
        .overlay(alignment: .top) {
            if chromeVisible {
                topBar
                    .opacity(1 - dismissProgress)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
        .statusBarHidden(!chromeVisible)
        .persistentSystemOverlays(chromeVisible ? .automatic : .hidden)
        // 검정 배경 위라 상태 바 · 글래스 버튼을 어두운 외관으로 맞춘다.
        .preferredColorScheme(.dark)
    }

    /// ✕ 닫기 · 날짜 · 올린 사람 · 위치 (n / N).
    private var topBar: some View {
        ZStack {
            if let photo = model.current {
                VStack(spacing: 2) {
                    Text(PhotoDate.display(photo.takenOn))
                        .font(.linker(15, weight: .semibold))
                        .foregroundStyle(LinkerColor.photoViewerForeground)
                    Text(subtitle(for: photo))
                        .font(.linker(12))
                        .foregroundStyle(LinkerColor.photoViewerSubtext)
                }
                .accessibilityElement(children: .combine)
            }
            HStack {
                GlassCircleButton(
                    systemImage: "xmark",
                    accessibilityLabel: "닫기",
                    glyphColor: LinkerColor.photoViewerForeground,
                    action: onClose
                )
                Spacer()
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 24)
        .background(alignment: .top) {
            LinearGradient(
                colors: [LinkerColor.photoViewerChromeScrim, .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }

    /// 올린 사람 · 위치 (예: `나 · 3 / 12`). 한 장뿐이면 위치를 뺀다.
    private func subtitle(for photo: PhotoItem) -> String {
        guard case let .loaded(items) = model.state, items.count > 1,
              let index = items.firstIndex(where: { $0.id == photo.id }) else { return photo.uploaderLabel }
        return "\(photo.uploaderLabel) · \(PhotoPosition.label(index: index, count: items.count))"
    }
}

/// 전체화면 위치 표시 (#583).
enum PhotoPosition {
    /// 사람이 읽는 1부터 시작하는 위치.
    ///
    /// - Parameters:
    ///   - index: 0부터 시작하는 인덱스.
    ///   - count: 전체 장수.
    /// - Returns: `"3 / 12"` 형식.
    static func label(index: Int, count: Int) -> String {
        "\(index + 1) / \(count)"
    }
}

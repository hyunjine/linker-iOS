import SwiftUI
import UIKit

/// 사진 확대 계산 (#533). 뷰에서 떼어 단위 테스트한다. 좌표는 모두 1배 (확대 전) 이미지 뷰 기준.
enum PhotoZoom {
    /// 최소 배율 — 화면에 꼭 맞춘 상태.
    static let minScale: CGFloat = 1
    /// 최대 배율.
    static let maxScale: CGFloat = 4
    /// 더블 탭 확대 배율.
    static let doubleTapScale: CGFloat = 2.5

    /// 배율을 허용 범위 (``minScale`` ~ ``maxScale``) 로 자른다.
    ///
    /// - Parameter scale: 원하는 배율.
    /// - Returns: 범위 안 배율.
    static func clampedScale(_ scale: CGFloat) -> CGFloat {
        min(max(scale, minScale), maxScale)
    }

    /// 확대된 상태로 볼지 (부동소수 오차를 감안해 1배보다 조금이라도 크면 확대로 본다).
    ///
    /// - Parameter scale: 현재 배율.
    /// - Returns: 확대 중이면 `true`.
    static func isZoomed(_ scale: CGFloat) -> Bool {
        scale > minScale + 0.01
    }

    /// 이미지를 비율 유지로 영역 안에 꼭 맞춘 크기 (aspect fit).
    ///
    /// - Parameters:
    ///   - image: 이미지 크기.
    ///   - bounds: 그릴 영역 크기.
    /// - Returns: 맞춘 크기. 어느 한쪽이 0 이면 `.zero`.
    static func fittedSize(image: CGSize, in bounds: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let ratio = min(bounds.width / image.width, bounds.height / image.height)
        return CGSize(width: image.width * ratio, height: image.height * ratio)
    }

    /// 콘텐츠가 영역보다 작은 축을 가운데 두는 여백. 큰 축은 0 (그 축은 스크롤로 이동).
    ///
    /// - Parameters:
    ///   - content: 현재 (확대 반영된) 콘텐츠 크기.
    ///   - bounds: 보이는 영역 크기.
    /// - Returns: 위아래 · 좌우 여백.
    static func centeringInset(content: CGSize, bounds: CGSize) -> UIEdgeInsets {
        let horizontal = max(0, (bounds.width - content.width) / 2)
        let vertical = max(0, (bounds.height - content.height) / 2)
        return UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    /// 더블 탭 지점을 중심으로 `scale` 배 확대했을 때 보일 영역. 이미지 밖이 보이지 않도록 영역을 이미지 안으로 민다.
    ///
    /// - Parameters:
    ///   - scale: 목표 배율 (``clampedScale(_:)`` 로 자른다).
    ///   - center: 탭한 지점 (1배 이미지 뷰 좌표).
    ///   - content: 1배 이미지 뷰 크기.
    ///   - bounds: 보이는 영역 크기.
    /// - Returns: `UIScrollView.zoom(to:animated:)` 에 넘길 1배 좌표 영역.
    static func zoomRect(scale: CGFloat, center: CGPoint, content: CGSize, bounds: CGSize) -> CGRect {
        let scale = clampedScale(scale)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        let origin = CGPoint(
            x: clamp(center.x - size.width / 2, lower: 0, upper: content.width - size.width),
            y: clamp(center.y - size.height / 2, lower: 0, upper: content.height - size.height)
        )
        return CGRect(origin: origin, size: size)
    }

    /// `value` 를 `lower...upper` 로 자른다. 범위가 뒤집혀 있으면 (영역이 콘텐츠보다 큰 축) 가운데 값을 쓴다.
    private static func clamp(_ value: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
        guard lower <= upper else { return (lower + upper) / 2 }
        return min(max(value, lower), upper)
    }
}

/// 확대 가능한 사진 한 장 (#533). 원본을 캐시 → 네트워크 순으로 읽고, 원본이 오기 전에는 메모리의 썸네일을 보여준다.
///
/// 확대 · 이동은 ``ZoomableImageView`` (`UIScrollView`) 가 맡는다 — 핀치 1~4배, 더블 탭으로 탭한 지점 2.5배 ↔ 1배,
/// 확대 중 드래그로 이동 (사진 경계에서 멈춤). 1배일 때는 스크롤할 게 없어 드래그가 바깥 페이지 넘김으로 간다.
struct ZoomablePhoto: View {
    /// 보여줄 사진.
    let photo: PhotoItem
    /// 지금 보고 있는 페이지인지. 다른 사진으로 넘어가면 확대를 1배로 되돌린다.
    let isActive: Bool

    @State private var image: UIImage?

    /// - Parameters:
    ///   - photo: 보여줄 사진.
    ///   - isActive: 현재 페이지 여부.
    init(photo: PhotoItem, isActive: Bool) {
        self.photo = photo
        self.isActive = isActive
    }

    var body: some View {
        let shown = image ?? PhotoImageCache.shared.memoryImage(for: photo.thumbPath)
        ZStack {
            if let shown {
                ZoomableImageView(image: shown, isActive: isActive)
            } else {
                LinkerColor.avatarPlaceholderBg
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(PhotoDate.display(photo.takenOn)) 사진")
        .accessibilityAddTraits(.isImage)
        .task(id: TaskKey(path: photo.originalPath, url: photo.originalURL)) {
            if let hit = PhotoImageCache.shared.memoryImage(for: photo.originalPath) {
                image = hit
                return
            }
            if let loaded = await PhotoImageCache.shared.image(for: photo.originalPath, url: photo.originalURL) {
                image = loaded
            }
        }
    }

    private struct TaskKey: Equatable {
        let path: String
        let url: URL?
    }
}

/// `UIScrollView` 확대 뷰 (#533).
///
/// 순수 SwiftUI 제스처 (`MagnifyGesture` + `DragGesture` + `scaleEffect`) 조합 대신 UIKit 줌을 쓰는 이유:
/// 탭 · 핀치 지점 기준 확대, 경계 클램프 · 바운스 · 감속이 기본 제공되고, 바깥 `TabView` 페이지 스크롤과의
/// 제스처 우선순위를 UIKit 스크롤 뷰 중첩 규칙이 정리해 준다 (확대 중에는 안쪽이 드래그를 먹고, 1배면 바깥이 넘긴다).
struct ZoomableImageView: UIViewRepresentable {
    /// 그릴 이미지.
    let image: UIImage
    /// 현재 페이지 여부. false 가 되면 확대를 즉시 1배로 되돌린다.
    let isActive: Bool

    func makeUIView(context: Context) -> ZoomingScrollView {
        ZoomingScrollView()
    }

    func updateUIView(_ view: ZoomingScrollView, context: Context) {
        view.setImage(image)
        if !isActive { view.resetZoom(animated: false) }
    }
}

/// 이미지 한 장을 담은 확대용 스크롤 뷰. 1배에서 이미지가 화면에 꼭 맞고 (aspect fit), 작은 축은 가운데 둔다.
final class ZoomingScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    /// 마지막으로 레이아웃한 영역 크기. 바뀌면 (회전 · 첫 배치) 1배 레이아웃을 다시 잡는다.
    private var laidOutBounds: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        minimumZoomScale = PhotoZoom.minScale
        maximumZoomScale = PhotoZoom.maxScale
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        decelerationRate = .fast
        contentInsetAdjustmentBehavior = .never
        bouncesZoom = true
        backgroundColor = .clear
        imageView.contentMode = .scaleToFill
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 이미지를 바꾼다. 썸네일 → 원본처럼 비율이 같으면 확대 상태를 유지하고 이미지만 갈아 끼운다.
    ///
    /// - Parameter image: 새 이미지.
    func setImage(_ image: UIImage) {
        guard imageView.image !== image else { return }
        let previous = imageView.image?.size
        imageView.image = image
        let sameAspect = previous.map { abs($0.width / max($0.height, 1) - image.size.width / max(image.size.height, 1)) < 0.01 } ?? false
        if !sameAspect || !PhotoZoom.isZoomed(zoomScale) { layoutImage() }
    }

    /// 1배로 되돌린다.
    ///
    /// - Parameter animated: 애니메이션 여부.
    func resetZoom(animated: Bool) {
        guard zoomScale != PhotoZoom.minScale else { return }
        setZoomScale(PhotoZoom.minScale, animated: animated)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != laidOutBounds {
            laidOutBounds = bounds.size
            layoutImage()
        }
    }

    /// 1배 기준으로 이미지 뷰 크기 · 콘텐츠 크기를 다시 잡는다.
    private func layoutImage() {
        zoomScale = PhotoZoom.minScale
        let fitted = PhotoZoom.fittedSize(image: imageView.image?.size ?? .zero, in: bounds.size)
        imageView.frame = CGRect(origin: .zero, size: fitted)
        contentSize = fitted
        centerContent()
    }

    /// 콘텐츠가 화면보다 작은 축을 가운데 둔다.
    private func centerContent() {
        contentInset = PhotoZoom.centeringInset(content: contentSize, bounds: bounds.size)
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        if PhotoZoom.isZoomed(zoomScale) {
            setZoomScale(PhotoZoom.minScale, animated: true)
        } else {
            let rect = PhotoZoom.zoomRect(
                scale: PhotoZoom.doubleTapScale,
                center: gesture.location(in: imageView),
                content: imageView.bounds.size,
                bounds: bounds.size
            )
            zoom(to: rect, animated: true)
        }
    }

    // MARK: - UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? {
        imageView
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
    }
}

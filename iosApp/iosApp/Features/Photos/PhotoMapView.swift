import MapKit
import SwiftUI

/// 사진 지도 (#613). 사진첩 우상단 지도 버튼에서 진입.
///
/// 위치 있는 사진을 썸네일 핀으로 보여주고, 겹치는 핀은 장수 배지를 단 묶음으로 합친다 (``PhotoMapClustering``).
/// 묶음을 탭하면 확대하고, 더 나눌 수 없으면 그 사진들만 넘겨 보는 사진 상세를 연다. 위치 없는 사진은 장수만 하단 캡슐로 알린다.
struct PhotoMapView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: PhotoMapModel
    /// false 면 (프리뷰) 조회 · 구독을 하지 않는다.
    private let live: Bool

    init() {
        _model = State(initialValue: PhotoMapModel())
        live = true
    }

    #if DEBUG
    /// 프리뷰 · 화면 확인용. 주어진 모델을 그대로 그리고 서버 조회를 하지 않는다.
    ///
    /// - Parameter model: 표시할 상태가 채워진 모델.
    init(previewModel model: PhotoMapModel) {
        _model = State(initialValue: model)
        live = false
    }
    #endif

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if case let .loaded(_, count) = model.state, count > 0 {
                    unlocatedLabel(count)
                }
            }
            .background(LinkerColor.surfaceGray)
            .linkerNavigationBar(title: "사진 지도")
            .task {
                guard live else { return }
                await model.reload()
            }
            .task {
                guard live else { return }
                await model.observeRealtime()
            }
            .onChange(of: scenePhase) { _, phase in
                guard live, phase == .active else { return }
                Task { await model.reload() }
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .loading:
            LoadingContent()
        case .failed:
            LoadFailedContent("사진을 불러오지 못했어요") { Task { await model.reload() } }
        case let .loaded(located, _) where located.isEmpty:
            LinkerEmptyState(
                "지도에 표시할 사진이 없어요",
                systemImage: "map",
                description: "위치 정보가 있는 사진을 올리면\n여기에 표시돼요"
            )
        case let .loaded(located, _):
            PhotoClusterMap(photos: located) { id, scope in
                router.push(.photoViewer(photoID: id, scope: scope))
            }
            .ignoresSafeArea()
        }
    }

    /// 「위치 없는 사진 N장」 글래스 캡슐. 안내만 하고 탭 동작은 없다.
    private func unlocatedLabel(_ count: Int) -> some View {
        Text("위치 없는 사진 \(count)장")
            .font(.linker(15, weight: .medium))
            .foregroundStyle(LinkerColor.textPrimary)
            .padding(.horizontal, 20)
            .frame(height: 44)
            .glassEffect(.regular, in: .capsule)
            .padding(.bottom, 16)
            .allowsHitTesting(false)
    }
}

/// 사진 핀이 놓인 지도. 확대 · 축소가 끝날 때마다 축척에 맞춰 핀을 다시 묶는다.
private struct PhotoClusterMap: View {
    /// 위치 있는 사진 (최신순).
    let photos: [PhotoItem]
    /// 사진 상세 열기 — 처음 보여줄 사진 id 와 넘겨 볼 범위.
    let onOpen: (UUID, [UUID]?) -> Void

    @State private var camera: MapCameraPosition = .automatic
    /// 지금 축척 (화면 1pt 당 `MKMapPoint`). 지도가 처음 자리를 잡기 전에는 nil.
    @State private var scale: Double?
    @State private var viewSize: CGSize = .zero

    var body: some View {
        // 기울이기 · 회전은 끈다 — 축척 하나로 핀이 겹치는지 계산한다.
        Map(position: $camera, interactionModes: [.pan, .zoom]) {
            if let scale {
                ForEach(PhotoMapClustering.clusters(photos, scale: scale)) { cluster in
                    Annotation(
                        "",
                        coordinate: CLLocationCoordinate2D(
                            latitude: cluster.coordinate.latitude,
                            longitude: cluster.coordinate.longitude
                        ),
                        anchor: .bottom
                    ) {
                        Button { tap(cluster) } label: { PhotoMapPin(cluster: cluster) }
                            .buttonStyle(.plain)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .mapControls {}
        .background(MapTopBlurRemover())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            let first = viewSize == .zero
            viewSize = size
            if first, let rect = PhotoMapClustering.initialRect(photos, viewSize: size) { camera = .rect(rect) }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            guard viewSize.width > 0 else { return }
            scale = context.rect.width / viewSize.width
        }
    }

    private func tap(_ cluster: PhotoCluster) {
        guard let scale else { return }
        switch PhotoMapClustering.tapAction(for: cluster, scale: scale, viewSize: viewSize) {
        case let .zoom(rect):
            withAnimation(.smooth) { camera = .rect(rect) }
        case let .open(photoID, scope):
            onOpen(photoID, scope)
        }
    }
}

/// 지도가 상단 바 아래에 직접 그리는 블러를 없앤다 — 다른 화면처럼 버튼 · 타이틀의 글래스만 남긴다 (#508, #613).
///
/// `MKMapView` 는 스크롤 뷰와 별개로 자체 스크롤 엣지 효과 뷰를 넣어, 공통 내비게이션 바의 `scrollEdgeEffectHidden` 이 닿지 않고
/// 끄는 공개 API 도 없다. 그래서 그 뷰를 찾아 숨긴다. iOS 업데이트로 뷰 이름이 바뀌면 블러가 다시 보일 뿐 지도 동작에는 영향이 없다.
private struct MapTopBlurRemover: UIViewRepresentable {
    /// - Parameter context: 뷰 컨텍스트.
    /// - Returns: 화면에 붙을 때마다 블러를 찾아 숨기는 투명 뷰.
    func makeUIView(context: Context) -> RemoverView { RemoverView() }

    /// - Parameters:
    ///   - uiView: 갱신할 뷰. 바뀌는 값이 없어 아무것도 하지 않는다.
    ///   - context: 뷰 컨텍스트.
    func updateUIView(_ uiView: RemoverView, context: Context) {}

    /// 블러 뷰는 지도가 화면에 붙은 뒤에 생기므로, 붙을 때마다 나타날 때까지 프레임마다 찾는다 (최대 3초).
    /// 지도는 다른 화면에 다녀올 때마다 숨긴 블러를 스스로 다시 켜므로, 찾은 뒤에는 `isHidden` 을 계속 지켜보며 켜지는 즉시 되돌린다.
    final class RemoverView: UIView {
        private var displayLink: CADisplayLink?
        private var deadline: CFTimeInterval = 0
        /// 숨긴 블러 뷰. 지도가 새로 만들면 바뀐다.
        private weak var blur: UIView?
        private var hiddenObservation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            displayLink?.invalidate()
            displayLink = nil
            guard window != nil else { return }
            deadline = CACurrentMediaTime() + 3
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            displayLink = link
        }

        /// 이미 숨긴 블러가 있어도 끝까지 찾는다 — 돌아온 직후 지도가 블러 뷰를 새로 만들 수 있다.
        @objc private func tick() {
            hideBlur()
            guard CACurrentMediaTime() > deadline else { return }
            displayLink?.invalidate()
            displayLink = nil
        }

        /// 블러 뷰를 찾아 숨기고, 다시 켜지는지 지켜본다.
        private func hideBlur() {
            guard let window,
                  let map = Self.first(in: window, where: { $0 is MKMapView }),
                  let found = Self.first(in: map, where: { String(describing: type(of: $0)) == "ScrollEdgeEffectView" }),
                  found !== blur
            else { return }
            blur = found
            found.isHidden = true
            hiddenObservation = found.observe(\.isHidden) { view, _ in
                MainActor.assumeIsolated {
                    if !view.isHidden { view.isHidden = true }
                }
            }
        }

        /// - Parameters:
        ///   - view: 찾기 시작할 뷰.
        ///   - matches: 찾는 뷰인지 판정.
        /// - Returns: 하위 뷰까지 훑어 처음 맞는 뷰. 없으면 nil.
        private static func first(in view: UIView, where matches: (UIView) -> Bool) -> UIView? {
            if matches(view) { return view }
            for subview in view.subviews {
                if let found = first(in: subview, where: matches) { return found }
            }
            return nil
        }
    }
}

/// 사진 핀 — 흰 테두리 썸네일 + 아래 꼬리, 묶음이면 우상단 장수 배지 (Figma 594:2985).
private struct PhotoMapPin: View {
    /// 표시할 핀.
    let cluster: PhotoCluster

    private var count: Int { cluster.photos.count }

    var body: some View {
        VStack(spacing: 2.5) {
            PhotoImage(path: cluster.cover.thumbPath, url: cluster.cover.thumbURL)
                .frame(width: 60, height: 60)
                .clipShape(.rect(cornerRadius: 14))
                .padding(3)
                .background(LinkerColor.photoPinFrame, in: .rect(cornerRadius: 17))
            PinTail()
                .fill(LinkerColor.photoPinFrame)
                .frame(width: 14, height: 7.5)
        }
        .compositingGroup()
        .shadow(color: LinkerColor.photoPinShadow, radius: 5, y: 3)
        .overlay(alignment: .topTrailing) {
            if count > 1 { badge.offset(x: 10, y: -11) }
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count > 1 ? "사진 \(count)장 묶음" : "\(PhotoDate.display(cluster.cover.takenOn)) 사진")
        .accessibilityAddTraits(.isButton)
    }

    /// 묶음 장수 배지.
    private var badge: some View {
        Text("\(count)")
            .font(.linker(13, weight: .semibold))
            .foregroundStyle(LinkerColor.photoPinBadgeText)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(LinkerColor.photoPinBadgeBg, in: .capsule)
            .padding(2)
            .background(LinkerColor.photoPinFrame, in: .capsule)
            .fixedSize()
    }
}

/// 핀 아래 역삼각형 꼬리.
private struct PinTail: Shape {
    /// - Parameter rect: 그릴 영역.
    /// - Returns: 꼭짓점이 아래로 향한 삼각형.
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

#if DEBUG
#Preview("사진 지도 · 빈 상태") {
    @Previewable @State var model = {
        let model = PhotoMapModel()
        model.debugSet(state: .loaded(located: [], unlocatedCount: 11))
        return model
    }()
    NavigationStack { PhotoMapView(previewModel: model) }
        .environment(AppRouter())
}
#endif

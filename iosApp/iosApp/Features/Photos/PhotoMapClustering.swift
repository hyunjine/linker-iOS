import CoreGraphics
import MapKit

/// 지도 핀 하나 — 사진 한 장 또는 겹쳐서 묶인 여러 장 (#613).
struct PhotoCluster: Identifiable, Hashable, Sendable {
    /// 묶인 사진 (입력 순서 = 최신순). 비어 있지 않다.
    let photos: [PhotoItem]
    /// 핀 위치. 대표 사진 (``cover``) 의 촬영 위치.
    let coordinate: PhotoCoordinate

    /// 대표 사진 — 묶음에서 가장 최근 사진. 핀 썸네일로 쓴다.
    var cover: PhotoItem { photos[0] }
    /// 대표 사진 id. 확대 · 축소로 장수가 바뀌어도 같은 핀으로 이어진다.
    var id: UUID { cover.id }
}

/// 핀을 탭했을 때 할 일 (#613).
enum PhotoClusterTap: Equatable {
    /// 이 영역이 화면에 차도록 확대한다.
    case zoom(MKMapRect)
    /// 사진 상세를 연다. `scope` 가 있으면 그 사진들만 넘겨 본다.
    case open(photoID: UUID, scope: [UUID]?)

    /// `MKMapRect` 가 `Equatable` 이 아니라 직접 비교한다.
    ///
    /// - Parameters:
    ///   - lhs: 왼쪽 값.
    ///   - rhs: 오른쪽 값.
    /// - Returns: 같은 동작이면 true.
    static func == (lhs: PhotoClusterTap, rhs: PhotoClusterTap) -> Bool {
        switch (lhs, rhs) {
        case let (.zoom(a), .zoom(b)): MKMapRectEqualToRect(a, b)
        case let (.open(a, scopeA), .open(b, scopeB)): a == b && scopeA == scopeB
        default: false
        }
    }
}

/// 사진 핀 묶기 계산 (#613). 화면에서 분리해 단위 테스트한다.
///
/// 축척 (`scale`) 은 화면 1pt 가 차지하는 `MKMapPoint` 길이다. 화면 이동만으로 묶음이 바뀌지 않게 보이는 영역이 아니라
/// 모든 사진을 대상으로 묶는다.
enum PhotoMapClustering {
    /// 이 거리 (pt) 안에 있는 두 핀은 겹쳐 보이므로 묶는다. 핀 (66 × 76) 에 장수 배지가 튀어나오는 만큼 더한 크기.
    static let pinSize = CGSize(width: 74, height: 84)
    /// 더 확대해도 나누지 않는 한계 (화면 1pt = 0.25m). 핀 폭이 약 18m 라 GPS 오차 안의 같은 장소 사진은 한 묶음으로 남는다.
    static let minMetersPerPoint = 0.25
    /// 처음 화면 · 확대 영역의 최소 폭 (m). 한 곳에만 사진이 있을 때 지나치게 가까이 보이지 않게 한다.
    static let minInitialSpan = 1_500.0
    /// 영역을 맞출 때 화면 가장자리에 남길 여백 (pt) — 상단 바 · 핀 높이 · 하단 캡슐을 피한다.
    static let fitPadding = CGSize(width: 60, height: 170)

    /// 축척에 맞춰 사진을 묶는다. 앞선 (최근) 사진부터 자리를 잡고, 이미 있는 핀과 겹치는 사진은 가장 가까운 핀에 넣는다.
    /// 핀은 항상 실제 촬영 위치에 놓이고 서로 겹치지 않는다.
    ///
    /// - Parameters:
    ///   - photos: 사진 (최신순). 위치 없는 사진은 건너뛴다.
    ///   - scale: 화면 1pt 당 `MKMapPoint`.
    /// - Returns: 핀 목록 (대표 사진 순서).
    static func clusters(_ photos: [PhotoItem], scale: Double) -> [PhotoCluster] {
        var pins: [(point: MKMapPoint, coordinate: PhotoCoordinate, photos: [PhotoItem])] = []
        let width = pinSize.width * scale
        let height = pinSize.height * scale
        for photo in photos {
            guard let coordinate = photo.row.coordinate else { continue }
            let point = mapPoint(coordinate)
            var nearest: (index: Int, distance: Double)?
            for (index, pin) in pins.enumerated() {
                let dx = horizontalDistance(pin.point, point)
                let dy = abs(pin.point.y - point.y)
                guard dx < width, dy < height else { continue }
                let distance = dx * dx + dy * dy
                if nearest.map({ distance < $0.distance }) ?? true { nearest = (index, distance) }
            }
            if let nearest {
                pins[nearest.index].photos.append(photo)
            } else {
                pins.append((point, coordinate, [photo]))
            }
        }
        return pins.map { PhotoCluster(photos: $0.photos, coordinate: $0.coordinate) }
    }

    /// 핀 탭 동작. 한 장이면 사진 상세, 묶음이면 확대, 끝까지 확대해도 (또는 지금 이미 그만큼 확대돼 있어) 나뉘지 않으면
    /// 그 묶음만 넘겨 보는 사진 상세.
    ///
    /// - Parameters:
    ///   - cluster: 탭한 핀.
    ///   - scale: 지금 축척 (화면 1pt 당 `MKMapPoint`).
    ///   - viewSize: 지도 화면 크기 (pt).
    /// - Returns: 할 일.
    static func tapAction(for cluster: PhotoCluster, scale: Double, viewSize: CGSize) -> PhotoClusterTap {
        guard cluster.photos.count > 1 else { return .open(photoID: cluster.cover.id, scope: nil) }
        let limit = minScale(at: cluster.coordinate)
        let open = PhotoClusterTap.open(photoID: cluster.cover.id, scope: cluster.photos.map(\.id))
        guard clusters(cluster.photos, scale: limit).count > 1 else { return open }
        let rect = fittedRect(cluster.photos, viewSize: viewSize, minScale: limit)
        // 지도가 더 확대되지 않는 곳에서 같은 탭이 헛돌지 않게, 지금보다 뚜렷이 가까워질 때만 확대한다.
        guard rect.width / viewSize.width < scale * 0.9 else { return open }
        return .zoom(rect)
    }

    /// 처음 보여줄 영역 — 위치 있는 사진이 모두 들어오게. 대륙을 넘나들어 가장 멀리서도 한 화면에 안 들어오면,
    /// 최근 사진부터 들어가는 데까지만 담는다 (핀 없는 바다 한가운데에서 시작하지 않게).
    ///
    /// - Parameters:
    ///   - photos: 사진.
    ///   - viewSize: 지도 화면 크기 (pt).
    /// - Returns: 영역. 위치 있는 사진이 없으면 nil.
    static func initialRect(_ photos: [PhotoItem], viewSize: CGSize) -> MKMapRect? {
        guard let first = photos.lazy.compactMap(\.row.coordinate).first, viewSize.width > 0 else { return nil }
        let minScale = minInitialSpan * MKMapPointsPerMeterAtLatitude(first.latitude) / viewSize.width
        // 지도는 세계 전체 높이보다 더 멀리 축소되지 않는다.
        let maxScale = MKMapSize.world.height / viewSize.height
        var included: [PhotoItem] = []
        var rect: MKMapRect?
        for photo in photos where photo.row.coordinate != nil {
            let next = fittedRect(included + [photo], viewSize: viewSize, minScale: minScale)
            guard next.width / viewSize.width <= maxScale else { continue }
            included.append(photo)
            rect = next
        }
        return rect
    }

    /// 더 확대하지 않는 축척.
    ///
    /// - Parameter coordinate: 기준 위치 (위도에 따라 1m 의 `MKMapPoint` 길이가 다르다).
    /// - Returns: 화면 1pt 당 `MKMapPoint`.
    static func minScale(at coordinate: PhotoCoordinate) -> Double {
        minMetersPerPoint * MKMapPointsPerMeterAtLatitude(coordinate.latitude)
    }

    /// 사진이 모두 여백 안쪽에 들어오는, 화면과 같은 비율의 영역.
    private static func fittedRect(_ photos: [PhotoItem], viewSize: CGSize, minScale: Double) -> MKMapRect {
        let bounds = photos.compactMap(\.row.coordinate).reduce(MKMapRect.null) {
            $0.union(MKMapRect(origin: mapPoint($1), size: MKMapSize(width: 0, height: 0)))
        }
        let usableWidth = max(viewSize.width - fitPadding.width * 2, 1)
        let usableHeight = max(viewSize.height - fitPadding.height * 2, 1)
        let scale = max(bounds.width / usableWidth, bounds.height / usableHeight, minScale)
        let size = MKMapSize(width: viewSize.width * scale, height: viewSize.height * scale)
        return MKMapRect(
            origin: MKMapPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2),
            size: size
        )
    }

    private static func mapPoint(_ coordinate: PhotoCoordinate) -> MKMapPoint {
        MKMapPoint(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    /// 날짜 변경선 양쪽의 가까운 두 점도 가깝게 재는 가로 거리.
    private static func horizontalDistance(_ a: MKMapPoint, _ b: MKMapPoint) -> Double {
        let distance = abs(a.x - b.x)
        return min(distance, MKMapSize.world.width - distance)
    }
}

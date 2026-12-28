import Foundation
import MapKit
import Testing
@testable import Linker

/// 사진 지도 (#613) — row 디코딩 · 날짜 표기 · 핀 묶기 · 탭 동작.
struct PhotoMapTests {

    private let viewSize = CGSize(width: 402, height: 874)

    private func item(
        _ latitude: Double?,
        _ longitude: Double?,
        takenAt: String? = nil,
        offset: Int? = nil
    ) -> PhotoItem {
        let row = CouplePhoto(
            id: UUID(), coupleID: UUID(), uploadedBy: UUID(), takenOn: "2026-10-24",
            storagePath: "a.jpg", thumbPath: "a_thumb.jpg", createdAt: "2026-10-25T00:00:00+00:00",
            latitude: latitude, longitude: longitude, takenAt: takenAt, takenAtOffsetMinutes: offset
        )
        return PhotoItem(row: row, myUserID: nil, partnerNickname: nil)
    }

    /// 화면 1pt = `metersPerPoint` m 인 축척 (서울 위도).
    private func scale(_ metersPerPoint: Double) -> Double {
        metersPerPoint * MKMapPointsPerMeterAtLatitude(37.54)
    }

    private func mapPoint(_ coordinate: PhotoCoordinate) -> MKMapPoint {
        MKMapPoint(CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude))
    }

    // MARK: - row

    /// 마이그레이션 적용 전 서버 응답 (새 컬럼 없음) 도 디코딩된다.
    @Test func decodesRowWithoutNewColumns() throws {
        let json = """
        {"id":"\(UUID())","couple_id":"\(UUID())","uploaded_by":"\(UUID())","taken_on":"2026-11-03",
         "storage_path":"a.jpg","thumb_path":"b.jpg","created_at":"2026-11-03T00:00:00+00:00"}
        """
        let row = try JSONDecoder().decode(CouplePhoto.self, from: Data(json.utf8))
        #expect(row.coordinate == nil)
        #expect(row.takenAt == nil)
    }

    @Test func detailDateShowsWallClockTimeOnlyWhenTaken() {
        let taken = item(nil, nil, takenAt: "2026-10-25T01:10:00+00:00", offset: -240)
        #expect(PhotoDate.displayWithTime(taken) == "2026. 10. 24. 오후 9:10")
        #expect(PhotoDate.displayWithTime(item(nil, nil)) == "2026. 10. 24.")
    }

    // MARK: - 묶기

    @Test func groupsOverlappingPinsAndSplitsWhenCloser() {
        let forest = item(37.5444, 127.0374)
        let seongsu = item(37.5446, 127.0559)  // 서울숲에서 약 1.6km
        let newYork = item(40.7580, -73.9855)
        let photos = [forest, seongsu, newYork, item(nil, nil)]

        let far = PhotoMapClustering.clusters(photos, scale: scale(100))
        #expect(far.map(\.photos.count) == [2, 1])
        #expect(far.first?.cover == forest)
        #expect(far.first?.coordinate == forest.row.coordinate)

        #expect(PhotoMapClustering.clusters(photos, scale: scale(5)).count == 3)
    }

    @Test func pinsNeverOverlap() {
        let photos: [PhotoItem] = (0..<200).map { index in
            let latitude = 37.5 + Double(index * 37 % 200) * 0.0004
            let longitude = 127 + Double(index * 61 % 200) * 0.0005
            return item(latitude, longitude)
        }
        let scale = scale(20)
        let clusters = PhotoMapClustering.clusters(photos, scale: scale)
        #expect(clusters.reduce(0) { $0 + $1.photos.count } == 200)
        let points = clusters.map { mapPoint($0.coordinate) }
        let width = PhotoMapClustering.pinSize.width * scale
        let height = PhotoMapClustering.pinSize.height * scale
        for i in points.indices {
            for j in points.indices where j > i {
                let apart = abs(points[i].x - points[j].x) >= width || abs(points[i].y - points[j].y) >= height
                #expect(apart)
            }
        }
    }

    @Test func groupsAcrossDateLine() {
        #expect(PhotoMapClustering.clusters([item(10, 179.9999), item(10, -179.9999)], scale: scale(10)).count == 1)
    }

    // MARK: - 탭

    @Test func singlePinOpensWholeAlbum() throws {
        let photo = item(37.5444, 127.0374)
        let cluster = try #require(PhotoMapClustering.clusters([photo], scale: scale(10)).first)
        #expect(PhotoMapClustering.tapAction(for: cluster, scale: scale(10), viewSize: viewSize) == .open(photoID: photo.id, scope: nil))
    }

    /// 묶음을 탭해 확대한 축척에서는 반드시 두 개 이상으로 나뉜다.
    @Test(arguments: [(0.0, 0.0185), (0.02, 0.0), (0.0003, 0.0002), (0.0, 0.0004)])
    func zoomSplitsCluster(offset: (Double, Double)) throws {
        let photos = [item(37.5444, 127.0374), item(37.5444 + offset.0, 127.0374 + offset.1)]
        let cluster = try #require(PhotoMapClustering.clusters(photos, scale: scale(500)).first)
        guard case let .zoom(rect) = PhotoMapClustering.tapAction(for: cluster, scale: scale(500), viewSize: viewSize) else {
            Issue.record("확대해야 한다")
            return
        }
        #expect(PhotoMapClustering.clusters(photos, scale: rect.width / viewSize.width).count == 2)
    }

    @Test func samePlaceOpensOnlyThoseInViewer() throws {
        let photos = [item(37.5444, 127.0374), item(37.5444, 127.0374), item(37.54442, 127.03742)]
        let cluster = try #require(PhotoMapClustering.clusters(photos, scale: scale(500)).first)
        #expect(PhotoMapClustering.tapAction(for: cluster, scale: scale(500), viewSize: viewSize)
            == .open(photoID: photos[0].id, scope: photos.map(\.id)))
    }

    /// 지도가 더 확대되지 않아 축척이 그대로면 헛돌지 않고 사진을 연다.
    @Test func opensWhenAlreadyZoomedIn() throws {
        let photos = [item(37.5444, 127.0374), item(37.5444, 127.0378)]
        let cluster = PhotoCluster(photos: photos, coordinate: try #require(photos[0].row.coordinate))
        #expect(PhotoMapClustering.tapAction(for: cluster, scale: scale(0.25), viewSize: viewSize)
            == .open(photoID: photos[0].id, scope: photos.map(\.id)))
    }

    @Test func initialRectContainsAllPhotos() throws {
        let photos = [item(37.5444, 127.0374), item(35.1587, 129.1604)]
        let rect = try #require(PhotoMapClustering.initialRect(photos, viewSize: viewSize))
        for photo in photos {
            let coordinate = try #require(photo.row.coordinate)
            #expect(rect.contains(mapPoint(coordinate)))
        }

        // 서울 · 뉴욕은 한 화면에 안 들어온다 → 최근 사진 (서울) 쪽만.
        let newYork = PhotoCoordinate(latitude: 40.758, longitude: -73.9855)!
        let world = try #require(PhotoMapClustering.initialRect([photos[0], item(40.758, -73.9855), photos[1]], viewSize: viewSize))
        #expect(world.contains(mapPoint(try #require(photos[0].row.coordinate))))
        #expect(world.contains(mapPoint(try #require(photos[1].row.coordinate))))
        #expect(!world.contains(mapPoint(newYork)))
        #expect(PhotoMapClustering.initialRect([item(nil, nil)], viewSize: viewSize) == nil)
    }
}

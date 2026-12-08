import CoreGraphics
import Testing
import UIKit
@testable import Linker

/// 사진 상세 확대 계산 (#533).
struct PhotoZoomTests {

    @Test func scaleIsClampedBetweenOneAndFour() {
        #expect(PhotoZoom.clampedScale(0.5) == 1)
        #expect(PhotoZoom.clampedScale(2) == 2)
        #expect(PhotoZoom.clampedScale(9) == 4)
    }

    @Test func zoomedOnlyAboveOne() {
        #expect(!PhotoZoom.isZoomed(1))
        #expect(!PhotoZoom.isZoomed(1.005))
        #expect(PhotoZoom.isZoomed(2.5))
    }

    @Test func fittedSizeKeepsAspectRatio() {
        // 가로 사진 → 폭에 맞춤
        #expect(PhotoZoom.fittedSize(image: CGSize(width: 2000, height: 1000), in: CGSize(width: 400, height: 600))
                == CGSize(width: 400, height: 200))
        // 세로 사진 → 높이에 맞춤
        #expect(PhotoZoom.fittedSize(image: CGSize(width: 1000, height: 3000), in: CGSize(width: 400, height: 600))
                == CGSize(width: 200, height: 600))
    }

    @Test func fittedSizeIsZeroForEmptyInput() {
        #expect(PhotoZoom.fittedSize(image: .zero, in: CGSize(width: 400, height: 600)) == .zero)
        #expect(PhotoZoom.fittedSize(image: CGSize(width: 10, height: 10), in: .zero) == .zero)
    }

    @Test func centeringInsetCentersSmallerAxisOnly() {
        let inset = PhotoZoom.centeringInset(content: CGSize(width: 400, height: 200), bounds: CGSize(width: 400, height: 600))
        #expect(inset == UIEdgeInsets(top: 200, left: 0, bottom: 200, right: 0))
        // 확대돼 두 축 모두 화면보다 크면 여백 없음
        let zoomed = PhotoZoom.centeringInset(content: CGSize(width: 1000, height: 800), bounds: CGSize(width: 400, height: 600))
        #expect(zoomed == .zero)
    }

    @Test func zoomRectIsCenteredOnTapPoint() {
        let rect = PhotoZoom.zoomRect(
            scale: 2, center: CGPoint(x: 200, y: 300),
            content: CGSize(width: 400, height: 600), bounds: CGSize(width: 400, height: 600)
        )
        #expect(rect == CGRect(x: 100, y: 150, width: 200, height: 300))
    }

    @Test func zoomRectIsClampedInsideImageNearEdges() {
        let content = CGSize(width: 400, height: 600)
        let bounds = CGSize(width: 400, height: 600)
        let topLeft = PhotoZoom.zoomRect(scale: 2, center: CGPoint(x: 10, y: 10), content: content, bounds: bounds)
        #expect(topLeft.origin == .zero)
        let bottomRight = PhotoZoom.zoomRect(scale: 2, center: CGPoint(x: 395, y: 595), content: content, bounds: bounds)
        #expect(bottomRight.maxX == 400)
        #expect(bottomRight.maxY == 600)
    }

    @Test func zoomRectCentersAxisSmallerThanVisibleArea() {
        // 가로 사진 (400x200) 을 400x600 화면에서 2배 → 보이는 높이 300 > 이미지 높이 200 이라 세로는 가운데.
        let rect = PhotoZoom.zoomRect(
            scale: 2, center: CGPoint(x: 50, y: 20),
            content: CGSize(width: 400, height: 200), bounds: CGSize(width: 400, height: 600)
        )
        #expect(rect.origin.x == 0)
        #expect(rect.midY == 100)
    }

    @Test func zoomRectClampsScaleToMaximum() {
        let rect = PhotoZoom.zoomRect(
            scale: 10, center: CGPoint(x: 200, y: 300),
            content: CGSize(width: 400, height: 600), bounds: CGSize(width: 400, height: 600)
        )
        #expect(rect.size == CGSize(width: 100, height: 150))
    }
}

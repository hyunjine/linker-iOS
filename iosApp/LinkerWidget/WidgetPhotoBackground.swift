import SwiftUI
import UIKit
import WidgetKit

/// 위젯 사진 (#339). 앱이 App Group `widget-photos/` 에 내려 둔 사진을 꽉 채워 그린다.
/// 「우리 사진」 위젯 (#561) 이 글자 없이 사진만 보여주므로 어두운 scrim 은 깔지 않는다.
///
/// 파일은 앱이 긴 변 1000px 로 줄여 둔 JPEG 라 위젯 extension 메모리 한도 안에서 디코딩된다.
struct WidgetPhotoBackground: View {
    /// manifest 의 파일 이름.
    let fileName: String

    var body: some View {
        ZStack {
            LinkerColor.widgetPhotoPlaceholder
            if let image = Self.load(fileName) {
                Color.clear.overlay {
                    Image(uiImage: image)
                        .resizable()
                        // 틴트 · 클리어 모드로 그려질 때도 사진이 색 덩어리로 칠해지지 않게 (#339).
                        .widgetAccentedRenderingMode(.desaturated)
                        .scaledToFill()
                }
                .clipped()
            }
            // 안쪽 테두리 하이라이트 (#529) — 사진 가장자리를 위젯 모서리에 맞춰 정리.
            ContainerRelativeShape()
                .strokeBorder(
                    LinearGradient(
                        colors: [LinkerColor.widgetPhotoEdgeHighlight, LinkerColor.widgetPhotoEdgeFade],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }

    /// App Group 의 사진 파일을 읽는다. 없거나 디코딩에 실패하면 nil (placeholder 만 보인다).
    ///
    /// - Parameter fileName: manifest 의 파일 이름.
    /// - Returns: 이미지.
    static func load(_ fileName: String) -> UIImage? {
        guard let url = WidgetPhotoPool.fileURL(fileName) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

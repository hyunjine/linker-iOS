import SwiftUI
import UIKit
import WidgetKit

/// 디데이 홈 위젯 사진 배경 (#339). 앱이 App Group `widget-photos/` 에 내려 둔 사진을 꽉 채워 그리고,
/// 위에 어두운 그라디언트 scrim 을 깔아 흰 글자가 읽히게 한다. ``View/widgetGlassStyle(photoFileName:)`` 가 글래스 대신 깐다.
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
            LinkerColor.widgetPhotoScrim
            // 글래스 배경과 같은 안쪽 테두리 하이라이트 (#529) — 다른 위젯과 나란히 놓여도 톤이 맞게.
            ContainerRelativeShape()
                .strokeBorder(
                    LinearGradient(
                        colors: [LinkerColor.widgetGlassEdgeHighlight, LinkerColor.widgetGlassEdgeFade],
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

import SwiftUI
import UIKit
import WidgetKit

/// 디데이 홈 위젯 사진 배경 (#339). 앱이 App Group `widget-photos/` 에 내려 둔 사진을 꽉 채워 그리고,
/// 위에 어두운 그라디언트 scrim 을 깐다. 디데이 위젯은 #556 부터 흰 글래스를 쓰므로 지금은 쓰는 곳이 없다 —
/// 사진 전용 위젯 (후속 이슈) 에서 재사용할 예정.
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

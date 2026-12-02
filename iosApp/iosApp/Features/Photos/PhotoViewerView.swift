import SwiftUI

/// 사진 전체 보기. id 로 row · signed URL 을 다시 조회한다. #453 에서 구현한다.
struct PhotoViewerView: View {
    /// 볼 사진 id.
    var photoID: UUID

    var body: some View {
        PlaceholderScreen(title: "사진", issue: 453, detail: photoID.uuidString)
    }
}

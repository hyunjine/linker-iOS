import Foundation
import Supabase

/// `avatars` Storage 버킷 업로드. Kotlin `AvatarsRepository.kt` 이식.
///
/// RLS 로 `{auth.uid()}/*` 경로만 쓸 수 있어 `{uid}/{timestamp}.jpg` 로 저장한다. 파일명에 timestamp 를 넣어
/// 저장할 때마다 새 URL 이 발급되므로, 이미지 캐시가 예전 사진을 계속 보여주는 문제가 없다. public 버킷이라 반환 URL 로 바로 접근한다.
struct AvatarsRepository: Sendable {

    private static let bucket = "avatars"

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// JPEG 바이트를 업로드하고 public URL 을 돌려준다. 인코딩 (다운스케일 + JPEG) 은 호출부 몫 (`AvatarImageEncoder`).
    ///
    /// - Parameter jpeg: 업로드할 JPEG 데이터.
    /// - Returns: 업로드한 파일의 public URL 문자열.
    func uploadJPEG(_ jpeg: Data) async throws -> String {
        guard let uid = client.auth.currentUser?.id else { throw AuthError.sessionMissing }
        let timestamp = Int64(Date().timeIntervalSince1970 * 1_000)
        // Storage RLS 는 폴더명을 auth.uid()::text (소문자) 와 비교한다. UUID.uuidString 은 대문자라 소문자로 맞춘다.
        let path = "\(uid.uuidString.lowercased())/\(timestamp).jpg"
        let bucket = client.storage.from(Self.bucket)
        try await bucket.upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg", upsert: false))
        return try bucket.getPublicURL(path: path).absoluteString
    }
}

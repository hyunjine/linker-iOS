import Foundation
import Supabase

/// `public.notifications` 조회 (#303 알림 내역). Kotlin `NotificationsRepository.kt` 이식.
///
/// 쓰기는 푸시를 보내는 edge function (service role) 만 하고, 앱은 본인 row 만 읽는다.
struct NotificationsRepository: Sendable {

    /// 한 번에 가져오는 최대 개수. 30일치가 이보다 많으면 오래된 쪽은 생략.
    static let maxRows = 300

    private let client: SupabaseClient

    /// - Parameter client: 사용할 Supabase 클라이언트. 기본은 앱 공유 클라이언트.
    init(client: SupabaseClient = SupabaseProvider.client) {
        self.client = client
    }

    /// `since` 이후 받은 내 알림을 최신순으로. 로그인 전이면 빈 배열.
    ///
    /// - Parameter since: 조회 시작 시각 (보관 기간 30일 경계).
    /// - Returns: 최신순 알림 row (최대 ``maxRows`` 건).
    func listSince(_ since: Date) async throws -> [NotificationRecord] {
        guard let uid = client.auth.currentUser?.id else { return [] }
        return try await client.from("notifications")
            .select("id, kind, title, body, created_at")
            .eq("user_id", value: uid)
            .gte("created_at", value: since.ISO8601Format())
            .order("created_at", ascending: false)
            .limit(Self.maxRows)
            .execute()
            .value
    }
}

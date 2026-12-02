import Foundation
import Supabase

/// 앱 전체가 공유하는 Supabase 클라이언트. 첫 접근 시 한 번 만들어진다.
///
/// - Auth 세션은 supabase-swift 기본 저장소 (Keychain) 에 저장 · 복원된다.
/// - 자동 토큰 갱신은 라이브러리가 앱 활성 · 비활성 알림에 맞춰 켜고 끈다. 포그라운드 복귀 시 세션 검사는
///   `SessionManager` 가 추가로 한다 (#437).
/// - `emitLocalSessionAsInitialSession = true`: 저장된 세션을 만료 여부와 관계없이 첫 이벤트로 바로 내보낸다.
///   만료 토큰 처리는 `SessionManager` (awaitUsableSession · checkHealth) 가 맡는다 — 1.x 의 supabase-kt 동작과 같다.
///
/// Repository 는 이 값을 직접 참조하지 말고 `init(client:)` 기본 인자로만 받는다 (테스트 · 프리뷰 주입용).
enum SupabaseProvider {

    /// 공유 클라이언트. Auth · Postgrest · Realtime · Storage 를 모두 포함한다.
    static let client = SupabaseClient(
        supabaseURL: AppConfig.supabaseURL,
        supabaseKey: AppConfig.supabasePublishableKey,
        options: SupabaseClientOptions(
            auth: SupabaseClientOptions.AuthOptions(emitLocalSessionAsInitialSession: true)
        )
    )
}

import Foundation

/// 한 화면에서 바꾼 데이터를 다른 화면 (메인 · 드로어) 이 다시 조회하도록 알리는 앱 내부 신호.
/// Kotlin `App.kt` 의 `profileRefreshTick` · `coupleRefreshTick` 대응 (#449).
///
/// 보내는 쪽: `NotificationCenter.default.post(name: .linkerProfileDidChange, object: nil)`.
/// 받는 쪽: `.onReceive(NotificationCenter.default.publisher(for: .linkerProfileDidChange)) { _ in ... }`.
extension Notification.Name {
    /// 내 프로필 (닉네임 · 생일 · 사진 · 캘린더 색) 저장 성공.
    static let linkerProfileDidChange = Notification.Name("linker.profileDidChange")

    /// 커플 상태가 바뀌었을 수 있음 — 초대코드 화면 진입 (커플 자동 생성) · 코드로 합류 · 연결 해제 · 공동 색 변경.
    static let linkerCoupleDidChange = Notification.Name("linker.coupleDidChange")
}

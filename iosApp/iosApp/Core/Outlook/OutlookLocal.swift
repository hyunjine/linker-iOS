import Foundation

/// Outlook 연동 (#242) 의 기기별 설정. MSAL 계정이 기기마다 따로 저장되므로 같이 로컬에 둔다.
///
/// 팀 캘린더 (TeamAIVN) 에는 팀원 전체의 `재택(이름) …` 이 섞여 있어, 제목 괄호 안 이름이
/// ``teamName`` 과 같은 일정만 내 재택으로 미러링한다. Kotlin `OutlookLocal.kt` 이식.
///
/// 1.x Kotlin `LocalStorage` (iOS 는 `NSUserDefaults.standardUserDefaults`) 와 같은 키를 써서
/// 업데이트해도 설정한 이름이 그대로 이어진다.
enum OutlookLocal {
    private static let teamNameKey = "outlook.teamName"

    /// 팀 캘린더에 쓰는 내 이름 (예: `양현진`). 미설정이면 nil — 동기화하지 않는다.
    /// 저장 시 앞뒤 공백을 자르고, nil · 빈 값이면 미설정으로 되돌린다.
    static var teamName: String? {
        get {
            let value = UserDefaults.standard.string(forKey: teamNameKey) ?? ""
            return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : value
        }
        set {
            UserDefaults.standard.set(newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", forKey: teamNameKey)
        }
    }
}

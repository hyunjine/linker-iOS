import SwiftUI

/// 더보기 "캘린더 연동" 섹션 — Outlook 재택 연동 (#242) 자리.
///
/// TODO(#455): 이 파일의 본문을 실제 Outlook 연동으로 바꾼다. 더보기 화면 (`MoreView`) 은 이 뷰만 배치하므로
/// 다른 파일은 고칠 필요가 없다. Kotlin 기준 (`MoreScreen.OutlookCard` · `OutlookNameSheet` · `App.kt` 의 `onOutlook*`):
/// - 미연결: "Outlook 캘린더" 행 + 파란 "연결" → MSAL 로그인 → 첫 동기화. 진행 중엔 값 자리 `…` + 탭 막음.
/// - 연결됨: 계정 이메일 행 · "팀 캘린더 이름" 행 (탭 → `OutlookNameSheet`, 미설정이면 파란 "입력") ·
///   빨간 "연결 해제" 행 (확인 알림 "Outlook 연결을 해제할까요?" 후 해제).
/// - 연결 직후 팀 이름이 없으면 이름 시트를 바로 띄운다.
/// - 카드 아래 안내: 오류 문구 (빨강) > 이름 미설정 안내 > 기본 안내.
/// 카드 · 행 조각은 `MoreComponents.swift` (``MoreCard`` · ``MoreRow`` · ``MoreHint`` 등) 를 그대로 쓰면 된다.
struct MoreOutlookSection: View {
    var body: some View {
        MoreSection("캘린더 연동") {
            MoreCard {
                MoreRow("Outlook 캘린더") {
                    MoreValueText(text: "준비 중")
                }
            }
            MoreHint(text: "TeamAIVN 캘린더에서 내 재택 일정을 가져와 함께 보여줘요.")
        }
    }
}

<div align="center">

<img src="./docs/images/icon.png" width="96" alt="Linker 앱 아이콘" />

# Linker

**둘의 일정과 추억을 한곳에 모으는 커플 캘린더**

iOS 26+ · SwiftUI · Supabase

</div>

## 왜 만들었나요?

연인과 약속을 잡으려면 매번 "그날 뭐 해?"부터 묻게 됩니다. 일정은 각자의 캘린더에, 기념일은 디데이 앱에, 사진은 채팅방에 흩어져 있기 때문입니다.

Linker는 **내 일정, 상대방 일정, 함께하는 일정을 한 달력에서** 보고, 기념일과 사진까지 **둘만의 공간**에서 관리하려고 만든 앱입니다.

## 주요 기능

<table>
  <tr>
    <td align="center"><img src="./docs/images/calendar.jpg" width="240" alt="나, 상대방, 우리 일정이 색으로 구분된 월간 캘린더" /></td>
    <td align="center"><img src="./docs/images/timeline.jpg" width="240" alt="하루 일정을 시간축에 보여 주는 타임라인" /></td>
    <td align="center"><img src="./docs/images/dday.jpg" width="240" alt="함께한 날과 다음 기념일을 보여 주는 디데이" /></td>
  </tr>
  <tr>
    <td align="center"><b>공유 캘린더</b><br />나 · 상대방 · 우리 일정을 색으로 구분</td>
    <td align="center"><b>하루 타임라인</b><br />서로 비는 시간을 한눈에</td>
    <td align="center"><b>디데이</b><br />함께한 날과 다가오는 기념일</td>
  </tr>
</table>

<table>
  <tr>
    <td align="center"><img src="./docs/images/photos.jpg" width="240" alt="월별로 모아 보는 사진첩" /></td>
    <td align="center"><img src="./docs/images/map.jpg" width="240" alt="사진을 찍은 장소에 표시한 지도" /></td>
  </tr>
  <tr>
    <td align="center"><b>사진첩</b><br />둘만 보는 사진을 날짜별로</td>
    <td align="center"><b>사진 지도</b><br />함께 다녀온 곳을 지도에서</td>
  </tr>
</table>

- **알림**: 상대방이 일정이나 사진을 추가하면 푸시로 알려 줍니다.
- **위젯**: 달력, 오늘 일정, 디데이, 사진을 홈 화면에서 봅니다.
- **외부 연동**: 에브리타임 시간표와 Outlook 재택 일정을 가져옵니다.

<sub>스크린샷의 이름, 일정, 사진은 모두 예시입니다.</sub>

## 개발

`iosApp/iosApp.xcodeproj`를 Xcode로 열고 `iosApp` 스킴을 실행합니다. 의존성은 Swift Package Manager가 받아 옵니다.

| 경로 | 내용 |
| --- | --- |
| [`iosApp/`](./iosApp) | iOS 앱, 위젯, 테스트 |
| [`supabase/`](./supabase) | DB 마이그레이션, Edge Functions |
| [`docs/`](./docs) | [앱 구조](./docs/ios-architecture.md), [릴리즈 방법](./docs/release.md) 등 |

설정값은 `iosApp/Configuration/Config.xcconfig`에 있고, 로컬에서만 바꿀 값은 `Local.xcconfig`로 덮어씁니다. 관리자 페이지는 [linker-admin](https://github.com/hyunjine/linker-admin) 레포에 있습니다.

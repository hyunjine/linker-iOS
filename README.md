# Linker

커플 일정 · 기념일 공유 iOS 앱. 2.0.0 부터 SwiftUI 네이티브 앱이다 (#443).

## 구성

| 경로 | 내용 |
| --- | --- |
| [`iosApp/`](./iosApp) | Xcode 프로젝트 — 앱 (`iosApp`) · 위젯 extension (`LinkerWidget`) · 테스트 (`iosAppTests`) |
| [`supabase/`](./supabase) | Supabase 마이그레이션 · Edge Functions |
| [`docs/`](./docs) | 설계 · 운영 문서 (앱 구조: [`docs/ios-architecture.md`](./docs/ios-architecture.md), 릴리즈: [`docs/release.md`](./docs/release.md)) |
| [`scripts/`](./scripts) | 개발 브랜치 생성 등 저장소 스크립트 |

관리자 페이지는 별도 레포 [`hyunjine/linker-admin`](https://github.com/hyunjine/linker-admin) 에 있다 (#445).

## 실행

`iosApp/iosApp.xcodeproj` 를 Xcode 로 열고 `iosApp` 스킴을 실행한다. 의존성은 Swift Package Manager 로 받는다.
설정값 (Supabase host · key 등) 은 `iosApp/Configuration/Config.xcconfig` 에 있고, 로컬에서만 바꿀 값은 gitignore 된 `iosApp/Configuration/Local.xcconfig` 로 덮어쓴다.

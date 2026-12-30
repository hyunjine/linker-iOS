# 릴리즈 가이드

Linker 의 브랜치 · 버전 · 릴리즈 흐름 (#433). `scripts/create-dev-branch.sh` · `iosApp/ci_scripts/ci_post_clone.sh` ·
`scripts/release-notes.sh` · `.github/workflows/release.yml` · `release-check.yml` · `.github/release.yml` ·
`Config.xcconfig` 의 버전 값을 고치기 전에 읽는다.

## 한눈에 보기

| 단계 | 트리거 | 하는 일 | 사람이 할 일 |
|---|---|---|---|
| 버전 시작 | Admin 이 `scripts/create-dev-branch.sh X.Y.Z` | `release` 에서 `develop/vX.Y.Z` 생성 · `MARKETING_VERSION=X.Y.Z` 커밋 · default branch 변경 | 새 base 브랜치 알리기 |
| 개발 | 작업 브랜치 → `develop/vX.Y.Z` PR | 함수 배포 · DB 마이그레이션 (`production` 승인) · 관리자 웹 배포 | 리뷰 · 머지 · 승인 |
| 승격 PR | `develop/vX.Y.Z → release` PR 열기 | Release Check 가 버전 · 브랜치 이름 일치, 태그 미존재, PR 본문 (릴리즈 노트) 확인 | PR 본문에 사용자용 릴리즈 노트 작성 ([릴리즈 노트](#릴리즈-노트)) |
| 릴리즈 | 승격 PR 머지 | Release Automation 이 태그 · GitHub Release `vX.Y.Z` (PR 본문 + 자동 개발자 노트) 생성, Xcode Cloud 가 archive → TestFlight | TestFlight 처리 완료 · 배포 알림 확인 |

## 브랜치

- 장기 브랜치: `release` (TestFlight 에 나간 코드) ← `develop/vX.Y.Z` (그 버전의 개발 통합).
  TestFlight 내부 배포만 하므로 QA 용 중간 브랜치는 두지 않는다.
- 새 `develop/vX.Y.Z` 는 `release` 에서 갈라진다. 이전 개발 브랜치에 릴리즈 뒤 머지된 커밋은 새 브랜치에
  안 들어간다 — 스크립트가 개수 · 목록을 보여 주고 진행할지 묻는다. 가져가려면 `--source <이전 개발 브랜치>`.
- 레포 default branch 는 항상 지금 개발 중인 `develop/vX.Y.Z` 다. PR 의 기본 base 가 된다.
- 이전 개발 브랜치는 승격 · 마무리가 끝나면 지운다.

## 버전

| 값 | 어디에 | 누가 정하나 |
|---|---|---|
| 버전 이름 `X.Y.Z` | `iosApp/Configuration/Config.xcconfig` 의 `MARKETING_VERSION` (앱 · 위젯 · 앱 내 표시 공통) | `develop/vX.Y.Z` 를 만들 때 `scripts/create-dev-branch.sh`. 손으로 바꾸면 승격 PR 의 Release Check 가 브랜치 이름과 비교해 막는다 |
| iOS 빌드 번호 | Xcode Cloud `CI_BUILD_NUMBER` | Xcode Cloud. `iosApp/ci_scripts/ci_post_clone.sh` 가 archive 전에 `CURRENT_PROJECT_VERSION` 을 덮어쓴다 |
| 로컬 빌드 번호 | `Config.xcconfig` 의 `CURRENT_PROJECT_VERSION=1` | 고정. 올리지 않는다 |

- 릴리즈마다 올리던 버전 bump PR 은 없다. CI 는 브랜치에 커밋하지 않는다.
- 같은 버전을 다시 내보낼 때 (archive 실패 재시도 · 수정 후 재승격) 도 번호를 손댈 필요가 없다 —
  Xcode Cloud 빌드마다 번호가 늘어난다. `vX.Y.Z` 태그가 이미 있으면 Release Automation 은 건너뛴다.
- Xcode Cloud 빌드 번호가 기존 TestFlight 빌드보다 작아지면 (워크플로를 새로 만든 경우 등) 업로드가 거절된다.
  App Store Connect → Xcode Cloud → 설정 → Build Number 에서 다음 빌드 번호를 올린다.

## 릴리즈 노트

`CHANGELOG.md` · Release Drafter 는 쓰지 않는다 (#586). 사용자용 릴리즈 노트는 **승격 PR 본문**에 쓴다.

### 승격 PR 쓰기

- 제목: `[Release] vX.Y.Z`. base `release`, head `develop/vX.Y.Z`.
- 본문 = 사용자용 릴리즈 노트 그대로. PR 템플릿 문구는 지우고 아래 형식으로 쓴다. 쉬운 한국어로, 사용자가 느끼는 변화만.

  ```markdown
  ### 신규 기능
  - **사진 전체화면** — 사진을 누르면 전체화면으로 크게 볼 수 있어요.

  ### 개선
  - 할 일 알림을 토글 하나로 켜고 끌 수 있어요.

  ### 버그 수정
  - 다크 모드에서 위젯 글자가 잘 안 보이던 문제 해결.
  ```

- 쓸 거리는 이전 태그 이후 머지된 PR 에서 고른다.

  ```sh
  gh pr list --base develop/vX.Y.Z --state merged --limit 100   # 이번 버전 개발 브랜치로 머지된 PR
  git log --oneline vA.B.C..origin/develop/vX.Y.Z              # 이전 태그 이후 커밋
  ```

- 미리 보기 · 검사: `gh pr view <N> --json body --jq .body | scripts/release-notes.sh`.
  Release Check 의 Summary 에도 미리 보기가 나온다. 본문을 고치면 (`edited`) Release Check 가 다시 돈다.

### 규칙 (`scripts/release-notes.sh`)

- HTML 주석 (`<!-- … -->`) 과 `🤖 Generated with …` 줄은 지우고 올린다 — 메모는 주석으로 남겨도 된다.
- `- ` 목록 항목이 하나는 있어야 한다.
- **`## [` 로 시작하는 줄은 쓸 수 없다.** 앱의 릴리즈 노트 화면은 GitHub Release 본문을 첫 `## [` 줄 앞까지만
  보여 준다 (`iosApp/iosApp/Features/ReleaseNotes/ReleaseNotesModel.swift` 의 `userSection`). 섹션 제목은 `###` 로 쓴다.
- PR 템플릿 문구 (`🔗 연결된 이슈` · `주요 작업사항`) 가 남아 있으면 거부한다.

### 게시되는 본문

승격 PR 이 머지되면 Release Automation (`release.yml`) 이 그 PR 을 찾아 GitHub Release `vX.Y.Z` 를 만든다.

```markdown
<승격 PR 본문 — 사용자 노트>

## [X.Y.Z · 개발자 노트]

<GitHub 자동 생성 노트 — 이전 게시 릴리즈 이후 머지된 PR, .github/release.yml 의 라벨별 분류>
```

- 개발자 노트는 자동이라 따로 쓰지 않는다. PR 라벨 (💻 Feat · 🛠️ Fix · 🔥 Bug · 🪄 Refactor · ⚙️ Setting) 로 묶인다.
- 개발자 노트 헤더는 정확히 `## [X.Y.Z · 개발자 노트]` 다 — 앱이 여기서 자르므로 바꾸지 않는다.
- 앱의 릴리즈 노트 화면 · "최신 버전" 표시는 GitHub Release 를 읽는다.
- 이미 게시된 노트를 고치려면 GitHub Release 를 직접 편집한다 (같은 형식 유지).

## CI 가 보는 브랜치

| 워크플로 | 트리거 |
|---|---|
| `supabase-deploy.yml` · `supabase-migrate.yml` | `develop/**` push |
| `release-check.yml` | `release` 대상 PR (열기 · push · 본문 수정). head `icon/…` 는 건너뜀 |
| `release.yml` | `release` push. 앱 아이콘 교체 커밋은 건너뜀 |
| Xcode Cloud archive | `release` 변경 (App Store Connect 에서 설정) |

- GitHub Environment `production` 은 `develop/*` 브랜치의 배포만 허용한다 (승인자: 오너).

## 앱 아이콘 교체 (#588)

앱 「더보기 → 앱 아이콘 변경」 에서 로그인한 사용자가 PNG 를 올리면, Edge Function `upload-app-icon` 이
`release` 에 직접 PR 을 만들고 바로 squash 머지한다. 승격 PR 을 거치지 않는 유일한 `release` 변경이다.

1. 함수가 PNG 규격 (1024×1024 · 8bit RGB · 알파/tRNS 없음 · 5MB 이하) 과 제한 (열린 `icon/…` PR 없음 ·
   마지막 아이콘 커밋 뒤 30분 · 지금 아이콘과 다른 이미지) 을 확인한다. 마지막 아이콘 커밋은 아래 trailer 로 찾는다.
2. `release` 최신 커밋 위에 AppIcon 3장 (라이트 · 다크 · 틴트) + AppLogo 사본 2장 중 바뀌는 것을 그 이미지로 바꾼 커밋 →
   브랜치 `icon/<UTC 타임스탬프>` → PR (base `release`) → squash 머지 → 브랜치 삭제.
   커밋 메시지 끝에 `Linker-App-Icon-Upload: true` trailer 가 붙는다.
3. `release` push 로 Xcode Cloud 가 새 TestFlight 빌드를 만든다 (같은 버전 · 빌드 번호만 증가).
   Release Check 는 `icon/` PR 을 건너뛰고, Release Automation 은 trailer (또는 `icon/` PR) 를 보고 태그 ·
   GitHub Release 를 만들지 않는다.
4. 함수가 머지 커밋을 `public.app_icon_broadcasts` 에 알림 대기 row 로 남긴다 (#611). 빌드 처리가 끝나면
   `asc-webhook` → `broadcast-release-note` 가 "버전 알림은 이미 보낸 버전 + 24시간 이내 대기 row 있음" 을 보고
   버전 알림 대신 **"🎨 앱 아이콘이 바뀌었어요"** push 를 보낸다 (중복 방지 = ASC buildUpload 단위).
   대기 row 없이 같은 버전이 다시 빌드되면 (Xcode Cloud 수동 재빌드 등) 알림은 없다.

### 라이트 한 장 정책 (#604)

앱은 **라이트 아이콘 한 장만** 쓴다. AppIcon 3장 (라이트 · 다크 · 틴트) + AppLogo 2장, 5경로가 모두 같은 이미지다.
업로드도 5경로를 한 장으로 덮는다. (개발 브랜치에 남은 v2.0.0 의 다크 · 틴트 원본은 다음 디자인 교체 때
`scripts/set-default-icon.sh` 가 라이트 한 장으로 맞춘다.)

### 기본 아이콘으로 되돌리기 (#597 · #604)

같은 화면의 「기본 아이콘으로 되돌리기」 링크를 고르고 업로드하면, 앱이 번들에 든 기본 아이콘 원본
`iosApp/iosApp/Resources/DefaultAppIcon.png` 를 **바이트 그대로** (크롭 · 재인코딩 없이) 일반 업로드로 올린다. 서버에
별도 복원 모드는 없다 — 흐름 · 제한 · trailer 는 위 업로드와 같다. 서버는 바이트로 git blob 을 만드니, 이미 기본 아이콘이면
blob 이 같아 409 `icon_unchanged` 가 오고 앱은 「이미 기본 아이콘이에요.」 를 보여 준다.

- `DefaultAppIcon.png` 는 에셋 카탈로그가 아닌 일반 번들 리소스다 (에셋 카탈로그는 PNG 를 다시 압축한다). 같은 이유로
  앱 타깃은 `COMPRESS_PNG_FILES = NO` · `STRIP_PNG_TEXT = NO` 다 — 켜면 빌드가 PNG 를 바꿔 저장소 아이콘과 바이트가 달라진다.
  `AppIconModelTests` 가 번들 바이트 = 소스 파일 바이트를 확인한다.

### 디자인 아이콘 교체

디자이너가 기본 아이콘을 바꾸면 아이콘 파일을 손으로 바꾸지 말고 스크립트를 쓴다.

```sh
scripts/set-default-icon.sh path/to/new-icon.png   # 검사 후 5경로 + DefaultAppIcon.png 에 같은 파일 복사
git diff --stat                                      # 바뀐 경로 확인 후 커밋
```

스크립트는 함수와 같은 규격 (1024×1024 · 8bit RGB · 알파/tRNS 없음 · 5MB 이하) 을 검사하고, 홈 화면 아이콘과 되돌리기
대상을 함께 바꾼다. 같은 파일이면 건드리지 않는다.

이 변경은 `develop/vX.Y.Z` 에 들어가므로, 그 사이 `release` 에 사용자가 올린 아이콘이 있으면 **승격 PR 이 아이콘 파일에서
충돌한다**. 이때는 새 디자인 (`develop/vX.Y.Z` 쪽) 을 고른다 — 새 버전의 기본 아이콘이 이기는 것이 의도다.

- 함수 Secret: `GITHUB_ICON_TOKEN` (fine-grained PAT, 이 저장소만 · Contents RW · Pull requests RW).
  없으면 함수가 500 `github_token_missing` 을 돌려준다. 저장소를 바꾸려면 `GITHUB_ICON_REPO` (`owner/repo`).
- 아이콘 커밋은 `release` 에만 생긴다. 다음 `develop/vX.Y.Z` 는 `release` 에서 갈라지므로 자연히 이어받는다.
  아이콘 파일은 디자인 교체 (`scripts/set-default-icon.sh`) 때만 `develop/vX.Y.Z` 에서 바꾼다. 그 때문에 승격 PR 이
  충돌하면 위 「디자인 아이콘 교체」 대로 새 디자인을 고른다.

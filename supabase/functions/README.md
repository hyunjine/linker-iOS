# Supabase Edge Functions

## send-schedule-push

파트너가 스케줄을 등록하면 FCM 푸시로 알려주는 함수.

### 배포

```
supabase functions deploy send-schedule-push
```

### 필요한 Secrets

Dashboard → Project Settings → Edge Functions → Secrets:

- `FCM_PROJECT_ID` — Firebase 프로젝트 ID (예: `linker-xxxx`)
- `FCM_SERVICE_ACCOUNT_JSON` — Firebase Admin 서비스 계정 JSON 전체를 한 줄 문자열로

Firebase Admin 서비스 계정 만들기:
1. https://console.firebase.google.com → 프로젝트 → Project Settings
2. **Service accounts** 탭 → **Generate new private key** → JSON 다운로드
3. 다운받은 JSON 내용을 그대로 Supabase secret 에 붙여넣기

### 트리거 등록

`send-schedule-push` 함수 URL 을 얻은 뒤, Supabase Dashboard 또는 SQL 로
`schedules` INSERT 시 이 함수를 호출하도록 `pg_net` 기반 trigger 를 걸어야 함.

Phase A 스켈레톤은 발송 로직 미구현. Phase B 에서 채운다.

## send-photo-push

사진첩에 사진을 추가하면 상대방에게 「OO 님이 사진을 추가했어요」 푸시 (#526).
`couple_photos` AFTER INSERT 트리거 (`tg_couple_photos_notify_insert`) 가 사진 id 만 넘겨 호출한다.
`verify_jwt = false` (config.toml) — 함수가 id 로 DB 를 다시 읽고 5분 넘은 사진은 무시한다.

- 여러 장 묶음 (trailing debounce): 202 로 바로 응답한 뒤 백그라운드에서 23초 대기 → 같은 업로더의 더 최근 사진이
  있으면 건너뛴다. 마지막 호출만 간격 20초 이하로 이어진 사진 수를 세어 「12월 8일 · 사진 3장」 한 번 보낸다.
- data: `reason = photo_added` · `couple_id` · `photo_id` · `taken_on` · `count`. 2.0 앱은 탭하면 사진첩으로,
  1.x 앱은 모르는 reason 이라 알림만 표시한다.
- 알림 내역: kind `partner`, dedupe_key `photo:<사진 id>`.
- 테스트: `deno test supabase/functions/send-photo-push/`

## send-announcement

관리자 콘솔(#261) 에서 호출하는 공지 푸시 발송 함수. 요청 JWT 를 검증하고
`ADMIN_UIDS` 화이트리스트를 다시 확인한 뒤 대상 유저의 모든 `user_devices` 로 병렬 발송.

### 배포

```
supabase functions deploy send-announcement
```

### 요청 · 응답

- Request: `{ "title": string, "body": string, "userIds": string[] | "all" }`
- Response (200): `{ "sent": <n>, "failed": <n>, "errors": [{ "userId": "...", "reason": "..." }] }`
- 401 · 403 · 400 은 각각 JWT 없음/무효 · 관리자 아님 · 유효성 실패.

### 필요한 Secrets

- `FCM_PROJECT_ID` · `FCM_SERVICE_ACCOUNT_JSON` — send-schedule-push 와 동일
- `ADMIN_UIDS` — 관리자 auth uid 콤마 구분 리스트 (예: `uuid1,uuid2`)
- `SUPABASE_URL` · `SUPABASE_ANON_KEY` · `SUPABASE_SERVICE_ROLE_KEY` — 기본 제공

## asc-webhook

App Store Connect 웹훅 수신 (#395). TestFlight 빌드 처리 완료 (`BUILD_UPLOAD_STATE_UPDATED` →
`COMPLETE`) 시 `buildUploads/{id}` 로 버전 · 빌드 번호를 조회해 `broadcast-release-note` 를 호출한다
(`{ version, source: "asc-webhook", buildUploadId, buildNumber }`).

- 새 버전: 버전 알림 ("🚨긴급🚨 / 새 버전 v X.Y.Z 이 …", `data.reason = release_note`). `release_broadcasts.version` 으로 버전당 한 번.
- 같은 버전 재빌드 (#611): 버전 알림이 이미 끝난 버전이면 `app_icon_broadcasts` 에 대기 중인 (24시간 이내 · 아직 빌드에
  안 붙은) 아이콘 업로드가 있을 때만 "🎨 앱 아이콘이 바뀌었어요 / 업데이트하고 새 아이콘을 확인해 보세요!"
  (`data.reason = app_icon` — 앱은 딥링크 없이 열기만 함) 를 보낸다. buildUploadId 단위로 한 번, 알림 내역은
  `kind = update` · `dedupe_key = app_icon:<buildUploadId>`. 대기 row 가 없으면 (Xcode Cloud 수동 재빌드 등) 알림 없음.
- 판정 로직 테스트: `deno test supabase/functions/broadcast-release-note/`
`verify_jwt = false` (config.toml) — 대신 `x-apple-signature` (HMAC-SHA256) 로 검증.

### 필요한 Secrets

- `ASC_WEBHOOK_SECRET` — 웹훅 등록 (`POST /v1/webhooks`) 시 넣은 secret
- `ASC_API_KEY_ID` · `ASC_API_ISSUER_ID` · `ASC_API_PRIVATE_KEY` (.p8 원문) — App Store Connect API 키
- `RELEASE_BROADCAST_SECRET` — broadcast-release-note 와 동일

### 웹훅 등록

함수 배포 후 App Store Connect API 로 `POST /v1/webhooks` (eventTypes `BUILD_UPLOAD_STATE_UPDATED`,
url `https://<project>.supabase.co/functions/v1/asc-webhook`) 등록 → `POST /v1/webhookPings` 로 확인.
전달 이력은 `GET /v1/webhooks/{id}/deliveries`, 재전송은 `POST /v1/webhookDeliveries`.

## send-outlook-sync-push

Outlook 재택 미러 주기 동기화 (#420). pg_cron (`send-outlook-sync-push`, 30분마다 · KST 01:00~05:59 제외) 이
호출하면 `users.outlook_connected_at` 이 있는 유저의 모든 기기에 `data.type = "outlook_sync"` silent / data push 를
보낸다. 앱이 깨어나 `OutlookBackgroundSync` 로 기존 sync 를 실행한다 (Graph 변경 알림은 delegated 권한으로
공유 캘린더를 구독할 수 없어 polling).
`verify_jwt = false` (config.toml) — 대신 `x-outlook-sync-secret` 헤더로 검증.

### 필요한 Secrets

- `FCM_PROJECT_ID` · `FCM_SERVICE_ACCOUNT_JSON` — send-schedule-push 와 동일
- `OUTLOOK_SYNC_PUSH_SECRET` — cron → 함수 인증용. 같은 값을 Vault 에도 저장:
  `select vault.create_secret('<값>', 'outlook_sync_push_secret');`

## upload-app-icon

앱 「더보기 → 앱 아이콘 변경」 (#588) 이 호출한다. 로그인한 누구나 1024×1024 PNG 를 올리면 저장소의
AppIcon (라이트 · 다크 · 틴트) · AppLogo 사본을 그 이미지로 바꾸는 PR 을 `release` 에 만들고 바로 squash 머지한다.
release push → Xcode Cloud 가 새 TestFlight 빌드를 만든다. 자세한 흐름은 `docs/release.md` 「앱 아이콘 교체」.
머지 뒤 `public.app_icon_broadcasts` 에 머지 커밋을 대기 row 로 남겨, 빌드 처리 완료 시 아이콘 교체 push 가 나가게 한다 (#611).

- Request: `POST`, body = PNG 바이트 (`Content-Type: image/png`, 최대 5MB). JWT 필수 (기본 verify_jwt + 함수 안 `getUser`).
- 라이트 한 장 정책 (#604): 앱은 라이트 아이콘 한 장만 쓴다 — 5경로는 늘 같은 이미지.
- 기본 아이콘으로 되돌리기 (#597 · #604): 별도 모드 없음. 앱이 번들 원본 `iosApp/iosApp/Resources/DefaultAppIcon.png`
  를 바이트 그대로 이 엔드포인트에 올린다. 이미 기본 아이콘이면 아래 「같은 이미지 거부」 로 409 `icon_unchanged` 가 오고,
  앱이 「이미 기본 아이콘이에요.」 로 바꿔 보여 준다. 디자인 아이콘 교체는 `scripts/set-default-icon.sh <png>` 로만 한다
  (5경로 + 번들 원본을 함께 교체, 같은 PNG 규격 검사). 자세한 내용은 `docs/release.md` 「디자인 아이콘 교체」.
- Response (200): `{ "pullRequestNumber", "pullRequestUrl", "commitSha", "merged": true }`
- 실패: `{ "error": <코드>, "message": <한국어 안내> }` — 400 (PNG 규격 위반: `not_png` · `invalid_size` · `has_alpha` ·
  `invalid_png`) · 401 · 409 (`icon_pr_pending` · `icon_unchanged`) · 413 · 415 · 429 (`cooldown`, 30분) ·
  500 (`github_token_missing` 등) · 502.
- 30분 제한: `release` 의 최근 30분 커밋 (`/commits?sha=release&since=`) 중 메시지에 `Linker-App-Icon-Upload: true`
  trailer 가 있는 마지막 커밋 시각 기준. 아이콘 경로 히스토리는 쓰지 않는다 — 같은 이미지를 올리면 경로가 안 바뀌어
  커밋이 잡히지 않는다 (#594).
- 같은 이미지 거부: 업로드 이미지의 git blob sha 를 `release` 의 5경로 현재 blob sha 와 비교해 모두 같으면 PR 을 만들지
  않고 409 `icon_unchanged` ("지금 아이콘과 같은 이미지예요."). 일부만 같으면 다른 경로만 바꾼다.
- 테스트: `deno test supabase/functions/upload-app-icon/`

### 필요한 Secrets

- `GITHUB_ICON_TOKEN` — fine-grained PAT. 대상 저장소 하나 · Contents Read and write · Pull requests Read and write.
- `GITHUB_ICON_REPO` — (선택) `owner/repo`. 기본 `hyunjine/linker-iOS`.
- `SUPABASE_URL` · `SUPABASE_ANON_KEY` · `SUPABASE_SERVICE_ROLE_KEY` — 기본 제공

## _shared/fcm.ts

FCM HTTP v1 발송 공용 모듈 (#178). 푸시를 보내는 5개 함수가 import 한다 — 함수가 아니라 단독 배포되지 않는다.

- 대상 선택: `user_devices.fid` 가 있으면 `message.fid`, 없으면 `message.token` (1.x 앱 · FID 미사용 기기).
- 스테일 정리: 404 · 400 + `UNREGISTERED` · `INVALID_ARGUMENT` → token row 삭제 / fid 는 토큰 없는 row 삭제 ·
  토큰 있는 row 는 fid 만 비우고 같은 메시지를 token 으로 재발송.
- `fid` 컬럼이 아직 없으면 (마이그레이션 전, `42703`) 토큰만으로 조회 · 발송 — 배포 순서와 무관하게 안전.
- `_shared/` 가 바뀌면 `supabase-deploy.yml` 이 전체 함수를 재배포한다.
- 테스트: `deno test supabase/functions/_shared/`

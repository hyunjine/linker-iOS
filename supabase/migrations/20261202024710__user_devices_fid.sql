-- user_devices 에 FCM 발송 대상 Firebase Installation ID (FID) 컬럼 추가 (#178).
--
-- 배경: Firebase iOS SDK 12.18.0 이 FCM 등록 토큰 API 를 deprecated 하고 FID 기반 등록
-- (`Messaging.register()` + Info.plist `FirebaseMessagingInstallationIdEnabled = YES`) 으로 이전.
-- 이 플래그를 켠 앱은 등록 토큰을 더 이상 만들지 않고 FID 만 준다 → 토큰 없이 FID 만 가진 row 가 필요.
-- FCM HTTP v1 은 `message.fid` 로 FID 를 직접 겨냥할 수 있다 (`message.token` 은 deprecated).
--
-- 호환성 (예전 앱 · 플래그 끈 기기는 계속 토큰으로 동작해야 함):
--   - `fcm_token` NOT NULL 해제만 한다 (제약 완화). 1.x · 2.0 앱은 항상 fcm_token 을 채워
--     `onConflict: user_id,fcm_token` 으로 upsert — 기존 unique (user_id, fcm_token) 그대로 유지.
--   - `fid` 는 nullable 신규 컬럼. 예전 앱은 이 컬럼을 모르므로 쓰지 않는다 (NULL).
--   - unique (user_id, fid) — FID 쓰는 새 앱의 `onConflict: user_id,fid` upsert 용.
--     NULL 끼리는 충돌하지 않아 기존 토큰 row 에 영향 없음.
--   - check: 토큰 · FID 중 하나는 반드시 있어야 발송 대상이 된다. 기존 row 는 전부 토큰이 있어 통과.
--
-- 발송 측 (Edge Functions `_shared/fcm.ts`): fid 가 있으면 `message.fid`, 없으면 `message.token`.

alter table public.user_devices
  add column if not exists fid text;

alter table public.user_devices
  alter column fcm_token drop not null;

alter table public.user_devices
  drop constraint if exists user_devices_user_id_fid_key;
alter table public.user_devices
  add constraint user_devices_user_id_fid_key unique (user_id, fid);

alter table public.user_devices
  drop constraint if exists user_devices_token_or_fid_check;
alter table public.user_devices
  add constraint user_devices_token_or_fid_check
  check (fcm_token is not null or fid is not null);

comment on column public.user_devices.fcm_token is
  'FCM 등록 토큰 (레거시). FID 로 등록한 기기는 NULL 일 수 있다 (#178).';
comment on column public.user_devices.fid is
  'Firebase Installation ID. 있으면 발송 시 message.fid 로 우선 사용 (#178).';

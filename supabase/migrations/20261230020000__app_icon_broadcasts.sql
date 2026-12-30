-- 앱 아이콘 교체 빌드 배포 알림 (#611).
--
-- 배경:
--   - 앱 「더보기 → 앱 아이콘 변경」 (#588) 은 release 에 커밋해 Xcode Cloud 가 같은 버전 (빌드 번호만 증가) 으로
--     새 TestFlight 빌드를 만든다. broadcast-release-note 는 release_broadcasts.version (PK) 로 중복을 막아,
--     이미 알림을 보낸 버전이면 아이콘 빌드가 처리 완료돼도 push 가 나가지 않았다.
--
-- 이 테이블:
--   - upload-app-icon 이 머지 직후 한 줄 insert (commit_sha · PR · 업로더). build_upload_id 가 NULL 이면 "알림 대기".
--   - 버전 알림이 끝난 버전의 빌드 처리 완료 웹훅이 오면, broadcast-release-note 가 24시간 이내 대기 row 를
--     그 빌드 (ASC buildUpload id) 로 가져가고 (조건부 update) 아이콘 교체 push 를 보낸다.
--   - 대기 row 가 없는 같은 버전 빌드 (Xcode Cloud 수동 재빌드 등) 는 지금처럼 알림 없음.
--   - 같은 build_upload_id 에 completed_at 이 있으면 재발송하지 않는다 → 빌드 단위 중복 방지.
--     한 빌드에 아이콘 업로드 여러 개가 묶이면 같은 build_upload_id 로 같이 가져가 push 는 한 번.
--
-- 접근 정책: release_broadcasts 와 같다. Edge Function SERVICE_ROLE 만 (RLS 우회). anon · authenticated 접근 불가.
-- 기존 테이블 · 제약은 건드리지 않는다 (배포된 앱과 무관한 서버 전용 테이블).

create table if not exists public.app_icon_broadcasts (
    commit_sha          text primary key,
    pull_request_number int,
    uploaded_by         uuid,
    created_at          timestamptz not null default now(),
    build_upload_id     text,
    build_version       text,
    build_number        text,
    request_id          uuid,
    claimed_at          timestamptz,
    completed_at        timestamptz,
    devices_total       int,
    sent                int,
    failed              int,
    errors              jsonb
);

comment on table  public.app_icon_broadcasts is
'앱 아이콘 교체 업로드 → TestFlight 빌드 처리 완료 push 대기 · 감사 (#611).';
comment on column public.app_icon_broadcasts.commit_sha is
'release 에 들어간 아이콘 squash 머지 커밋.';
comment on column public.app_icon_broadcasts.uploaded_by is
'올린 사용자 auth uid. 계정이 지워져도 기록은 남도록 FK 없음.';
comment on column public.app_icon_broadcasts.build_upload_id is
'이 업로드를 알린 ASC buildUpload id. NULL 이면 알림 대기. 빌드 단위 중복 방지 키.';
comment on column public.app_icon_broadcasts.request_id is
'빌드에 연결한 broadcast-release-note 요청 id (함수 로그 rid 와 상관).';
comment on column public.app_icon_broadcasts.completed_at is
'FCM 발송 루프 종료 시각. build_upload_id 는 있는데 NULL 이면 in-flight 또는 실패 → 재전송 시 다시 보냄.';

-- 대기 row 조회 (build_upload_id is null and created_at >= now() - 24h).
create index if not exists ix_app_icon_broadcasts_pending
    on public.app_icon_broadcasts (created_at)
    where build_upload_id is null;

-- 빌드별 조회 (웹훅 재전송 판정).
create index if not exists ix_app_icon_broadcasts_build_upload
    on public.app_icon_broadcasts (build_upload_id);

alter table public.app_icon_broadcasts enable row level security;

revoke all on table public.app_icon_broadcasts from public;
revoke all on table public.app_icon_broadcasts from anon, authenticated;

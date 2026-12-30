-- 사진첩 사진의 위치 · 촬영 시각 (#613).
--
-- 앱이 업로드할 때 원본 EXIF 에서 읽어 넣는다. Storage 에 올리는 JPEG 에는 지금처럼 EXIF · GPS 를 남기지 않는다.
--
--   latitude · longitude     촬영 위치 (WGS 84, 십진 도). 위치 없는 사진은 둘 다 null → 지도에서 제외.
--   taken_at                 촬영 시각. 찍은 시각이 없는 사진 (스크린샷 등 — 날짜를 직접 고른 사진) 은 null.
--   taken_at_offset_minutes  촬영지의 UTC 오프셋 (분). timestamptz 는 오프셋을 보존하지 않으므로 따로 둔다 —
--                            보는 기기의 시간대와 무관하게 촬영지 벽시계 시각 (= taken_on 과 같은 기준) 으로 표시한다.
--
-- taken_on 의 뜻은 그대로다 (촬영지 벽시계 날짜, 또는 직접 고른 날짜). 기존 사진은 네 컬럼 모두 null 로 남는다.
--
-- RLS · grant: 정책은 행 단위 (couple_photos_select / insert / delete), grant 는 테이블 단위라 새 컬럼에 그대로 적용된다
-- → 위치도 같은 커플만 읽을 수 있다. publication 도 컬럼 목록 없이 테이블 전체라 변경 없음.
--
-- 적용 순서: **이 컬럼을 쓰는 앱 (2.2.0) 배포보다 먼저** 적용해야 한다. 순서가 뒤집히면 새 앱의 업로드가 PGRST204 로 실패한다.
-- 예전 앱은 새 컬럼을 보내지 않으므로 (null) 먼저 적용해도 영향이 없고, 아래 check 도 null 이면 통과한다.

alter table public.couple_photos
  add column if not exists latitude                double precision,
  add column if not exists longitude               double precision,
  add column if not exists taken_at                timestamptz,
  add column if not exists taken_at_offset_minutes smallint;

-- 위도 · 경도는 함께 있거나 함께 없다. 범위를 벗어난 값 (NaN 포함) 은 막는다.
alter table public.couple_photos drop constraint if exists couple_photos_location_check;
alter table public.couple_photos add constraint couple_photos_location_check check (
  (latitude is null and longitude is null)
  or (latitude is not null and longitude is not null
      and latitude between -90 and 90 and longitude between -180 and 180)
);

-- 촬영 시각과 오프셋도 함께 있거나 함께 없다. UTC 오프셋은 ±14시간 안이다.
alter table public.couple_photos drop constraint if exists couple_photos_taken_at_check;
alter table public.couple_photos add constraint couple_photos_taken_at_check check (
  (taken_at is null and taken_at_offset_minutes is null)
  or (taken_at is not null and taken_at_offset_minutes is not null
      and taken_at_offset_minutes between -840 and 840)
);

comment on column public.couple_photos.latitude is '촬영 위도 (WGS 84). 위치 없는 사진은 null (#613)';
comment on column public.couple_photos.longitude is '촬영 경도 (WGS 84). 위치 없는 사진은 null (#613)';
comment on column public.couple_photos.taken_at is '촬영 시각 (EXIF). 찍은 시각이 없으면 null — 고른 날짜는 taken_on 에만 있다 (#613)';
comment on column public.couple_photos.taken_at_offset_minutes is '촬영지 UTC 오프셋 (분). taken_at 을 촬영지 벽시계로 표시할 때 쓴다 (#613)';

-- schedules UPDATE · DELETE push trigger 를 ROW-LEVEL → STATEMENT-LEVEL 로 변경 (#470).
--
-- 반복 시리즈 편집 · 삭제는 앱 (1.x KMP · 2.0 Swift 모두) 이 `series_id = X` 조건의 UPDATE / DELETE
-- 한 statement 로 보낸다. 기존 트리거는 FOR EACH ROW 라 회차 수만큼 fire → 파트너에게 「수정했어요」·
-- 「삭제했어요」 알림이 날짜마다 따로 갔다.
--
-- 수정: INSERT 트리거 (#263, 20260915235653) 와 같은 방식으로 FOR EACH STATEMENT + transition table 을
-- 써서 statement 당 한 번만 fire 하고, 시리즈 (series_id) 당 가장 이른 (start_date, id) 1건만 발송한다.
-- Standalone (series_id NULL) 은 각 row 가 자기 자신을 대표 → 단건 동작은 기존과 동일.
--
-- 스킵 조건 (is_private · dday_milestone · outlook · birthday) 과 UPDATE 의 content_changed 비교는
-- 20261006235930__schedules_notify_skip_outlook.sql 과 동일. payload 에 `series_id` 를 추가 — 구 edge
-- function 은 모르는 필드라 무시하고, 새 edge function 은 반복 문구 톤으로 바꾼다.
--
-- 클라이언트 · 스키마 변경 없음 → 구 앱과 호환.

CREATE OR REPLACE FUNCTION public.tg_schedules_notify_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    fn_url text := 'https://guxpohhhacljwhyiskdk.supabase.co/functions/v1/send-schedule-push';
    actor uuid := auth.uid();
    r record;
BEGIN
    FOR r IN
        -- 시리즈는 그룹당 최초 (start_date, id) 1건만, standalone 은 각자 발송.
        SELECT DISTINCT ON (COALESCE(series_id::text, id::text))
               id, couple_id, created_by, title, start_date, type, series_id,
               owner_kind, is_private
          FROM old_rows
         WHERE is_private = false
           -- 시스템 관리 로우 (#342): dday milestone · birthday 자동 등록 삭제는 파트너 알림 스킵.
           -- Outlook 재택 미러 (#242) 도 동기화 · 연결 해제로 지워지므로 스킵.
           AND source IS DISTINCT FROM 'dday_milestone'
           AND source IS DISTINCT FROM 'outlook'
           AND birthday_uid IS NULL
         ORDER BY COALESCE(series_id::text, id::text), start_date ASC, id ASC
    LOOP
        PERFORM net.http_post(
            url     := fn_url,
            body    := jsonb_build_object(
                'type', 'DELETE',
                'table', 'schedules',
                'record', jsonb_build_object(
                    'id',          r.id,
                    'couple_id',   r.couple_id,
                    'created_by',  r.created_by,
                    'actor_id',    actor,
                    'title',       r.title,
                    'start_date',  r.start_date,
                    'type',        r.type,
                    'series_id',   r.series_id,
                    'owner_kind',  r.owner_kind,
                    'is_private',  r.is_private
                )
            ),
            headers := jsonb_build_object('Content-Type', 'application/json'),
            timeout_milliseconds := 5000
        );
    END LOOP;
    RETURN null;
END;
$$;

CREATE OR REPLACE FUNCTION public.tg_schedules_notify_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    fn_url text := 'https://guxpohhhacljwhyiskdk.supabase.co/functions/v1/send-schedule-push';
    actor uuid := auth.uid();
    r record;
BEGIN
    FOR r IN
        -- 내용이 실제로 바뀐 row 중에서 시리즈당 최초 (start_date, id) 1건만, standalone 은 각자 발송.
        SELECT DISTINCT ON (COALESCE(n.series_id::text, n.id::text))
               n.id, n.couple_id, n.created_by, n.title, n.start_date, n.type, n.series_id,
               n.owner_kind, n.is_private
          FROM new_rows n
          JOIN old_rows o ON o.id = n.id
         WHERE n.is_private = false
           -- 시스템 관리 로우 (#342) · Outlook 재택 미러 (#242) 변경은 스킵.
           AND n.source IS DISTINCT FROM 'dday_milestone'
           AND n.source IS DISTINCT FROM 'outlook'
           AND n.birthday_uid IS NULL
           -- is_done 토글 등 표시 내용이 안 바뀐 UPDATE 는 알림 없음.
           AND (
               o.title       IS DISTINCT FROM n.title       OR
               o.start_date  IS DISTINCT FROM n.start_date  OR
               o.end_date    IS DISTINCT FROM n.end_date    OR
               o.start_time  IS DISTINCT FROM n.start_time  OR
               o.end_time    IS DISTINCT FROM n.end_time    OR
               o.all_day     IS DISTINCT FROM n.all_day     OR
               o.type        IS DISTINCT FROM n.type        OR
               o.owner_kind  IS DISTINCT FROM n.owner_kind  OR
               o.is_private  IS DISTINCT FROM n.is_private
           )
         ORDER BY COALESCE(n.series_id::text, n.id::text), n.start_date ASC, n.id ASC
    LOOP
        PERFORM net.http_post(
            url     := fn_url,
            body    := jsonb_build_object(
                'type', 'UPDATE',
                'table', 'schedules',
                'record', jsonb_build_object(
                    'id',          r.id,
                    'couple_id',   r.couple_id,
                    'created_by',  r.created_by,
                    'actor_id',    actor,
                    'title',       r.title,
                    'start_date',  r.start_date,
                    'type',        r.type,
                    'series_id',   r.series_id,
                    'owner_kind',  r.owner_kind,
                    'is_private',  r.is_private
                )
            ),
            headers := jsonb_build_object('Content-Type', 'application/json'),
            timeout_milliseconds := 5000
        );
    END LOOP;
    RETURN null;
END;
$$;

-- 기존 ROW-LEVEL 트리거 제거 후 STATEMENT-LEVEL 로 재등록 (같은 트랜잭션 → 알림 누락 구간 없음).
DROP TRIGGER IF EXISTS tg_schedules_notify_delete ON public.schedules;
CREATE TRIGGER tg_schedules_notify_delete
    AFTER DELETE ON public.schedules
    REFERENCING OLD TABLE AS old_rows
    FOR EACH STATEMENT EXECUTE FUNCTION public.tg_schedules_notify_delete();

DROP TRIGGER IF EXISTS tg_schedules_notify_update ON public.schedules;
CREATE TRIGGER tg_schedules_notify_update
    AFTER UPDATE ON public.schedules
    REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
    FOR EACH STATEMENT EXECUTE FUNCTION public.tg_schedules_notify_update();

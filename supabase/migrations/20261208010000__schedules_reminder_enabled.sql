-- 시간 있는 일정 「알림 없음」 옵션 (#504).
--
-- `reminder_enabled boolean NOT NULL DEFAULT true` 를 추가하고, 끈 row 는 pg_cron 리마인더에서 거른다.
--
-- `reminder_minutes_before` 를 nullable 로 만드는 대안 (PR #511) 은 쓰지 않는다: 1.x KMP 앱이
-- 이 컬럼을 non-null Int 로 디코딩해, NULL row 가 커플 일정 목록에 섞이면 목록 전체 디코딩이 깨진다.
-- 그래서 `reminder_minutes_before` (NOT NULL DEFAULT 5) 는 그대로 두고 on/off 를 별도 컬럼으로 둔다.
--
-- 구 앱 호환:
--   - 1.x 앱은 이 컬럼을 모르고 (select 결과의 모르는 키는 무시) 보내지도 않는다 → insert 는 DEFAULT true,
--     update 는 기존 값 유지. 1.x 사용자가 「알림 없음」 일정을 편집해도 꺼진 상태가 그대로 남는다.
--   - 기존 row 는 전부 true 로 채워져 지금처럼 알림이 간다.
--   - 앱 밖 insert (생일 자동 등록, Outlook 미러, 디데이 milestone) 도 DEFAULT true.
--
-- 적용 범위: 시간 있는 일정 (`send_schedule_start_reminders` 의 (1) 루프) 만. 종일 · 할 일 알림 UI 에는
-- 「알림 없음」 이 없으므로 (2) 루프는 그대로 둔다 — 시간 일정에서 끈 뒤 종일로 바꾼 일정이
-- 다시 켤 방법 없이 조용해지는 것을 막는다.

alter table public.schedules
    add column if not exists reminder_enabled boolean not null default true;

comment on column public.schedules.reminder_enabled is
    '시간 있는 일정의 시작 전 알림 on/off (#504). false = 알림 없음. 종일 · 할 일 (reminder_time) 에는 쓰지 않는다.';

-- 라이브 정의 (pg_get_functiondef) 그대로 + (1) 에 `and reminder_enabled` 조건만 추가.
CREATE OR REPLACE FUNCTION public.send_schedule_start_reminders()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
    r record;
    fn_url text := 'https://guxpohhhacljwhyiskdk.supabase.co/functions/v1/send-schedule-push';
    payload jsonb;
    now_bucket timestamp;
    today_kst date;
    current_hhmm time;
begin
    now_bucket := date_trunc('minute', (now() at time zone 'Asia/Seoul'));
    today_kst := now_bucket::date;
    current_hhmm := now_bucket::time;

    -- (1) 시간 있는 일정: start_time - offset 이 이번 분과 일치.
    for r in
        select id, couple_id, created_by, title, start_date, type, start_time,
               all_day, is_private, owner_kind, reminder_minutes_before
          from public.schedules
         where type = 'schedule'
           and all_day = false
           and start_time is not null
           and reminder_enabled
           and start_date = today_kst
           and date_trunc(
                   'minute',
                   start_time - (reminder_minutes_before * interval '1 minute')
               )::time = current_hhmm
    loop
        payload := jsonb_build_object(
            'type', 'START_REMINDER',
            'table', 'schedules',
            'record', jsonb_build_object(
                'id',                        r.id,
                'couple_id',                 r.couple_id,
                'created_by',                r.created_by,
                'title',                     r.title,
                'start_date',                r.start_date,
                'type',                      r.type,
                'start_time',                r.start_time,
                'all_day',                   r.all_day,
                'is_private',                r.is_private,
                'owner_kind',                r.owner_kind,
                'reminder_minutes_before',   r.reminder_minutes_before
            )
        );
        perform net.http_post(
            url     := fn_url,
            body    := payload,
            headers := jsonb_build_object('Content-Type', 'application/json'),
            timeout_milliseconds := 5000
        );
    end loop;

    -- (2) 종일 · 할 일: reminder_time 이 이번 분과 일치.
    for r in
        select id, couple_id, created_by, title, start_date, type, start_time,
               all_day, is_private, owner_kind, reminder_time
          from public.schedules
         where start_date = today_kst
           and (type = 'task' or (type = 'schedule' and all_day = true))
           and reminder_time = current_hhmm
    loop
        payload := jsonb_build_object(
            'type', 'START_REMINDER',
            'table', 'schedules',
            'record', jsonb_build_object(
                'id',           r.id,
                'couple_id',    r.couple_id,
                'created_by',   r.created_by,
                'title',        r.title,
                'start_date',   r.start_date,
                'type',         r.type,
                'start_time',   r.start_time,
                'all_day',      r.all_day,
                'is_private',   r.is_private,
                'owner_kind',   r.owner_kind,
                'reminder_time', r.reminder_time
            )
        );
        perform net.http_post(
            url     := fn_url,
            body    := payload,
            headers := jsonb_build_object('Content-Type', 'application/json'),
            timeout_milliseconds := 5000
        );
    end loop;
end;
$function$;

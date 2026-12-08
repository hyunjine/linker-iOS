-- 할 일 「알림 없음」 옵션 (#562).
--
-- `schedules.reminder_enabled` (#504, 20261208010000) 를 할 일에도 쓴다. 2.0 앱의 할 일 편집 화면에
-- 「알림 없음」 메뉴 항목이 생기고, 끈 할 일은 pg_cron 리마인더 (2) 루프에서 거른다.
--
-- 컬럼 · 제약은 바꾸지 않는다 — 함수 정의만 교체한다. 그래서 앱 릴리스와 적용 순서가 바뀌어도 안전하다:
--   - 기존 할 일은 전부 reminder_enabled = true (적용 전 확인: task 113건 모두 true) → 지금처럼 알림이 간다.
--   - 1.x 앱은 이 컬럼을 보내지 않는다 → insert 는 DEFAULT true, update 는 기존 값 유지.
--
-- 종일 일정 (type = 'schedule' and all_day) 은 그대로 둔다. 종일 일정 알림 UI 에는 「알림 없음」 이 없어서,
-- 시간 일정 · 할 일에서 끈 뒤 종일로 바꾼 일정이 다시 켤 방법 없이 조용해지는 것을 막는다 (#504 와 같은 이유).

-- 라이브 정의 (pg_get_functiondef, #504 적용본) 그대로 + (2) 에 `and (type <> 'task' or reminder_enabled)` 조건만 추가.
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

    -- (2) 종일 · 할 일: reminder_time 이 이번 분과 일치. 할 일은 「알림 없음」 (reminder_enabled = false) 이면 건너뛴다 (#562).
    for r in
        select id, couple_id, created_by, title, start_date, type, start_time,
               all_day, is_private, owner_kind, reminder_time
          from public.schedules
         where start_date = today_kst
           and (type = 'task' or (type = 'schedule' and all_day = true))
           and (type <> 'task' or reminder_enabled)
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

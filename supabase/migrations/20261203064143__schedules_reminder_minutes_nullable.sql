-- 시간 있는 일정 「알림 없음」 옵션 (#504).
--
-- `reminder_minutes_before` NULL = 알림 없음. 기존엔 NOT NULL 이라 끌 방법이 없었고, pg_cron 매칭
-- (`start_time - n분` 의 time 부분 = 이번 분) 은 24시간 wraparound 라 어떤 정수든 언젠가 fire 하므로
-- sentinel 값을 쓸 수 없다 → NOT NULL 만 풀고 pg_cron 함수에서 NULL 을 거른다.
--
-- DEFAULT 5 는 유지한다: 앱 밖 insert (생일 자동 등록 `private.sync_birthday_schedule`,
-- Outlook 미러 upsert, 1.x 앱) 는 이 컬럼을 생략하므로 기본값이 계속 필요하다. 2.0 앱은 insert 마다
-- 값을 명시하고, 「알림 없음」 이면 명시적 NULL 을 보낸다.
--
-- 구 앱 호환: NOT NULL 완화는 제약을 느슨하게 할 뿐이라 항상 정수를 보내는 구 앱 (1.x KMP) 에 영향 없음.
-- 다른 DB 함수 · 트리거 · 뷰 · CHECK 중 이 컬럼을 읽는 곳은 send_schedule_start_reminders 하나뿐
-- (pg_proc · information_schema.views · pg_constraint 조회로 확인). send-schedule-push edge function 은
-- 값을 쓰지 않으므로 변경 없음.

alter table public.schedules
    alter column reminder_minutes_before drop not null;

-- 라이브 정의 (pg_get_functiondef) 그대로 + (1) 에 `reminder_minutes_before is not null` 조건만 추가.
-- NULL 이면 `start_time - (NULL * interval)` 이 NULL 이 돼 원래도 매칭되지 않지만, 의도를 명시한다.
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
           and reminder_minutes_before is not null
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

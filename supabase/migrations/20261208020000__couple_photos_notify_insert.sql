-- couple_photos INSERT → 상대방 푸시 (#526).
--
-- 일정 푸시 (tg_schedules_notify_*) 와 같은 경로: 트리거 → pg_net.http_post → Edge Function → FCM.
-- 발송 · 수신자 · 문구는 Edge Function `send-photo-push` 가 정한다. 트리거는 사진 id 만 넘긴다
-- (함수가 DB 에서 다시 읽어 검증 — verify_jwt=false 엔드포인트라 payload 를 믿지 않는다).
--
-- 여러 장 묶음: 앱은 사진을 한 장씩 (장마다 별도 INSERT statement) 올리므로 일정 반복 시리즈처럼
-- FOR EACH STATEMENT 로는 묶을 수 없다. 대신 함수가 호출마다 잠시 기다렸다가 같은 업로더의 더 최근 사진이
-- 있으면 건너뛰는 trailing debounce 로 마지막 호출만 「사진 N장」 한 번을 보낸다 (send-photo-push/index.ts).
--
-- 함수 배포 전에 이 마이그레이션이 먼저 적용돼도 pg_net 호출이 404 로 끝날 뿐 INSERT 는 영향 없다
-- (pg_net 은 비동기 · 트랜잭션 밖). 클라이언트 · 테이블 스키마 변경 없음 → 1.x · 2.0 앱 모두 호환.

CREATE OR REPLACE FUNCTION public.tg_couple_photos_notify_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    PERFORM net.http_post(
        url     := 'https://guxpohhhacljwhyiskdk.supabase.co/functions/v1/send-photo-push',
        body    := jsonb_build_object(
            'type', 'INSERT',
            'table', 'couple_photos',
            'record', jsonb_build_object('id', NEW.id)
        ),
        headers := jsonb_build_object('Content-Type', 'application/json'),
        timeout_milliseconds := 5000
    );
    RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS tg_couple_photos_notify_insert ON public.couple_photos;
CREATE TRIGGER tg_couple_photos_notify_insert
    AFTER INSERT ON public.couple_photos
    FOR EACH ROW EXECUTE FUNCTION public.tg_couple_photos_notify_insert();

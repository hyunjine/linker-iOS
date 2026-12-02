-- couple_photos · couple_anniversaries · couple_members 의 REPLICA IDENTITY 를 FULL 로 승격 (#468).
--
-- 세 테이블 모두 앱이 `couple_id=eq.<내 couple>` 필터로 postgres_changes 를 구독한다.
-- 기본값 (pk only) 에서는 DELETE WAL 의 OLD row 에 id 만 실려 couple_id 필터 · RLS 판정이 실패하고,
-- Realtime 이 DELETE 이벤트를 버린다. → 파트너가 지운 사진 · 기념일 · 커플 이탈이 실시간 반영 안 됨.
-- schedules · schedule_repeat_rules 는 20260902040420 에서 같은 이유로 이미 FULL.
--
-- 비용: DELETE / UPDATE WAL 크기가 늘어남. 세 테이블 모두 소량 트래픽이라 무시할 수준.
ALTER TABLE public.couple_photos         REPLICA IDENTITY FULL;
ALTER TABLE public.couple_anniversaries  REPLICA IDENTITY FULL;
ALTER TABLE public.couple_members        REPLICA IDENTITY FULL;

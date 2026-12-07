-- 공동(우리) 일정을 파트너도 수정할 수 있게 schedules RLS 를 명령별로 분리 (#517).
--
-- 기존 `schedules_all_in_my_couple` (FOR ALL) 의 WITH CHECK 가 `created_by = auth.uid()` 라
-- UPDATE 결과 row 에도 그대로 걸렸다. UPDATE 는 created_by 를 바꾸지 않으므로
-- 파트너가 만든 row 를 고치면 항상 42501 (PostgREST 403) → 앱은 「저장하지 못했어요」.
-- 앱 (1.x Kotlin · 2.0 Swift) 은 `owner != partner` 면 편집 가능으로 보고 저장을 시도한다:
--   - 공동 (`owner_kind = 'us'`) → 둘 다 편집
--   - 만든 사람이 상대에게 지정한 일정 (`owner_kind = 'partner'`) → 상대 (= 그 일정의 주인) 도 편집
--   - 상대 개인 일정 (`owner_kind = 'me'`, 만든 사람 ≠ 나) → 읽기 전용
--
-- 바뀌는 것 (UPDATE 만):
--   - 만든 사람이거나, `owner_kind <> 'me'` 인 공개 row 면 UPDATE 허용 (USING · WITH CHECK 동일).
--   - 상대 개인 일정은 USING 에서 빠진다. 기존에는 USING 은 통과하고 WITH CHECK 에서 막혔으므로
--     created_by 를 자기로 바꾸지 않는 한 실패였고, 그 경로를 쓰는 앱은 없다.
-- 그대로인 것: SELECT · DELETE (USING 동일) · INSERT (WITH CHECK 동일).
--
-- 예전 앱 호환: 실패하던 파트너 UPDATE 가 성공하게 되는 완화뿐이라 1.x 앱도 그대로 동작한다.
-- Realtime 은 SELECT 정책으로 판정하므로 영향 없음.

DROP POLICY IF EXISTS schedules_all_in_my_couple ON public.schedules;

DROP POLICY IF EXISTS schedules_select_in_my_couple ON public.schedules;
CREATE POLICY schedules_select_in_my_couple ON public.schedules
    FOR SELECT TO authenticated
    USING (
        couple_id IN (SELECT private.my_couple_ids())
        AND (NOT is_private OR created_by = auth.uid())
    );

DROP POLICY IF EXISTS schedules_insert_own ON public.schedules;
CREATE POLICY schedules_insert_own ON public.schedules
    FOR INSERT TO authenticated
    WITH CHECK (
        couple_id IN (SELECT private.my_couple_ids())
        AND created_by = auth.uid()
    );

DROP POLICY IF EXISTS schedules_update_editable ON public.schedules;
CREATE POLICY schedules_update_editable ON public.schedules
    FOR UPDATE TO authenticated
    USING (
        couple_id IN (SELECT private.my_couple_ids())
        AND (created_by = auth.uid() OR (owner_kind <> 'me' AND NOT is_private))
    )
    WITH CHECK (
        couple_id IN (SELECT private.my_couple_ids())
        AND (created_by = auth.uid() OR (owner_kind <> 'me' AND NOT is_private))
    );

DROP POLICY IF EXISTS schedules_delete_in_my_couple ON public.schedules;
CREATE POLICY schedules_delete_in_my_couple ON public.schedules
    FOR DELETE TO authenticated
    USING (
        couple_id IN (SELECT private.my_couple_ids())
        AND (NOT is_private OR created_by = auth.uid())
    );

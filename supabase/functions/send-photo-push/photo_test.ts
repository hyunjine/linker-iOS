// send-photo-push 순수 로직 테스트 (#526). 실행: `deno test supabase/functions/send-photo-push/`

import { assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import { currentBurst, DEBOUNCE_MS, BURST_GAP_MS, photoAddedData, photoAddedText, type PhotoRow } from "./photo.ts";

/**
 * 테스트용 사진 row.
 *
 * @param id 사진 id.
 * @param at `created_at` (초 단위 오프셋, 기준 12:00:00Z).
 * @param takenOn `taken_on`.
 */
function row(id: string, at: number, takenOn = "2026-12-08"): PhotoRow {
  return { id, taken_on: takenOn, created_at: new Date(Date.UTC(2026, 11, 8, 12, 0, at)).toISOString() };
}

const ANCHOR = row("c", 30).created_at;

Deno.test("대기 시간은 묶음 간격보다 길다 (경계 커밋 여유)", () => {
  assertEquals(DEBOUNCE_MS > BURST_GAP_MS, true);
});

Deno.test("currentBurst: 간격 20초 이하로 이어진 사진만 묶는다", () => {
  const rows = [row("c", 30), row("b", 15), row("a", 0), row("old", -60)];
  assertEquals(currentBurst(ANCHOR, rows).map((r) => r.id), ["c", "b", "a"]);
});

Deno.test("currentBurst: 앞 묶음 사진은 다시 세지 않는다", () => {
  const rows = [row("c", 30), row("b", 5)];
  assertEquals(currentBurst(ANCHOR, rows).map((r) => r.id), ["c"]);
});

Deno.test("currentBurst: 기준 사진이 삭제됐어도 직전 사진이 간격 안이면 나머지로 묶는다", () => {
  const rows = [row("b", 15), row("a", 0)];
  assertEquals(currentBurst(ANCHOR, rows).map((r) => r.id), ["b", "a"]);
});

Deno.test("currentBurst: 기준 사진이 삭제되고 남은 게 오래됐으면 빈 묶음", () => {
  assertEquals(currentBurst(ANCHOR, [row("old", -60)]), []);
  assertEquals(currentBurst(ANCHOR, []), []);
  assertEquals(currentBurst("not-a-date", [row("c", 30)]), []);
});

Deno.test("photoAddedText: 한 장", () => {
  assertEquals(photoAddedText("테스트1", [row("c", 30)]), {
    title: "테스트1 님이 사진을 추가했어요",
    body: "12월 8일 · 사진 1장",
  });
});

Deno.test("photoAddedText: 여러 날짜면 가장 이른 날짜 + 외", () => {
  const burst = [row("c", 30, "2026-12-08"), row("b", 20, "2026-12-01"), row("a", 10, "2026-12-08")];
  assertEquals(photoAddedText("테스트1", burst).body, "12월 1일 외 · 사진 3장");
});

Deno.test("photoAddedData: reason=photo_added, 1.x 가 보는 type · schedule_id 없음", () => {
  const data = photoAddedData("couple-1", [row("c", 30), row("b", 20)]);
  assertEquals(data, {
    reason: "photo_added",
    couple_id: "couple-1",
    photo_id: "c",
    taken_on: "2026-12-08",
    count: "2",
  });
  assertEquals("type" in data, false);
  assertEquals("schedule_id" in data, false);
});

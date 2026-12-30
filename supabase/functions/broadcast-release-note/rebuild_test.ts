// broadcast-release-note 순수 로직 테스트 (#611). 실행: `deno test supabase/functions/broadcast-release-note/`

import { assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import {
  ICON_PENDING_TTL_MS,
  ICON_PUSH_REASON,
  type IconBroadcastRow,
  iconDedupeKey,
  iconPendingSince,
  iconPushData,
  isMissingTable,
  rebuildAction,
} from "./rebuild.ts";

/**
 * 테스트용 `app_icon_broadcasts` row.
 *
 * @param completed 발송 완료 여부.
 */
function row(completed: boolean): IconBroadcastRow {
  return {
    commit_sha: "abc123",
    build_upload_id: "upload-1",
    request_id: "00000000-0000-0000-0000-000000000000",
    completed_at: completed ? "2026-12-21T00:00:00Z" : null,
  };
}

Deno.test("buildUpload id 가 없으면 (수동 · 워크플로 호출) 기존처럼 skip", () => {
  assertEquals(rebuildAction(null, []), "skip");
  assertEquals(rebuildAction("", []), "skip");
});

Deno.test("처음 보는 빌드면 대기 중인 아이콘 업로드를 가져가 본다", () => {
  assertEquals(rebuildAction("upload-1", []), "icon_claim");
});

Deno.test("이 빌드로 이미 보냈으면 재전송돼도 다시 보내지 않는다", () => {
  assertEquals(rebuildAction("upload-1", [row(true)]), "icon_done");
  assertEquals(rebuildAction("upload-1", [row(false), row(true)]), "icon_done");
});

Deno.test("이 빌드로 시작했지만 끝나지 않았으면 재시도", () => {
  assertEquals(rebuildAction("upload-1", [row(false)]), "icon_retry");
});

Deno.test("대기 인정 시각은 24시간 전", () => {
  const now = new Date("2026-12-21T12:00:00Z");
  assertEquals(iconPendingSince(now), "2026-12-20T12:00:00.000Z");
  assertEquals(ICON_PENDING_TTL_MS, 86_400_000);
});

Deno.test("알림 내역 중복 방지 키는 빌드 단위 · 버전 알림 키와 겹치지 않는다", () => {
  assertEquals(iconDedupeKey("upload-1"), "app_icon:upload-1");
  assertEquals(iconDedupeKey("upload-1") === iconDedupeKey("upload-2"), false);
  assertEquals(iconDedupeKey("2.1.0").startsWith("release:"), false);
});

Deno.test("push data 는 release_note 가 아닌 reason · 빌드 번호는 있을 때만", () => {
  assertEquals(iconPushData("2.1.0", "123"), { reason: ICON_PUSH_REASON, version: "2.1.0", build: "123" });
  assertEquals(iconPushData("2.1.0", null), { reason: ICON_PUSH_REASON, version: "2.1.0" });
  assertEquals((ICON_PUSH_REASON as string) === "release_note", false);
});

Deno.test("테이블 없음 오류 판별", () => {
  assertEquals(isMissingTable({ code: "42P01" }), true);
  assertEquals(isMissingTable({ code: "PGRST205" }), true);
  assertEquals(isMissingTable({ code: "23505" }), false);
  assertEquals(isMissingTable(null), false);
});

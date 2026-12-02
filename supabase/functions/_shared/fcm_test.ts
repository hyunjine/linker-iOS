// `_shared/fcm.ts` 단위 테스트 (#178). 실행: `deno test supabase/functions/_shared/`
//
// 네트워크 · DB 없이 fetch 와 supabase 클라이언트를 가짜로 바꿔 대상 선택 · 스테일 정리 · 폴백만 확인한다.

import { assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import {
  type DbClient,
  type FcmContext,
  isStaleTargetError,
  selectDevices,
  selectTarget,
  sendToDevice,
} from "./fcm.ts";

/** 가짜 supabase 가 기록하는 DB 호출 한 건. */
interface DbOp {
  op: "select" | "delete" | "update";
  values?: unknown;
  filters: string[];
}

/**
 * 호출을 기록하는 가짜 supabase. select 결과는 `selectResults` 를 순서대로 돌려준다.
 *
 * @param selectResults select 호출마다 돌려줄 `{ data, error }`.
 */
function fakeDb(selectResults: { data?: unknown; error?: { code: string; message: string } | null }[] = []) {
  const ops: DbOp[] = [];
  const client: DbClient = {
    from(_table: string) {
      const make = (op: DbOp["op"], values?: unknown, result?: unknown) => {
        const rec: DbOp = { op, values, filters: [] };
        ops.push(rec);
        // deno-lint-ignore no-explicit-any
        const q: any = {
          eq: (c: string, v: unknown) => (rec.filters.push(`${c}=eq.${v}`), q),
          in: (c: string, v: unknown[]) => (rec.filters.push(`${c}=in.${v.join(",")}`), q),
          is: (c: string, v: unknown) => (rec.filters.push(`${c}=is.${v}`), q),
          then: (resolve: (v: unknown) => void) => resolve(result ?? { data: null, error: null }),
        };
        return q;
      };
      return {
        select: (cols: string) => make("select", cols, selectResults.shift() ?? { data: [], error: null }),
        delete: () => make("delete"),
        update: (v: unknown) => make("update", v),
      };
    },
  };
  return { client, ops };
}

/**
 * 순서대로 응답하는 가짜 fetch. 보낸 메시지 본문을 기록한다.
 *
 * @param responses 호출마다 돌려줄 `[status, body]`.
 */
function fakeFetch(responses: [number, string][]) {
  const sent: Record<string, unknown>[] = [];
  const impl = ((_url: string, init?: RequestInit) => {
    sent.push(JSON.parse(String(init?.body)).message);
    const [status, body] = responses.shift() ?? [200, "{}"];
    return Promise.resolve(new Response(body, { status }));
  }) as typeof fetch;
  return { impl, sent };
}

const UNREGISTERED = JSON.stringify({ error: { status: "UNREGISTERED", message: "gone" } });
const MESSAGE = { notification: { title: "t", body: "b" }, data: { reason: "x" } };
const LOG = { prefix: "[test]" };

function ctx(db: DbClient, f: typeof fetch): FcmContext {
  return { accessToken: "at", projectId: "p", supabase: db, fetch: f };
}

Deno.test("selectTarget: fid 우선, 없으면 token, 둘 다 없으면 null", () => {
  assertEquals(selectTarget({ fcm_token: "T", fid: "F" }), { kind: "fid", value: "F" });
  assertEquals(selectTarget({ fcm_token: "T", fid: null }), { kind: "token", value: "T" });
  assertEquals(selectTarget({ fcm_token: "T" }), { kind: "token", value: "T" });
  assertEquals(selectTarget({ fcm_token: null, fid: "F" }), { kind: "fid", value: "F" });
  assertEquals(selectTarget({ fcm_token: " ", fid: "" }), null);
});

Deno.test("isStaleTargetError: 기존 판정 유지", () => {
  assertEquals(isStaleTargetError(404, UNREGISTERED), true);
  assertEquals(isStaleTargetError(400, '{"error":{"status":"INVALID_ARGUMENT"}}'), true);
  assertEquals(isStaleTargetError(500, UNREGISTERED), false);
  assertEquals(isStaleTargetError(403, '{"error":{"status":"SENDER_ID_MISMATCH"}}'), false);
});

Deno.test("token row → message.token, payload 그대로", async () => {
  const { client, ops } = fakeDb();
  const f = fakeFetch([[200, "{}"]]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: "T" }, MESSAGE, LOG);
  assertEquals(r.ok, true);
  assertEquals(f.sent, [{ ...MESSAGE, token: "T" }]);
  assertEquals(ops.length, 0);
});

Deno.test("fid row → message.fid 만 (token 필드 없음)", async () => {
  const { client } = fakeDb();
  const f = fakeFetch([[200, "{}"]]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: "T", fid: "F" }, MESSAGE, LOG);
  assertEquals(r.ok, true);
  assertEquals(f.sent, [{ ...MESSAGE, fid: "F" }]);
});

Deno.test("스테일 token → 그 token row 삭제 (기존 동작)", async () => {
  const { client, ops } = fakeDb();
  const f = fakeFetch([[404, UNREGISTERED]]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: "T" }, MESSAGE, LOG);
  assertEquals(r.ok, false);
  if (!r.ok) assertEquals(r.reason, "UNREGISTERED: gone");
  assertEquals(ops, [{ op: "delete", values: undefined, filters: ["fcm_token=eq.T"] }]);
});

Deno.test("스테일 fid + token 있음 → fid 정리 후 token 으로 재발송", async () => {
  const { client, ops } = fakeDb();
  const f = fakeFetch([[404, UNREGISTERED], [200, "{}"]]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: "T", fid: "F" }, MESSAGE, LOG);
  assertEquals(r, { ok: true, target: { kind: "token", value: "T" } });
  assertEquals(f.sent, [{ ...MESSAGE, fid: "F" }, { ...MESSAGE, token: "T" }]);
  assertEquals(ops, [
    { op: "delete", values: undefined, filters: ["fid=eq.F", "fcm_token=is.null"] },
    { op: "update", values: { fid: null }, filters: ["fid=eq.F"] },
  ]);
});

Deno.test("스테일 fid + token 없음 → row 삭제, 재발송 없음", async () => {
  const { client, ops } = fakeDb();
  const f = fakeFetch([[404, UNREGISTERED]]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: null, fid: "F" }, MESSAGE, LOG);
  assertEquals(r.ok, false);
  assertEquals(f.sent.length, 1);
  assertEquals(ops[0], { op: "delete", values: undefined, filters: ["fid=eq.F", "fcm_token=is.null"] });
});

Deno.test("일시 오류 (500) → 정리 · 재발송 없음", async () => {
  const { client, ops } = fakeDb();
  const f = fakeFetch([[500, '{"error":{"status":"INTERNAL"}}']]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: "T", fid: "F" }, MESSAGE, LOG);
  assertEquals(r.ok, false);
  assertEquals(f.sent.length, 1);
  assertEquals(ops.length, 0);
});

Deno.test("대상 없음 → 발송 안 함", async () => {
  const { client } = fakeDb();
  const f = fakeFetch([]);
  const r = await sendToDevice(ctx(client, f.impl), { fcm_token: null, fid: null }, MESSAGE, LOG);
  assertEquals(r.ok, false);
  assertEquals(f.sent.length, 0);
});

Deno.test("selectDevices: fid 포함 조회", async () => {
  const rows = [{ user_id: "u", fcm_token: "T", fid: "F" }];
  const { client, ops } = fakeDb([{ data: rows, error: null }]);
  const got = await selectDevices(client, ["user_id", "fcm_token"], (q) => q.in("user_id", ["u"]));
  assertEquals(got, rows);
  assertEquals(ops, [{ op: "select", values: "user_id, fcm_token, fid", filters: ["user_id=in.u"] }]);
});

Deno.test("selectDevices: fid 컬럼 없음 (42703) → fid 없이 재조회", async () => {
  const rows = [{ fcm_token: "T" }];
  const { client, ops } = fakeDb([
    { data: null, error: { code: "42703", message: "column user_devices.fid does not exist" } },
    { data: rows, error: null },
  ]);
  const got = await selectDevices(client, ["fcm_token"], (q) => q.eq("platform", "ios"));
  assertEquals(got, rows);
  assertEquals(ops.map((o) => o.values), ["fcm_token, fid", "fcm_token"]);
  assertEquals(ops[1].filters, ["platform=eq.ios"]);
});

Deno.test("selectDevices: 다른 오류는 그대로 throw", async () => {
  const { client } = fakeDb([{ data: null, error: { code: "42501", message: "denied" } }]);
  let thrown = false;
  try {
    await selectDevices(client, ["fcm_token"]);
  } catch {
    thrown = true;
  }
  assertEquals(thrown, true);
});

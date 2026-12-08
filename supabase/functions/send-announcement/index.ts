// Supabase Edge Function: send-announcement
//
// 관리자 콘솔(#261) 에서 호출하는 공지 푸시 발송 함수.
// 요청 유저의 JWT 를 검증하고, 함수 안에서도 admin uid 화이트리스트를 다시 확인한 뒤
// (브라우저 우회 방지) user_devices 에 등록된 기기 (FID 우선, 없으면 FCM 토큰) 전체에 병렬로 v1 push 를 쏜다.
//
// 필요한 Supabase Secrets:
//   FCM_PROJECT_ID              — Firebase 프로젝트 ID
//   FCM_SERVICE_ACCOUNT_JSON    — Firebase Admin 서비스 계정 JSON (문자열)
//   ADMIN_UIDS                  — 관리자 auth uid 콤마 구분 리스트 (예: "uuid1,uuid2")
//
// Request body:
//   { "title": string, "body": string, "userIds": string[] | "all" }
//
// Response:
//   200 { "sent": <n>, "failed": <n>, "errors": [{ "userId": "...", "reason": "..." }] }
//   400 유효성 실패
//   401 세션 없음 · JWT 무효
//   403 관리자 아님
//   500 예기치 못한 서버 오류

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { fcmContextFromEnv, selectDevices, sendToDevice } from "../_shared/fcm.ts";

interface RequestBody {
  title?: string;
  body?: string;
  userIds?: string[] | "all";
}

interface SendError {
  userId: string;
  reason: string;
}

// 브라우저 관리자 콘솔(gh-pages) + 로컬 개발 도메인 허용. 다른 sibling 함수들은 브라우저에서
// 직접 호출되지 않지만 이 함수는 웹앱이 호출하므로 CORS 프리플라이트가 필요.
const ALLOWED_ORIGINS = new Set<string>([
  "https://hyunjine.github.io",
  "http://localhost:8080",
  "http://localhost:3000",
  "http://127.0.0.1:8080",
  "http://127.0.0.1:3000",
]);

/** 요청 Origin 이 화이트리스트에 있으면 그대로, 아니면 첫 번째 허용치를 반환. */
function corsHeaders(req: Request): HeadersInit {
  const origin = req.headers.get("origin") ?? "";
  const allowOrigin = ALLOWED_ORIGINS.has(origin) ? origin : "https://hyunjine.github.io";
  // CORS 스펙: `Allow-Credentials: true` 와 `*` 는 함께 못 씀 → credentials 모드 사용 SDK 를 위해
  // credentials 는 켜 두고, 헤더는 supabase-kt / ktor 이 실제로 쓰는 것 + Postgrest-family SDK 가
  // 붙일 수 있는 것을 총망라해 명시. `*` 로 열지 않는다.
  //
  // 또한 iOS Safari 는 preflight 응답을 최대 10분 캐시해 정책이 바뀌어도 낡은 응답을 계속 재사용,
  // "Fail to fetch" 로 이어짐 (#293). `Max-Age: 0` 으로 캐시 자체를 무력화.
  return {
    "Access-Control-Allow-Origin": allowOrigin,
    "Access-Control-Allow-Credentials": "true",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    // supabase-kt Functions.invoke 는 요청마다 `x-region: any` 를 붙인다
    // (`X_REGION_HEADER = "x-region"`, `FunctionRegion.ANY`). #293 에서 이걸
    // `x-supabase-region` 으로 잘못 화이트리스트해 preflight 가 조용히 실패,
    // 브라우저가 실제 POST 를 차단해 `TypeError: Failed to fetch` 로 돌아왔음.
    "Access-Control-Allow-Headers": [
      "authorization",
      "apikey",
      "content-type",
      "accept",
      "prefer",
      "content-profile",
      "accept-profile",
      "x-client-info",
      "x-supabase-api-version",
      "x-region",
      "range",
    ].join(", "),
    "Access-Control-Max-Age": "0",
    "Vary": "Origin",
  };
}

/** JSON 응답 헬퍼 — CORS 헤더 자동 부착. */
function jsonResponse(req: Request, status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...corsHeaders(req) },
  });
}

/**
 * 공지 push 메시지 (대상 필드 제외). 대상 (`fid` | `token`) 은 `sendToDevice` 가 채운다.
 *
 * @param title 알림 제목.
 * @param body 알림 본문.
 * @return FCM v1 `Message` 본문.
 */
function announcementMessage(title: string, body: string): Record<string, unknown> {
  return {
    notification: { title, body },
    data: { reason: "announcement" },
    apns: {
      payload: {
        aps: { sound: "default", "content-available": 1 },
      },
    },
    android: { priority: "HIGH", notification: { sound: "default" } },
  };
}

/** ADMIN_UIDS env 를 파싱해 Set 으로 반환. 공백 · 빈 항목 제거. */
function loadAdminUids(): Set<string> {
  const raw = Deno.env.get("ADMIN_UIDS") ?? "";
  return new Set(
    raw
      .split(",")
      .map((s) => s.trim())
      .filter((s) => s.length > 0),
  );
}


/** 알림 내역 (#303) 한 줄. `public.notifications` 컬럼과 1:1. */
interface NotificationRecord {
  kind: "partner" | "reminder" | "announcement" | "update";
  title: string;
  body: string;
  scheduleId?: string | null;
  /** 재시도 중복 방지 키. 있으면 (user_id, dedupe_key) 충돌 시 무시. */
  dedupeKey?: string | null;
}

/**
 * 수신자별로 알림 내역을 남긴다 (#303). 기록 실패는 로그만 남기고 삼킨다 — 푸시 발송을 막지 않기 위함.
 *
 * @param supabase service role 클라이언트.
 * @param userIds 수신자 user id 목록 (device 가 없어도 기록).
 * @param record 기록할 내용.
 */
async function recordNotifications(
  supabase: ReturnType<typeof createClient>,
  userIds: string[],
  record: NotificationRecord,
): Promise<void> {
  const uniqueIds = [...new Set(userIds)];
  if (uniqueIds.length === 0) return;
  const rows = uniqueIds.map((userId) => ({
    user_id: userId,
    kind: record.kind,
    title: record.title,
    body: record.body,
    schedule_id: record.scheduleId ?? null,
    dedupe_key: record.dedupeKey ?? null,
  }));
  try {
    const { error } = record.dedupeKey
      ? await supabase
        .from("notifications")
        .upsert(rows, { onConflict: "user_id,dedupe_key", ignoreDuplicates: true })
      : await supabase.from("notifications").insert(rows);
    if (error) {
      console.error(`[notifications] 기록 실패 kind=${record.kind} users=${uniqueIds.length} ${error.message}`);
    }
  } catch (e) {
    console.error(`[notifications] 기록 예외 kind=${record.kind}`, e);
  }
}

serve(async (req) => {
  // CORS preflight.
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders(req) });
  }
  if (req.method !== "POST") {
    return jsonResponse(req, 405, { error: "method_not_allowed" });
  }

  try {
    // 1. 요청자 JWT 검증. anon key 로 클라이언트를 만들고 Authorization 헤더로 getUser 조회.
    const authHeader = req.headers.get("authorization") ?? "";
    const jwt = authHeader.replace(/^Bearer\s+/i, "").trim();
    if (!jwt) {
      return jsonResponse(req, 401, { error: "missing_authorization" });
    }
    const authClient = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: `Bearer ${jwt}` } } },
    );
    const { data: userData, error: userErr } = await authClient.auth.getUser(jwt);
    if (userErr || !userData?.user) {
      console.error("[announcement] JWT 검증 실패", userErr?.message);
      return jsonResponse(req, 401, { error: "invalid_jwt" });
    }
    const callerUid = userData.user.id;

    // 2. 관리자 화이트리스트 재검증 (브라우저 우회 방지).
    const adminUids = loadAdminUids();
    if (adminUids.size === 0) {
      console.error("[announcement] ADMIN_UIDS env 가 비어있음 — 배포 설정 확인");
      return jsonResponse(req, 403, { error: "admin_not_configured" });
    }
    if (!adminUids.has(callerUid)) {
      console.warn(`[announcement] 관리자 아님 uid=${callerUid}`);
      return jsonResponse(req, 403, { error: "not_admin" });
    }

    // 3. 요청 파싱 · 유효성.
    let payload: RequestBody;
    try {
      payload = (await req.json()) as RequestBody;
    } catch {
      return jsonResponse(req, 400, { error: "invalid_json" });
    }
    const title = (payload.title ?? "").trim();
    const body = (payload.body ?? "").trim();
    if (!title || !body) {
      return jsonResponse(req, 400, { error: "title_or_body_empty" });
    }
    const userIds = payload.userIds;
    if (userIds !== "all" && !Array.isArray(userIds)) {
      return jsonResponse(req, 400, { error: "invalid_user_ids" });
    }
    if (Array.isArray(userIds) && userIds.length === 0) {
      return jsonResponse(req, 400, { error: "empty_user_ids" });
    }

    // 4. 대상 device 조회 (service role 로 RLS 우회).
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );
    // 알림 내역 (#303) — "all" 이면 전체 유저. device 없는 유저도 기록.
    let recipientIds: string[];
    if (userIds === "all") {
      const { data: users, error: uErr } = await supabase.from("users").select("id");
      if (uErr) throw uErr;
      recipientIds = (users ?? []).map((u: { id: string }) => u.id);
    } else {
      recipientIds = userIds;
    }
    await recordNotifications(supabase, recipientIds, { kind: "announcement", title, body });

    const devices = await selectDevices(
      supabase,
      ["user_id", "fcm_token", "platform"],
      (q) => (userIds === "all" ? q : q.in("user_id", userIds)),
    );

    if (devices.length === 0) {
      return jsonResponse(req, 200, { sent: 0, failed: 0, errors: [] });
    }

    // 5. FCM access token 발급.
    const fcm = await fcmContextFromEnv(supabase);

    // 6. 병렬 발송. per-device 실패는 throw 하지 않고 errors[] 에 축적.
    const rows = devices;
    const message = announcementMessage(title, body);
    const results = await Promise.allSettled(
      rows.map((dev) =>
        sendToDevice(fcm, dev, message, { prefix: "[announcement]" })
          .then((r) => ({ userId: dev.user_id ?? "", result: r })),
      ),
    );

    let sent = 0;
    let failed = 0;
    const errors: SendError[] = [];
    for (let i = 0; i < results.length; i++) {
      const r = results[i];
      const row = rows[i];
      if (r.status === "fulfilled") {
        if (r.value.result.ok) {
          sent++;
        } else {
          failed++;
          errors.push({ userId: row.user_id ?? "", reason: r.value.result.reason });
        }
      } else {
        failed++;
        const reason = r.reason instanceof Error ? r.reason.message : String(r.reason);
        console.error(`[announcement] 예외 user_id=${row.user_id} ${reason}`);
        errors.push({ userId: row.user_id ?? "", reason });
      }
    }

    console.log(
      `[announcement] 완료 sent=${sent} failed=${failed} total=${rows.length} admin=${callerUid}`,
    );
    return jsonResponse(req, 200, { sent, failed, errors });
  } catch (e) {
    console.error("[announcement] error", e);
    return jsonResponse(req, 500, { error: String(e) });
  }
});

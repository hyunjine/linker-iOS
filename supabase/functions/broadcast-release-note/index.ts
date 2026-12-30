// Supabase Edge Function: broadcast-release-note
//
// TestFlight 빌드 처리 완료 시 `asc-webhook` 함수가 자동 호출 (#395).
// 폴백으로 GitHub Actions `release-broadcast.yml` (workflow_dispatch) 수동 호출 (#380).
// 전체 유저의 user_devices (FID 우선, 없으면 fcm_token) 를 조회해 "🚨긴급🚨 / 새 버전 v{version} 이 …" 문구로
// FCM v1 push 를 병렬 발송한다.
//
// 인증 정책 (send-announcement 와 다름):
//   - 관리자 JWT 대신 shared secret 헤더 (`x-release-broadcast-secret`) 로 인증.
//     워크플로는 관리자 세션이 없고, 브라우저에서 호출되지도 않으므로 CORS 불필요.
//   - 헤더 값은 Supabase Secret `RELEASE_BROADCAST_SECRET` 과 일치해야 통과.
//     타이밍 공격 방지를 위해 문자열 길이 · 각 바이트를 상수 시간으로 비교.
//
// 관측 · idempotency (#300 후속):
//   - 진입 즉시 request_id (uuid) 발급 → 모든 로그 라인에 `rid=<uuid>` 로 붙여
//     워크플로 stdout · 함수 로그 · public.release_broadcasts 감사 테이블을 삼중 상관.
//   - `public.release_broadcasts.version` 이 PK 라 같은 버전 재호출은 기존 결과 idempotent 반환.
//     `completed_at IS NULL` (in-flight · 이전 실패) 이면 재시도로 간주하고 발송 재실행.
//   - 각 stage 진입 · 종료마다 `[release-note][STAGE] …` prefix 로그 → Supabase Logs Explorer 에서
//     stage 별 필터가 그대로 통한다.
//
// 앱 아이콘 교체 빌드 (#611):
//   - 아이콘 교체 (`upload-app-icon`) 빌드는 버전 이름이 같아 위 version PK 에 막혀 알림이 없었다.
//   - asc-webhook 이 `buildUploadId` 를 함께 넘기고, 버전 알림이 이미 끝난 버전이면 `app_icon_broadcasts` 에서
//     대기 중인 (아직 빌드에 연결 안 된 · 24시간 이내) 아이콘 업로드를 이 빌드로 가져간다 (build_upload_id 기록).
//     가져간 게 있으면 "🎨 앱 아이콘이 바뀌었어요" push 를 보내고, 없으면 기존처럼 IDEMPOTENT_SKIP.
//   - 중복 방지는 빌드 단위 — 같은 buildUploadId 로 이미 완료된 row 가 있으면 재발송하지 않는다.
//     완료 전 (도중 실패) 이면 재시도로 보고 다시 보낸다 (release_broadcasts 와 같은 정책).
//   - 판정 로직은 `rebuild.ts` (테스트: `deno test supabase/functions/broadcast-release-note/`).
//
// 필요한 Supabase Secrets:
//   FCM_PROJECT_ID              — Firebase 프로젝트 ID
//   FCM_SERVICE_ACCOUNT_JSON    — Firebase Admin 서비스 계정 JSON (문자열)
//   RELEASE_BROADCAST_SECRET    — 워크플로 → 함수 인증용 shared secret
//   SUPABASE_URL                — 감사 테이블 접근용 (플랫폼이 자동 주입)
//   SUPABASE_SERVICE_ROLE_KEY   — 감사 테이블 · user_devices 접근용 (플랫폼 자동 주입)
//
// Request body:
//   { "version": string, "source"?: "workflow" | "manual" | "asc-webhook",   // 예: "1.4.2"
//     "buildUploadId"?: string, "buildNumber"?: string }                   // asc-webhook 만 (#611)
//
// Response:
//   200 { requestId, version, sent, failed, devicesTotal, alreadyBroadcasted, errors[] }
//       아이콘 교체 빌드면 `kind: "app_icon"` · `buildUploadId` 가 더 붙는다.
//   400 유효성 실패 (invalid_json · invalid_version)
//   401 secret 헤더 없음/불일치
//   500 예기치 못한 서버 오류 (secret env 미설정 · DB 예외 등)

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { type DeviceRow, type FcmContext, fcmContextFromEnv, selectDevices, sendToDevice } from "../_shared/fcm.ts";
import {
  ICON_HISTORY_BODY,
  ICON_HISTORY_TITLE,
  ICON_PUSH_BODY,
  ICON_PUSH_TITLE,
  type IconBroadcastRow,
  iconDedupeKey,
  iconPendingSince,
  iconPushData,
  isMissingTable,
  rebuildAction,
} from "./rebuild.ts";

interface RequestBody {
  version?: string;
  source?: BroadcastSource;
  /** ASC buildUpload id (asc-webhook 만). 아이콘 교체 빌드의 중복 방지 키 (#611). */
  buildUploadId?: string;
  /** 빌드 번호 (CFBundleVersion). 기록 · 로그용. */
  buildNumber?: string;
}

type BroadcastSource = "workflow" | "manual" | "asc-webhook";
const SOURCES: readonly BroadcastSource[] = ["workflow", "manual", "asc-webhook"];

interface SendError {
  userId: string;
  reason: string;
}

interface AuditRow {
  version: string;
  request_id: string;
  started_at?: string;
  completed_at?: string | null;
  devices_total?: number | null;
  sent?: number | null;
  failed?: number | null;
  errors?: SendError[] | null;
  source?: string;
}

const NOTIFICATION_TITLE = "🚨긴급🚨";
const AUDIT_TABLE = "release_broadcasts";

/** 스키마 타입 없이 쓰는 service role 클라이언트 (send-photo-push 와 같은 방식). */
// deno-lint-ignore no-explicit-any
type Db = SupabaseClient<any, "public", any>;
/** 아이콘 교체 업로드 · 빌드별 알림 감사 테이블 (#611). */
const ICON_TABLE = "app_icon_broadcasts";

// 짧은 stage 별 prefix 로그. Supabase Logs Explorer 에서 `[release-note][STAGE]` grep 이 통한다.
function stageLog(rid: string, stage: string, msg = "") {
  console.log(`[release-note][${stage}] rid=${rid}${msg ? ` ${msg}` : ""}`);
}
function stageWarn(rid: string, stage: string, msg = "") {
  console.warn(`[release-note][${stage}] rid=${rid}${msg ? ` ${msg}` : ""}`);
}
function stageErr(rid: string, stage: string, msg = "") {
  console.error(`[release-note][${stage}] rid=${rid}${msg ? ` ${msg}` : ""}`);
}

/**
 * 배포된 marketing version 을 받아 push 본문을 만든다.
 * @param version 예: "1.4.2"
 */
function buildBody(version: string): string {
  return `새 버전 v ${version}이 출시되었어요! 업데이트하고 출시 노트를 확인해 보세요!`;
}

/**
 * 타이밍 공격 방지 문자열 비교. 길이 다르면 즉시 false.
 * @param a 사용자 입력 (헤더 값)
 * @param b 기대값 (env)
 */
function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

/**
 * 배포 알림 push 메시지 (대상 필드 제외). 대상 (`fid` | `token`) 은 `sendToDevice` 가 채운다.
 *
 * @param title 알림 제목.
 * @param body 알림 본문.
 * @param data 클라이언트에 넘길 data payload (`reason` · `version` …).
 * @return FCM v1 `Message` 본문.
 */
function broadcastMessage(title: string, body: string, data: Record<string, string>): Record<string, unknown> {
  return {
    notification: { title, body },
    data,
    apns: {
      payload: {
        aps: { sound: "default", "content-available": 1 },
      },
    },
    android: { priority: "HIGH", notification: { sound: "default" } },
  };
}

/** JSON 응답 헬퍼. */
function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

// semver X.Y.Z (선택적으로 pre-release/build) — 워크플로가 넘기는 값 형식과 맞춘다.
// release.yml 은 순수 semver 만 강제하지만 함수도 방어적으로 재검증.
const VERSION_REGEX = /^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.\-]+)?$/;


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
  supabase: Db,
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

/** 전체 기기 발송 결과. */
interface SendSummary {
  devicesTotal: number;
  sent: number;
  failed: number;
  errors: SendError[];
}

/**
 * 전체 user_devices 에 같은 메시지를 병렬 발송한다. 기기별 실패는 throw 하지 않고 errors[] 에 쌓는다.
 * 기기 조회 · FCM access token 발급 실패는 throw — 호출부가 감사 row 를 미완료로 남겨 재시도 여지를 둔다.
 *
 * @param supabase service role 클라이언트.
 * @param rid 요청 id (로그 상관용).
 * @param message 대상 필드를 뺀 FCM `Message`.
 * @return 발송 집계. 기기가 없으면 FCM 토큰도 받지 않고 0 건으로 돌려준다.
 */
async function sendToAllDevices(
  supabase: Db,
  rid: string,
  message: Record<string, unknown>,
): Promise<SendSummary> {
  // 전체 user_devices 조회 (service role 로 RLS 우회).
  let devices: DeviceRow[];
  try {
    devices = await selectDevices(supabase, ["user_id", "fcm_token", "platform"]);
  } catch (e) {
    const msg = e instanceof Error ? e.message : (e as { message?: string })?.message ?? String(e);
    stageErr(rid, "DEVICES_QUERY_FAIL", `err=${msg}`);
    throw e;
  }
  stageLog(rid, "DEVICES_FETCHED", `count=${devices.length}`);

  if (devices.length === 0) {
    stageWarn(rid, "DEVICES_EMPTY");
    return { devicesTotal: 0, sent: 0, failed: 0, errors: [] };
  }

  // FCM access token 발급.
  let fcm: FcmContext;
  try {
    fcm = await fcmContextFromEnv(supabase);
    stageLog(rid, "FCM_TOKEN_OK");
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    stageErr(rid, "FCM_TOKEN_FAIL", `err=${msg}`);
    // 토큰 획득 실패는 발송 전면 실패. 감사 row 는 completed_at 없이 두어 재시도 여지 유지.
    throw e;
  }

  // 병렬 발송. per-device 실패는 throw 하지 않고 errors[] 축적.
  stageLog(rid, "FCM_SEND_START", `devices=${devices.length}`);
  const results = await Promise.allSettled(
    devices.map((dev) =>
      sendToDevice(fcm, dev, message, { prefix: `[release-note] rid=${rid}` })
        .then((r) => ({ userId: dev.user_id ?? "", result: r })),
    ),
  );

  let sent = 0;
  let failed = 0;
  const errors: SendError[] = [];
  for (let i = 0; i < results.length; i++) {
    const r = results[i];
    const row = devices[i];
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
      stageErr(rid, "FCM_SEND_EXCEPTION", `user_id=${row.user_id} err=${reason}`);
      errors.push({ userId: row.user_id ?? "", reason });
    }
  }

  stageLog(rid, "FCM_SEND_DONE", `sent=${sent} failed=${failed} total=${devices.length}`);
  return { devicesTotal: devices.length, sent, failed, errors };
}

/**
 * 전체 유저 id 목록 (알림 내역 기록용). 조회 실패는 로그만 남기고 null.
 *
 * @param supabase service role 클라이언트.
 * @param rid 요청 id.
 * @return user id 목록. 실패면 null.
 */
async function allUserIds(supabase: Db, rid: string): Promise<string[] | null> {
  const { data: users, error } = await supabase.from("users").select("id");
  if (error) {
    stageErr(rid, "HISTORY_USERS_FAIL", `err=${error.message}`);
    return null;
  }
  return (users ?? []).map((u: { id: string }) => u.id);
}

/**
 * 버전 알림이 이미 끝난 버전의 새 빌드 처리 (#611). 대기 중인 아이콘 업로드가 있으면 아이콘 교체 알림을 보내고,
 * 없으면 기존 IDEMPOTENT_SKIP 응답을 돌려준다.
 *
 * @param supabase service role 클라이언트.
 * @param rid 요청 id.
 * @param version 빌드의 버전 이름.
 * @param buildUploadId ASC buildUpload id. 없으면 판정 없이 skip.
 * @param buildNumber 빌드 번호 (기록 · 로그용).
 * @param audit 이 버전의 완료된 release_broadcasts row.
 * @return HTTP 응답.
 */
async function handleRebuild(
  supabase: Db,
  rid: string,
  version: string,
  buildUploadId: string | null,
  buildNumber: string | null,
  audit: AuditRow,
): Promise<Response> {
  const versionSkip = () => {
    stageLog(
      rid,
      "IDEMPOTENT_SKIP",
      `version=${version} originalRid=${audit.request_id} completedAt=${audit.completed_at}` +
        (buildUploadId ? ` buildUploadId=${buildUploadId} build=${buildNumber ?? "-"} (대기 중인 아이콘 업로드 없음)` : ""),
    );
    return jsonResponse(200, {
      requestId: rid,
      originalRequestId: audit.request_id,
      version,
      sent: audit.sent ?? 0,
      failed: audit.failed ?? 0,
      devicesTotal: audit.devices_total ?? 0,
      alreadyBroadcasted: true,
      errors: audit.errors ?? [],
    });
  };
  if (!buildUploadId) return versionSkip();

  // 1. 이 빌드로 이미 가져간 아이콘 업로드가 있는지 (웹훅 재전송 · 이전 시도 실패).
  const claimed = await supabase
    .from(ICON_TABLE)
    .select("commit_sha, build_upload_id, request_id, completed_at, devices_total, sent, failed, errors")
    .eq("build_upload_id", buildUploadId);
  if (claimed.error) {
    // 마이그레이션 적용 전 (함수만 먼저 배포) 이면 테이블이 없다 → 기존 동작 (skip) 으로.
    if (isMissingTable(claimed.error)) {
      stageWarn(rid, "ICON_TABLE_MISSING", `err=${claimed.error.message}`);
      return versionSkip();
    }
    stageErr(rid, "ICON_SELECT_FAIL", `err=${claimed.error.message}`);
    return jsonResponse(500, { error: "icon_lookup_failed", requestId: rid, detail: claimed.error.message });
  }
  const claimedRows = (claimed.data ?? []) as (IconBroadcastRow & Omit<AuditRow, "version" | "request_id">)[];
  const action = rebuildAction(buildUploadId, claimedRows);
  stageLog(rid, "ICON_ACTION", `action=${action} buildUploadId=${buildUploadId} claimed=${claimedRows.length}`);

  if (action === "icon_done") {
    const done = claimedRows.find((r) => r.completed_at)!;
    stageLog(rid, "ICON_IDEMPOTENT_SKIP", `buildUploadId=${buildUploadId} originalRid=${done.request_id}`);
    return jsonResponse(200, {
      requestId: rid,
      originalRequestId: done.request_id,
      kind: "app_icon",
      version,
      buildUploadId,
      sent: done.sent ?? 0,
      failed: done.failed ?? 0,
      devicesTotal: done.devices_total ?? 0,
      alreadyBroadcasted: true,
      errors: done.errors ?? [],
    });
  }

  // 2. 처음 보는 빌드면 대기 중인 아이콘 업로드를 이 빌드로 가져간다. 조건부 update 한 문장이라
  //    다른 빌드와 동시에 와도 한 업로드는 한 빌드에만 붙는다.
  if (action === "icon_claim") {
    const claim = await supabase
      .from(ICON_TABLE)
      .update({
        build_upload_id: buildUploadId,
        build_version: version,
        build_number: buildNumber,
        request_id: rid,
        claimed_at: new Date().toISOString(),
      })
      .is("build_upload_id", null)
      .gte("created_at", iconPendingSince(new Date()))
      .select("commit_sha");
    if (claim.error) {
      stageErr(rid, "ICON_CLAIM_FAIL", `err=${claim.error.message}`);
      return jsonResponse(500, { error: "icon_claim_failed", requestId: rid, detail: claim.error.message });
    }
    const shas = (claim.data ?? []).map((r: { commit_sha: string }) => r.commit_sha);
    if (shas.length === 0) return versionSkip();
    stageLog(rid, "ICON_CLAIMED", `buildUploadId=${buildUploadId} commits=${shas.join(",")}`);
  } else {
    stageWarn(rid, "ICON_RETRY", `buildUploadId=${buildUploadId} originalRid=${claimedRows[0].request_id}`);
  }

  // 3. 알림 내역 (#303) — 빌드 단위 dedupe_key 라 재시도해도 한 번만 남는다.
  const userIds = await allUserIds(supabase, rid);
  if (userIds) {
    await recordNotifications(supabase, userIds, {
      kind: "update",
      title: ICON_HISTORY_TITLE,
      body: ICON_HISTORY_BODY,
      dedupeKey: iconDedupeKey(buildUploadId),
    });
    stageLog(rid, "HISTORY_RECORDED", `users=${userIds.length}`);
  }

  // 4. 발송 → 감사 row 완료 기록. 발송 도중 throw 면 completed_at 이 비어 다음 재전송이 icon_retry 로 다시 보낸다.
  const summary = await sendToAllDevices(
    supabase,
    rid,
    broadcastMessage(ICON_PUSH_TITLE, ICON_PUSH_BODY, iconPushData(version, buildNumber)),
  );
  const patch = await supabase
    .from(ICON_TABLE)
    .update({
      completed_at: new Date().toISOString(),
      devices_total: summary.devicesTotal,
      sent: summary.sent,
      failed: summary.failed,
      errors: summary.errors,
    })
    .eq("build_upload_id", buildUploadId);
  if (patch.error) {
    stageErr(rid, "ICON_PATCH_FAIL", `err=${patch.error.message}`);
  } else {
    stageLog(rid, "ICON_PATCH_OK");
  }

  stageLog(
    rid,
    "COMPLETE",
    `kind=app_icon version=${version} build=${buildNumber ?? "-"} sent=${summary.sent} failed=${summary.failed} total=${summary.devicesTotal}`,
  );
  return jsonResponse(200, {
    requestId: rid,
    kind: "app_icon",
    version,
    buildUploadId,
    sent: summary.sent,
    failed: summary.failed,
    devicesTotal: summary.devicesTotal,
    alreadyBroadcasted: false,
    errors: summary.errors,
  });
}

serve(async (req) => {
  // 진입 즉시 request_id 를 뽑아 모든 stage 로그 · 감사 row 에 사용.
  const rid = crypto.randomUUID();

  if (req.method !== "POST") {
    stageWarn(rid, "METHOD_REJECT", `method=${req.method}`);
    return jsonResponse(405, { error: "method_not_allowed", requestId: rid });
  }

  stageLog(rid, "INVOKE");

  try {
    // 1. Shared secret 인증. 워크플로만 호출하므로 CORS/JWT 없음.
    const expected = Deno.env.get("RELEASE_BROADCAST_SECRET") ?? "";
    if (!expected) {
      stageErr(rid, "SECRET_ENV_MISSING");
      return jsonResponse(500, { error: "secret_not_configured", requestId: rid });
    }
    const provided = req.headers.get("x-release-broadcast-secret") ?? "";
    if (!provided || !constantTimeEqual(provided, expected)) {
      stageWarn(rid, "SECRET_INVALID", `provided_len=${provided.length}`);
      return jsonResponse(401, { error: "invalid_secret", requestId: rid });
    }
    stageLog(rid, "SECRET_OK");

    // 2. 요청 파싱 · 유효성.
    let payload: RequestBody;
    try {
      payload = (await req.json()) as RequestBody;
    } catch {
      stageWarn(rid, "PAYLOAD_JSON_INVALID");
      return jsonResponse(400, { error: "invalid_json", requestId: rid });
    }
    const version = (payload.version ?? "").trim();
    if (!version || !VERSION_REGEX.test(version)) {
      stageWarn(rid, "PAYLOAD_VERSION_INVALID", `version=${version || "(empty)"}`);
      return jsonResponse(400, { error: "invalid_version", requestId: rid });
    }
    const source: BroadcastSource =
      payload.source && SOURCES.includes(payload.source) ? payload.source : "workflow";
    const buildUploadId = typeof payload.buildUploadId === "string" ? payload.buildUploadId.trim() || null : null;
    const buildNumber = typeof payload.buildNumber === "string" ? payload.buildNumber.trim() || null : null;
    stageLog(
      rid,
      "PAYLOAD_OK",
      `version=${version} source=${source} buildUploadId=${buildUploadId ?? "-"} build=${buildNumber ?? "-"}`,
    );

    // 3. 감사 테이블 접근용 클라이언트. service role 로 RLS 우회.
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // 3a. Idempotency 체크 · in-flight 표식.
    //   - 완료 (completed_at != null) 면 버전 알림은 재발송하지 않는다. 아이콘 교체 빌드인지만 본다 (#611).
    //   - 진행 중 (completed_at == null) 이면 이전 시도가 도중 실패 → 재시도로 진행하되
    //     기존 row 의 request_id 를 그대로 유지 (감사 연속성).
    //   - 없으면 새로 insert.
    const audit = await supabase
      .from(AUDIT_TABLE)
      .select("*")
      .eq("version", version)
      .maybeSingle<AuditRow>();
    if (audit.error) {
      stageErr(rid, "AUDIT_SELECT_FAIL", `err=${audit.error.message}`);
      // 감사 조회 실패는 fatal 로 취급 — 발송 자체는 가능해 보이지만 idempotency 를 보장 못 하면
      // 워크플로 재실행 시 중복 발송 리스크가 큼.
      return jsonResponse(500, {
        error: "audit_lookup_failed",
        requestId: rid,
        detail: audit.error.message,
      });
    }

    if (audit.data?.completed_at) {
      return await handleRebuild(supabase, rid, version, buildUploadId, buildNumber, audit.data);
    }

    // in-flight row 없으면 새로 insert (request_id 유지 목적).
    // conflict 시 기존 row 유지 · 이번 rid 는 로그만 사용.
    const auditRid = audit.data?.request_id ?? rid;
    if (!audit.data) {
      const ins = await supabase
        .from(AUDIT_TABLE)
        .insert({
          version,
          request_id: rid,
          source,
        });
      if (ins.error) {
        stageErr(rid, "AUDIT_INSERT_FAIL", `err=${ins.error.message}`);
        return jsonResponse(500, {
          error: "audit_insert_failed",
          requestId: rid,
          detail: ins.error.message,
        });
      }
      stageLog(rid, "AUDIT_INSERT_OK", `version=${version}`);
    } else {
      stageWarn(
        rid,
        "AUDIT_RETRY",
        `version=${version} originalRid=${auditRid} startedAt=${audit.data.started_at}`,
      );
    }

    const title = NOTIFICATION_TITLE;
    const body = buildBody(version);

    // 3b. 알림 내역 (#303) — 전체 유저에게 기록. 푸시 제목 ("🚨긴급🚨") 대신 내역에선 버전을 제목으로.
    //     재시도 (in-flight) 로 여기가 다시 실행돼도 dedupe_key 로 한 번만 남는다.
    {
      const userIds = await allUserIds(supabase, rid);
      if (userIds) {
        await recordNotifications(
          supabase,
          userIds,
          {
            kind: "update",
            title: `v${version} 업데이트`,
            body: "새 버전이 출시되었어요. 업데이트하고 출시 노트를 확인해 보세요!",
            dedupeKey: `release:${version}`,
          },
        );
        stageLog(rid, "HISTORY_RECORDED", `users=${userIds.length}`);
      }
    }

    // 4~6. 전체 기기 조회 → FCM access token → 병렬 발송.
    const summary = await sendToAllDevices(
      supabase,
      rid,
      broadcastMessage(title, body, { reason: "release_note", version }),
    );

    // 7. 감사 row 완료 기록 (기기 0 대도 완료로 남긴다).
    const patch = await supabase
      .from(AUDIT_TABLE)
      .update({
        completed_at: new Date().toISOString(),
        devices_total: summary.devicesTotal,
        sent: summary.sent,
        failed: summary.failed,
        errors: summary.errors,
      })
      .eq("version", version);
    if (patch.error) {
      stageErr(rid, "AUDIT_PATCH_FAIL", `err=${patch.error.message}`);
      // 발송은 성공했지만 감사 갱신 실패 — 응답에는 실제 결과 담아 200 반환 (idempotency 는
      // 완료 판정이 없어 다음 재시도 시 재발송이 될 수 있음. 이 편이 조용히 누락되는 것보다 안전).
    } else {
      stageLog(rid, "AUDIT_PATCH_OK");
    }

    stageLog(
      rid,
      "COMPLETE",
      `version=${version} sent=${summary.sent} failed=${summary.failed} total=${summary.devicesTotal}`,
    );
    return jsonResponse(200, {
      requestId: rid,
      version,
      sent: summary.sent,
      failed: summary.failed,
      devicesTotal: summary.devicesTotal,
      alreadyBroadcasted: false,
      errors: summary.errors,
    });
  } catch (e) {
    const msg = e instanceof Error ? e.message : String(e);
    stageErr(rid, "UNCAUGHT", msg);
    return jsonResponse(500, { error: msg, requestId: rid });
  }
});

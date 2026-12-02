// FCM HTTP v1 발송 공용 모듈 (#178).
//
// 5개 Edge Function (send-announcement · send-schedule-push · send-widget-refresh ·
// send-outlook-sync-push · broadcast-release-note) 에 복붙돼 있던 OAuth · 발송 · 스테일 정리를 모았다.
//
// 대상 선택: `user_devices.fid` (Firebase Installation ID) 가 있으면 `message.fid`, 없으면 `message.token`.
//   - FCM HTTP v1 `projects.messages` 의 target union 에 `fid` 가 있고 `token` 은 deprecated.
//   - 1.x 앱 · FID 등록을 켜지 않은 기기는 fcm_token 만 있으므로 지금처럼 token 으로 간다.
//
// 스테일 정리 (기존 동작 유지): 404 · 400 이면서 본문에 UNREGISTERED · INVALID_ARGUMENT 면 무효로 본다.
//   - token 무효 → 그 token 을 가진 row 삭제 (기존과 동일).
//   - fid 무효   → 토큰 없는 row 는 삭제, 토큰도 있는 row 는 fid 만 비운 뒤 같은 메시지를 token 으로 한 번 더 보낸다.
//
// `_` 로 시작하는 디렉터리라 단독 함수로 배포되지 않는다. 사용하는 함수 배포 시 CLI 가 함께 번들한다.

import { create as jwtCreate, getNumericDate } from "https://deno.land/x/djwt@v3.0.2/mod.ts";

/** Firebase Admin 서비스 계정 JSON 중 필요한 필드. */
export interface ServiceAccount {
  client_email: string;
  private_key: string;
  project_id: string;
}

/** 발송에 필요한 `user_devices` 컬럼. `fid` 는 마이그레이션 전이면 조회되지 않아 undefined. */
export interface DeviceRow {
  user_id?: string;
  fcm_token: string | null;
  fid?: string | null;
  platform?: string;
}

/** 실제 발송 대상. */
export type FcmTarget = { kind: "fid"; value: string } | { kind: "token"; value: string };

/** 발송 결과. 실패 사유는 FCM 응답에서 뽑은 대표 코드 (`UNREGISTERED: …` 등). */
export type SendResult =
  | { ok: true; target: FcmTarget }
  | { ok: false; target: FcmTarget | null; status: number; reason: string };

/**
 * `user_devices` 조회용 최소 인터페이스. 테스트에서 가짜를 넣을 수 있도록 supabase-js 타입에 묶지 않는다.
 */
// deno-lint-ignore no-explicit-any
export type DbClient = { from: (table: string) => any };

/** 발송 컨텍스트. */
export interface FcmContext {
  accessToken: string;
  projectId: string;
  supabase: DbClient;
  /** 테스트용 fetch 주입. 기본 globalThis.fetch. */
  fetch?: typeof fetch;
}

/** 로그 옵션. */
export interface SendLogOptions {
  /** 로그 prefix. 예: `[announcement]`. */
  prefix: string;
  /** true 면 토큰 · FID 앞부분도 로그에 남기지 않는다 (outlook-sync 정책). */
  redact?: boolean;
}

const DEVICES_TABLE = "user_devices";

/**
 * 기기 row 에서 발송 대상을 고른다. FID 우선, 없으면 토큰. 둘 다 없으면 null.
 *
 * @param device `user_devices` row.
 * @return 발송 대상.
 */
export function selectTarget(device: DeviceRow): FcmTarget | null {
  const fid = device.fid?.trim();
  if (fid) return { kind: "fid", value: fid };
  const token = device.fcm_token?.trim();
  if (token) return { kind: "token", value: token };
  return null;
}

/**
 * FCM 응답이 "대상이 더 이상 유효하지 않음" 인지. 기존 5개 함수의 판정과 동일.
 *
 * @param status HTTP status.
 * @param body 응답 본문.
 */
export function isStaleTargetError(status: number, body: string): boolean {
  if (status !== 404 && status !== 400) return false;
  return body.includes("UNREGISTERED") || body.includes("INVALID_ARGUMENT");
}

/**
 * FCM 응답 본문에서 대표 에러 코드를 뽑는다. 파싱 실패면 `http_<status>`.
 *
 * @param status HTTP status.
 * @param body 응답 본문.
 */
export function extractReason(status: number, body: string): string {
  try {
    const parsed = JSON.parse(body) as { error?: { status?: string; message?: string } };
    const code = parsed.error?.status ?? "";
    const msg = parsed.error?.message ?? "";
    if (code || msg) return `${code || `http_${status}`}${msg ? `: ${msg}` : ""}`;
  } catch {
    // JSON 아님 → 폴백.
  }
  return `http_${status}`;
}

/**
 * 로그용 대상 표기. redact 면 종류만.
 *
 * @param target 발송 대상.
 * @param redact 값 숨김 여부.
 */
export function describeTarget(target: FcmTarget | null, redact = false): string {
  if (!target) return "target=none";
  return redact ? `${target.kind}=…` : `${target.kind}=${target.value.substring(0, 12)}…`;
}

let cachedAccessToken: { token: string; expiresAt: number } | null = null;

/**
 * FCM v1 발송용 OAuth2 access token (1시간, 인스턴스 내 캐시).
 *
 * @param serviceAccount Firebase Admin 서비스 계정.
 * @return access token.
 */
export async function getFcmAccessToken(serviceAccount: ServiceAccount): Promise<string> {
  const now = Date.now();
  if (cachedAccessToken && cachedAccessToken.expiresAt > now + 60_000) {
    return cachedAccessToken.token;
  }

  const pkcs8 = await importPkcs8(serviceAccount.private_key);
  const claims = {
    iss: serviceAccount.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: getNumericDate(0),
    exp: getNumericDate(60 * 60),
  };
  const jwt = await jwtCreate({ alg: "RS256", typ: "JWT" }, claims, pkcs8);

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  if (!res.ok) {
    throw new Error(`OAuth2 token 교환 실패 ${res.status}: ${await res.text()}`);
  }
  const data = (await res.json()) as { access_token: string; expires_in: number };
  cachedAccessToken = { token: data.access_token, expiresAt: now + data.expires_in * 1000 };
  return data.access_token;
}

/**
 * PEM PKCS#8 문자열을 WebCrypto CryptoKey (RS256) 로 파싱.
 *
 * @param pem 서비스 계정 private_key 원문.
 */
async function importPkcs8(pem: string): Promise<CryptoKey> {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "")
    .replace(/\s+/g, "");
  const der = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
  return await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
}

/**
 * env (`FCM_PROJECT_ID` · `FCM_SERVICE_ACCOUNT_JSON`) 로 발송 컨텍스트를 만든다.
 *
 * @param supabase service role 클라이언트 (스테일 정리용).
 */
export async function fcmContextFromEnv(supabase: DbClient): Promise<FcmContext> {
  const projectId = Deno.env.get("FCM_PROJECT_ID")!;
  const sa = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT_JSON")!) as ServiceAccount;
  const accessToken = await getFcmAccessToken(sa);
  return { accessToken, projectId, supabase };
}

/**
 * `user_devices` 를 조회한다. 요청한 컬럼에 `fid` 를 덧붙이고, 아직 마이그레이션 전이라 컬럼이 없으면
 * (PostgREST `42703`) `fid` 없이 다시 조회해 토큰 발송을 그대로 유지한다 — 함수 배포와 마이그레이션 승인
 * 순서가 바뀌어도 발송이 끊기지 않게.
 *
 * @param supabase service role 클라이언트.
 * @param columns `fid` 를 제외한 조회 컬럼. 예: `["user_id", "fcm_token", "platform"]`.
 * @param apply 필터 적용 (`(q) => q.in("user_id", ids)` 등).
 * @return 기기 row 목록.
 */
export async function selectDevices(
  supabase: DbClient,
  columns: string[],
  // deno-lint-ignore no-explicit-any
  apply: (query: any) => any = (q) => q,
): Promise<DeviceRow[]> {
  const base = columns.filter((c) => c !== "fid");
  const first = await apply(supabase.from(DEVICES_TABLE).select([...base, "fid"].join(", ")));
  if (!first.error) return (first.data ?? []) as DeviceRow[];
  if (first.error.code !== "42703") throw first.error;
  console.warn(`[fcm] user_devices.fid 컬럼 없음 — 토큰만으로 발송 (마이그레이션 적용 전)`);
  const legacy = await apply(supabase.from(DEVICES_TABLE).select(base.join(", ")));
  if (legacy.error) throw legacy.error;
  return (legacy.data ?? []) as DeviceRow[];
}

/**
 * 무효 대상 정리.
 *   - token: 그 토큰의 row 삭제 (기존과 동일).
 *   - fid: 토큰 없는 row 는 삭제, 토큰 있는 row 는 fid 만 비운다.
 *
 * @param supabase service role 클라이언트.
 * @param target 무효로 판정된 대상.
 * @param log 로그 옵션.
 */
async function cleanupStale(supabase: DbClient, target: FcmTarget, log: SendLogOptions) {
  const label = describeTarget(target, log.redact);
  if (target.kind === "token") {
    const { error } = await supabase.from(DEVICES_TABLE).delete().eq("fcm_token", target.value);
    if (error) console.error(`${log.prefix} 스테일 토큰 삭제 실패 ${label} ${error.message}`);
    else console.log(`${log.prefix} 스테일 토큰 삭제 완료 ${label}`);
    return;
  }
  const del = await supabase
    .from(DEVICES_TABLE)
    .delete()
    .eq("fid", target.value)
    .is("fcm_token", null);
  if (del.error) console.error(`${log.prefix} 스테일 FID row 삭제 실패 ${label} ${del.error.message}`);
  const clear = await supabase.from(DEVICES_TABLE).update({ fid: null }).eq("fid", target.value);
  if (clear.error) console.error(`${log.prefix} 스테일 FID 비우기 실패 ${label} ${clear.error.message}`);
  if (!del.error && !clear.error) console.log(`${log.prefix} 스테일 FID 정리 완료 ${label}`);
}

/**
 * 한 기기에 FCM v1 메시지를 보낸다. 대상 필드 (`fid` | `token`) 는 여기서 채운다.
 *
 * @param ctx 발송 컨텍스트.
 * @param device 대상 기기 row.
 * @param message 대상 필드를 뺀 FCM `Message` (notification · data · apns · android …).
 * @param log 로그 옵션.
 * @return 발송 결과. 예외는 던지지 않고 네트워크 오류만 그대로 전파한다.
 */
export async function sendToDevice(
  ctx: FcmContext,
  device: DeviceRow,
  message: Record<string, unknown>,
  log: SendLogOptions,
): Promise<SendResult> {
  const target = selectTarget(device);
  if (!target) {
    console.error(`${log.prefix} 발송 대상 없음 (fcm_token · fid 모두 비어 있음)`);
    return { ok: false, target: null, status: 0, reason: "no_target" };
  }
  const doFetch = ctx.fetch ?? fetch;
  const res = await doFetch(
    `https://fcm.googleapis.com/v1/projects/${ctx.projectId}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${ctx.accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ message: { ...message, [target.kind]: target.value } }),
    },
  );
  const label = describeTarget(target, log.redact);
  if (res.ok) {
    await res.body?.cancel();
    console.log(`${log.prefix} FCM 성공 ${label}`);
    return { ok: true, target };
  }
  const text = await res.text();
  console.error(`${log.prefix} FCM 실패 ${label} ${res.status}: ${text}`);
  if (isStaleTargetError(res.status, text)) {
    await cleanupStale(ctx.supabase, target, log);
    // FID 가 무효지만 같은 row 에 토큰이 남아 있으면 이번 메시지는 토큰으로 한 번 더 시도.
    if (target.kind === "fid" && device.fcm_token?.trim()) {
      return sendToDevice(ctx, { ...device, fid: null }, message, log);
    }
  }
  return { ok: false, target, status: res.status, reason: extractReason(res.status, text) };
}

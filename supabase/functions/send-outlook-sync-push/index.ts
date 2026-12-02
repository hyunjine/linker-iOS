// Supabase Edge Function: send-outlook-sync-push (#420)
//
// pg_cron 이 30분마다 (KST 01:00~05:59 제외) 이 함수를 호출 (migration `pg_cron_outlook_sync_push` 참조).
// Outlook 연동한 유저 (`users.outlook_connected_at IS NOT NULL`) 의 기기에 silent / data push 를 보내
// 앱을 백그라운드에서 잠깐 깨움 → 앱이 기존 Outlook 재택 sync (`OutlookBackgroundSync`) 를 실행.
//
// 왜 서버가 직접 Outlook 을 읽지 않나:
//  - 재택 일정은 다른 사람 (팀) 소유의 공유 캘린더 `TeamAIVN` 에 있다. Microsoft Graph 변경 알림
//    (subscription) 은 delegated 권한으로 남의 공유 캘린더를 구독할 수 없고, application 권한
//    (Calendars.Read 전사) 은 받을 수 없다. MSAL refresh_token 도 기기 Keychain · 암호화 저장소에만 있다.
//  - 그래서 서버는 "깨우기" 만 하고, 실제 Graph 조회 · upsert 는 기기의 기존 sync 가 한다.
//
// 메시지 형태 (data: { type: "outlook_sync" }):
//  - iOS: silent push — `apns-push-type: background` · `apns-priority: 5` · `content-available: 1`,
//    notification 없음 (send-widget-refresh 와 동일). 30분 뒤엔 다음 push 가 오므로 25분 지나면 만료.
//  - Android: data-only 메시지 (notification 없음) · priority normal · ttl 25분. high 는 표시 알림
//    없이 반복되면 FCM 이 강등하므로 쓰지 않는다. Doze 중이면 다음 maintenance window 에 도착.
//
// 인증: verify_jwt = false (config.toml). 대신 shared secret 헤더 `x-outlook-sync-secret` 이
//   Supabase Secret `OUTLOOK_SYNC_PUSH_SECRET` 과 일치해야 통과. cron 은 Vault 의
//   `outlook_sync_push_secret` 를 읽어 헤더로 보낸다.
//
// 필요한 Supabase Secrets:
//   FCM_PROJECT_ID              — Firebase 프로젝트 ID
//   FCM_SERVICE_ACCOUNT_JSON    — Firebase Admin 서비스 계정 JSON (문자열)
//   OUTLOOK_SYNC_PUSH_SECRET    — cron → 함수 인증용 shared secret (Vault `outlook_sync_push_secret` 와 같은 값)
//
// 응답:
//   200 { users, sent, failed, total }
//   401 secret 헤더 없음/불일치
//   500 secret env 미설정 · DB 예외 등
//
// 로그에는 카운트만 남긴다. FCM 토큰 · FID 는 앞부분조차 남기지 않는다 (`redact`).

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { type DeviceRow, fcmContextFromEnv, selectDevices, sendToDevice } from "../_shared/fcm.ts";

const LOG = "[outlook-sync-push]";

/** 다음 cron (30분 뒤) 전에 만료 — 오래 밀린 push 가 한꺼번에 몰려 오지 않도록. */
const MESSAGE_TTL_SECONDS = 25 * 60;

// ────────── 발송 ──────────

/**
 * 플랫폼별 깨우기 메시지. notification 필드를 채우지 않아 iOS · Android 모두 사용자에게 보이지 않는다.
 *
 * 대상 필드 (`fid` | `token`) 는 `sendToDevice` 가 채운다.
 *
 * @param platform `user_devices.platform` (`ios` | `android`).
 */
function buildMessage(platform: string): Record<string, unknown> {
  const data = { type: "outlook_sync" };
  if (platform === "ios") {
    const expiration = Math.floor(Date.now() / 1000) + MESSAGE_TTL_SECONDS;
    return {
      data,
      apns: {
        headers: {
          "apns-push-type": "background",
          "apns-priority": "5",
          "apns-expiration": String(expiration),
          "apns-collapse-id": "outlook_sync",
        },
        payload: { aps: { "content-available": 1 } },
      },
    };
  }
  return {
    data,
    android: {
      priority: "normal",
      ttl: `${MESSAGE_TTL_SECONDS}s`,
      collapse_key: "outlook_sync",
    },
  };
}

/** 길이가 달라도 바로 false 를 내지 않는 문자열 비교 (timing 차이 최소화). */
function safeEqual(a: string, b: string): boolean {
  const max = Math.max(a.length, b.length);
  let diff = a.length ^ b.length;
  for (let i = 0; i < max; i++) {
    diff |= (a.charCodeAt(i) || 0) ^ (b.charCodeAt(i) || 0);
  }
  return diff === 0;
}

function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

serve(async (req) => {
  try {
    // 1. Shared secret 인증. cron (pg_net) 만 호출하므로 JWT 없음.
    const expected = Deno.env.get("OUTLOOK_SYNC_PUSH_SECRET") ?? "";
    if (!expected) {
      console.error(`${LOG} OUTLOOK_SYNC_PUSH_SECRET 미설정`);
      return jsonResponse(500, { error: "secret_not_configured" });
    }
    const provided = req.headers.get("x-outlook-sync-secret") ?? "";
    if (!safeEqual(provided, expected)) {
      console.warn(`${LOG} secret 불일치 provided_len=${provided.length}`);
      return jsonResponse(401, { error: "invalid_secret" });
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // 2. Outlook 연동한 유저 → 그 유저들의 기기.
    const { data: users, error: uErr } = await supabase
      .from("users")
      .select("id")
      .not("outlook_connected_at", "is", null);
    if (uErr) throw uErr;
    const userIds = (users ?? []).map((u) => (u as { id: string }).id);
    if (userIds.length === 0) {
      console.log(`${LOG} 연동 유저 없음`);
      return jsonResponse(200, { users: 0, sent: 0, failed: 0, total: 0 });
    }

    const targets: DeviceRow[] = await selectDevices(
      supabase,
      ["fcm_token", "platform"],
      (q) => q.in("user_id", userIds),
    );
    if (targets.length === 0) {
      console.log(`${LOG} users=${userIds.length} 기기 없음`);
      return jsonResponse(200, { users: userIds.length, sent: 0, failed: 0, total: 0 });
    }

    // 3. 발송.
    const fcm = await fcmContextFromEnv(supabase);

    // 무효 대상 (UNREGISTERED · INVALID_ARGUMENT) 은 sendToDevice 가 user_devices 에서 정리한다.
    const results = await Promise.all(
      targets.map((d) =>
        sendToDevice(fcm, d, buildMessage(d.platform ?? ""), {
          prefix: `${LOG} platform=${d.platform}`,
          redact: true,
        }).then((r) => r.ok)
      ),
    );
    const sent = results.filter(Boolean).length;
    const failed = results.length - sent;
    const ios = targets.filter((d) => d.platform === "ios").length;
    console.log(
      `${LOG} users=${userIds.length} devices=${targets.length} (ios=${ios}, android=${targets.length - ios}) sent=${sent} failed=${failed}`,
    );

    return jsonResponse(200, { users: userIds.length, sent, failed, total: targets.length });
  } catch (e) {
    console.error(`${LOG} error`, e);
    return jsonResponse(500, { error: String(e) });
  }
});

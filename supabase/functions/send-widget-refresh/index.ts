// Supabase Edge Function: send-widget-refresh
//
// pg_cron 이 매일 KST 자정에 이 함수를 호출 (migration `pg_cron_widget_refresh` 참조).
// 활성 iOS 디바이스에 Silent Push (content-available: 1, no alert) 를 보내 앱을
// 백그라운드에서 잠깐 깨움 → iOS 가 `didReceiveRemoteNotification` 콜하고,
// LinkerPushBridge 가 WidgetSync.refresh() 실행 → App Group payload 갱신 → 위젯 refresh.
//
// Silent Push 조건 (iOS 13+):
//  - `apns-push-type: background` 헤더 필수
//  - `apns-priority: 5` (background 는 5 만 허용)
//  - APNs payload 에 alert · sound · badge 없음, `content-available: 1` 있음
//  - Firebase v1 API 에선 `message.notification` 자체를 안 채우면 silent 로 취급
//
// Android 는 위젯 refresh 흐름이 iOS 와 달라 이 함수는 iOS 만 대상. Android 는
// WorkManager 기반 별건 이슈.
//
// 필요한 Supabase Secrets:
//   FCM_PROJECT_ID              — Firebase 프로젝트 ID
//   FCM_SERVICE_ACCOUNT_JSON    — Firebase Admin 서비스 계정 JSON (문자열)

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { fcmContextFromEnv, selectDevices, sendToDevice } from "../_shared/fcm.ts";

/**
 * Silent push 메시지 (대상 필드 제외). notification 이 없어 사용자에게 보이지 않는다.
 * 대상 (`fid` | `token`) 은 `sendToDevice` 가 채우고, 무효 대상은 거기서 정리된다
 * (다음 앱 실행 시 새 토큰 · FID upsert).
 */
const SILENT_MESSAGE: Record<string, unknown> = {
  data: { reason: "widget_refresh" },
  apns: {
    headers: {
      "apns-push-type": "background",
      "apns-priority": "5",
    },
    payload: { aps: { "content-available": 1 } },
  },
};

serve(async (_req) => {
  try {
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // 활성 iOS 디바이스 전부 조회. Android 는 위젯 refresh 흐름이 달라 이 함수에선 skip.
    const devices = await selectDevices(supabase, ["fcm_token"], (q) => q.eq("platform", "ios"));
    if (devices.length === 0) {
      return new Response("no ios devices", { status: 200 });
    }

    const fcm = await fcmContextFromEnv(supabase);

    let sent = 0;
    for (const dev of devices) {
      const result = await sendToDevice(fcm, dev, SILENT_MESSAGE, { prefix: "[widget-refresh]" });
      if (result.ok) sent++;
    }

    return new Response(
      JSON.stringify({ sent, total: devices.length }),
      { headers: { "Content-Type": "application/json" }, status: 200 },
    );
  } catch (e) {
    console.error("[widget-refresh] error", e);
    return new Response(String(e), { status: 500 });
  }
});

// Supabase Edge Function: send-photo-push (#526)
//
// public.couple_photos AFTER INSERT 트리거 (tg_couple_photos_notify_insert) 가 pg_net.http_post 로 호출.
// 사진을 올린 사람의 상대방에게 「OO 님이 사진을 추가했어요」 푸시를 보낸다.
//
// 여러 장 묶음 (trailing debounce):
//   앱은 사진을 한 장씩 (장마다 별도 INSERT) 올리므로 statement-level 트리거로는 묶을 수 없다.
//   그래서 호출마다 바로 202 를 돌려주고 (pg_net timeout 과 무관) 백그라운드 (`EdgeRuntime.waitUntil`) 에서
//   DEBOUNCE_MS 만큼 기다린 뒤, 같은 업로더의 더 최근 사진이 있으면 그 사진의 호출에 맡기고 끝낸다.
//   마지막 사진의 호출만 살아남아, 간격 BURST_GAP_MS 이하로 이어진 사진 수를 세어 한 번 보낸다.
//   별도 큐 테이블 · cron 없이 couple_photos 자체를 상태로 쓴다.
//
// 알림 내역 (#303): kind = 'partner' (상대방 활동), dedupe_key = 'photo:<기준 사진 id>'.
//
// 필요한 Supabase Secrets: FCM_PROJECT_ID · FCM_SERVICE_ACCOUNT_JSON (send-schedule-push 와 동일).

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";
import { fcmContextFromEnv, selectDevices, sendToDevice } from "../_shared/fcm.ts";
import {
  currentBurst,
  DEBOUNCE_MS,
  MAX_AGE_MS,
  photoAddedData,
  photoAddedText,
  type PhotoRow,
} from "./photo.ts";

/** Supabase Edge Runtime 전역 — 응답 후에도 백그라운드 작업을 이어 준다. 로컬 실행에선 없을 수 있다. */
declare const EdgeRuntime: { waitUntil(promise: Promise<unknown>): void } | undefined;

interface Payload {
  type: string;
  table?: string;
  record?: { id?: string };
}

/** 트리거 대상 사진 row. */
interface PhotoFull extends PhotoRow {
  couple_id: string;
  uploaded_by: string;
}

/** 스키마 타입 없이 쓰는 service role 클라이언트. */
// deno-lint-ignore no-explicit-any
type Db = SupabaseClient<any, "public", any>;

const PHOTO_COLUMNS = "id, couple_id, uploaded_by, taken_on, created_at";

/**
 * 사진 추가 알림 한 건 처리. 대기 → 묶음 판정 → 내역 기록 → 발송.
 *
 * @param supabase service role 클라이언트.
 * @param photoId 트리거를 일으킨 사진 id.
 */
async function handlePhotoInserted(supabase: Db, photoId: string): Promise<void> {
  // payload 는 id 만 믿고 나머지는 DB 에서 다시 읽는다 (verify_jwt=false 엔드포인트라 위조 방어).
  const { data: photo, error } = await supabase
    .from("couple_photos")
    .select(PHOTO_COLUMNS)
    .eq("id", photoId)
    .maybeSingle<PhotoFull>();
  if (error) throw error;
  if (!photo) {
    console.log(`[photo-push] skip — 사진 없음 id=${photoId}`);
    return;
  }
  if (Date.now() - Date.parse(photo.created_at) > MAX_AGE_MS) {
    console.log(`[photo-push] skip — 오래된 사진 id=${photoId}`);
    return;
  }

  await new Promise((resolve) => setTimeout(resolve, DEBOUNCE_MS));

  // 같은 업로더가 그 뒤에 또 올렸으면 그 호출이 묶음 전체를 알린다.
  const { data: newer, error: nErr } = await supabase
    .from("couple_photos")
    .select("id")
    .eq("couple_id", photo.couple_id)
    .eq("uploaded_by", photo.uploaded_by)
    .gt("created_at", photo.created_at)
    .limit(1);
  if (nErr) throw nErr;
  if (newer && newer.length > 0) {
    console.log(`[photo-push] skip — 뒤에 올린 사진이 이어서 알림 id=${photoId}`);
    return;
  }

  const { data: recent, error: rErr } = await supabase
    .from("couple_photos")
    .select("id, taken_on, created_at")
    .eq("couple_id", photo.couple_id)
    .eq("uploaded_by", photo.uploaded_by)
    .lte("created_at", photo.created_at)
    .order("created_at", { ascending: false })
    .limit(100);
  if (rErr) throw rErr;
  const burst = currentBurst(photo.created_at, (recent ?? []) as PhotoRow[]);
  if (burst.length === 0) {
    console.log(`[photo-push] skip — 묶음 비어 있음 (삭제됨) id=${photoId}`);
    return;
  }

  const { data: recipients, error: mErr } = await supabase
    .from("couple_members")
    .select("user_id")
    .eq("couple_id", photo.couple_id)
    .neq("user_id", photo.uploaded_by);
  if (mErr) throw mErr;
  const targetIds = [...new Set((recipients ?? []).map((r: { user_id: string }) => r.user_id))];
  if (targetIds.length === 0) {
    console.log(`[photo-push] skip — 수신자 없음 couple=${photo.couple_id}`);
    return;
  }

  const { data: actor } = await supabase
    .from("users")
    .select("nickname")
    .eq("id", photo.uploaded_by)
    .maybeSingle<{ nickname: string | null }>();
  const { title, body } = photoAddedText(actor?.nickname ?? "파트너", burst);

  // 알림 내역 (#303). 같은 기준 사진으로 두 번 불려도 한 줄만.
  const { error: hErr } = await supabase
    .from("notifications")
    .upsert(
      targetIds.map((userId) => ({
        user_id: userId,
        kind: "partner",
        title,
        body,
        schedule_id: null,
        dedupe_key: `photo:${photo.id}`,
      })),
      { onConflict: "user_id,dedupe_key", ignoreDuplicates: true },
    );
  if (hErr) console.error(`[photo-push] 알림 내역 기록 실패 ${hErr.message}`);

  const devices = await selectDevices(supabase, ["fcm_token"], (q) => q.in("user_id", targetIds));
  if (devices.length === 0) {
    console.log(`[photo-push] no devices count=${burst.length}`);
    return;
  }
  const fcm = await fcmContextFromEnv(supabase);
  const message = {
    notification: { title, body },
    data: photoAddedData(photo.couple_id, burst),
    apns: { payload: { aps: { sound: "default" } } },
    android: { priority: "HIGH", notification: { sound: "default" } },
  };
  for (const dev of devices) {
    await sendToDevice(fcm, dev, message, { prefix: "[photo-push]" });
  }
  console.log(`[photo-push] sent devices=${devices.length} count=${burst.length}`);
}

serve(async (req) => {
  try {
    const payload: Payload = await req.json();
    const photoId = payload.record?.id;
    if (payload.type !== "INSERT" || !photoId) {
      return new Response(`skipped (${payload.type})`, { status: 200 });
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );
    const work = handlePhotoInserted(supabase, photoId).catch((e) => {
      console.error("[photo-push] error", e);
    });
    if (typeof EdgeRuntime !== "undefined") {
      EdgeRuntime.waitUntil(work);
      return new Response("accepted", { status: 202 });
    }
    await work;
    return new Response("done", { status: 200 });
  } catch (e) {
    console.error("[photo-push] error", e);
    return new Response(String(e), { status: 500 });
  }
});

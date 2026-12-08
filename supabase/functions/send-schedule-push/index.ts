// Supabase Edge Function: send-schedule-push
//
// public.schedules INSERT/UPDATE/DELETE trigger 와 pg_cron send_schedule_start_reminders 가
// pg_net.http_post 로 이 함수를 호출. 정책대로 recipients 를 골라 FCM v1 API 로 발송.
//
// 정책 (#301 v2):
//   INSERT/UPDATE/DELETE → recipients = couple_members - actor_id.
//     (is_private=true 는 트리거에서 이미 스킵되어 여기까지 오지 않음.)
//   START_REMINDER:
//     - owner_kind='us'      → 커플 양쪽 모두
//     - owner_kind='me'      → creator 만
//     - owner_kind='partner' → 파트너 (수신자 관점 me) 만  ※ UI 상 신규 저장 불가, 기존 row 만
//
// 알림 내역 (#303): 발송 전에 수신자마다 public.notifications 에 기록 (device 없어도 기록).
//
// 필요한 Supabase Secrets:
//   FCM_PROJECT_ID              — Firebase 프로젝트 ID
//   FCM_SERVICE_ACCOUNT_JSON    — Firebase Admin 서비스 계정 JSON (문자열)

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { fcmContextFromEnv, selectDevices, sendToDevice } from "../_shared/fcm.ts";

interface Payload {
  type: "INSERT" | "UPDATE" | "DELETE" | "START_REMINDER";
  table: string;
  record: {
    id: string;
    couple_id: string;
    created_by: string;
    title: string;
    start_date: string;
    type: string; // 'task' | 'schedule'
    // 트리거가 실어주는 필드 (INSERT/UPDATE/DELETE).
    actor_id?: string;       // auth.uid() — 이 action 을 일으킨 사용자. 알림에서 제외.
    series_id?: string | null;
    owner_kind?: string;     // 'me' | 'partner' | 'us'
    is_private?: boolean;
    // START_REMINDER 에서만 채워짐 (pg_cron send_schedule_start_reminders).
    start_time?: string;     // 'HH:MM:SS'
    all_day?: boolean;
  };
}

/**
 * 일정 알림 push 메시지 (대상 필드 제외). 대상 (`fid` | `token`) 은 `sendToDevice` 가 채운다.
 *
 * @param title 알림 제목.
 * @param body 알림 본문.
 * @param data 앱으로 넘길 data payload.
 * @return FCM v1 `Message` 본문.
 */
function scheduleMessage(
  title: string,
  body: string,
  data: Record<string, string>,
): Record<string, unknown> {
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

/** "YYYY-MM-DD" → "9월 27일". 파싱 실패면 원문 그대로. */
function formatKoreanDate(iso: string): string {
  const [, m, d] = iso.split("-").map((v) => parseInt(v, 10));
  if (!m || !d) return iso;
  return `${m}월 ${d}일`;
}

/** "HH:MM:SS" → "오전 10:00" 스타일. 파싱 실패면 빈 문자열. */
function formatKoreanClock(hhmmss: string): string {
  const parts = hhmmss.split(":");
  if (parts.length < 2) return "";
  const h = parseInt(parts[0], 10);
  const m = parseInt(parts[1], 10);
  if (Number.isNaN(h) || Number.isNaN(m)) return "";
  const ampm = h < 12 ? "오전" : "오후";
  const h12 = h === 0 ? 12 : h > 12 ? h - 12 : h;
  return `${ampm} ${h12}:${String(m).padStart(2, "0")}`;
}

/**
 * INSERT / UPDATE / DELETE 알림.
 *
 * 규칙 (수신자 관점 정책, #301):
 *   - is_private=true 는 트리거에서 이미 걸러져 여기까지 안 옴 (defense-in-depth 로 재확인).
 *   - recipients = couple_members - actor_id.
 *     · owner_kind='me': actor=creator=본인이라 자연히 파트너만 남음.
 *     · owner_kind='us': actor 가 어느 쪽이든 반대편만 수신 (자기 액션을 자기 알림으로 다시 받지 않음).
 *     · owner_kind='partner' (legacy): 파트너가 actor 인 케이스가 있어도 동일 규칙.
 *   - actor_id 가 payload 에 없으면 (구 payload 호환) created_by 로 폴백.
 */
async function handleWriteAction(
  payload: Payload,
  supabase: ReturnType<typeof createClient>,
): Promise<Response> {
  const rec = payload.record;
  if (rec.is_private) {
    return new Response("skip (is_private, no recipients)", { status: 200 });
  }
  const actorId = rec.actor_id ?? rec.created_by;

  const { data: recipients, error: rErr } = await supabase
    .from("couple_members")
    .select("user_id")
    .eq("couple_id", rec.couple_id)
    .neq("user_id", actorId);
  if (rErr) throw rErr;
  if (!recipients || recipients.length === 0) {
    return new Response("no recipients", { status: 200 });
  }

  const targetIds = recipients.map((r: { user_id: string }) => r.user_id);

  // Actor 닉네임 조회 — 알림 문구 "OO 님이 …" 에 사용. Actor = 이 액션을 일으킨 사람.
  const { data: actorUser } = await supabase
    .from("users")
    .select("nickname")
    .eq("id", actorId)
    .single();
  const actorName = actorUser?.nickname ?? "파트너";

  const kindLabel = rec.type === "task" ? "할 일" : "일정";
  const actionLabel =
    payload.type === "INSERT" ? "추가" :
    payload.type === "UPDATE" ? "수정" : "삭제";

  // 반복 시리즈 (INSERT 에서만 series_id 실려옴). "OO 님이 반복 일정을 설정했어요" 톤 + 특정 날짜 생략.
  const isRepeatInsert = payload.type === "INSERT" && rec.series_id != null;
  const title = isRepeatInsert
    ? `${actorName} 님이 반복 ${kindLabel}을 설정했어요`
    : `${actorName} 님이 ${kindLabel}을 ${actionLabel}했어요`;
  const body = isRepeatInsert ? rec.title : `${rec.title} · ${rec.start_date}`;

  // 알림 내역 (#303) — device 유무와 무관하게 수신자마다 기록. 날짜는 화면용으로 "9월 27일".
  await recordNotifications(supabase, targetIds, {
    kind: "partner",
    title,
    body: isRepeatInsert ? rec.title : `${rec.title} · ${formatKoreanDate(rec.start_date)}`,
    scheduleId: rec.id,
  });

  const devices = await selectDevices(supabase, ["fcm_token"], (q) => q.in("user_id", targetIds));
  if (devices.length === 0) {
    return new Response("no devices", { status: 200 });
  }

  const fcm = await fcmContextFromEnv(supabase);
  const message = scheduleMessage(title, body, {
    schedule_id: rec.id,
    couple_id: rec.couple_id,
    action: payload.type.toLowerCase(),
  });

  for (const dev of devices) {
    await sendToDevice(fcm, dev, message, { prefix: "[push]" });
  }

  return new Response(
    JSON.stringify({ sent: devices.length, action: payload.type }),
    { headers: { "Content-Type": "application/json" }, status: 200 },
  );
}

/**
 * START_REMINDER — pg_cron 매 분 fire.
 *
 * 규칙:
 *   - owner_kind='us'      → 커플 양쪽 모두 (공동 일정)
 *   - owner_kind='me'      → creator 만 (본인 개인 일정)
 *   - owner_kind='partner' → 파트너 (수신자 관점 me) 만 — legacy, UI 상 신규 저장 불가
 *   - is_private 는 recipient 선택에 영향 없음 (visibility 는 RLS 가 이미 강제).
 */
async function handleStartReminder(
  payload: Payload,
  supabase: ReturnType<typeof createClient>,
): Promise<Response> {
  const rec = payload.record;
  const owner = rec.owner_kind ?? "me";
  const targetIds: string[] = [];

  if (owner === "us") {
    const { data: members, error } = await supabase
      .from("couple_members")
      .select("user_id")
      .eq("couple_id", rec.couple_id);
    if (error) throw error;
    (members ?? []).forEach((m: { user_id: string }) => targetIds.push(m.user_id));
  } else if (owner === "me") {
    targetIds.push(rec.created_by);
  } else if (owner === "partner") {
    const { data: partners, error } = await supabase
      .from("couple_members")
      .select("user_id")
      .eq("couple_id", rec.couple_id)
      .neq("user_id", rec.created_by);
    if (error) throw error;
    (partners ?? []).forEach((p: { user_id: string }) => targetIds.push(p.user_id));
  }

  if (targetIds.length === 0) {
    return new Response("no recipients (owner filter)", { status: 200 });
  }

  const title = (rec.title || "일정").trim();
  let body: string;
  if (rec.type === "task") {
    body = "오늘의 할 일";
  } else if (rec.all_day) {
    body = "오늘 종일";
  } else {
    const timeLabel = formatKoreanClock(rec.start_time ?? "");
    body = timeLabel ? `${timeLabel} 시작` : "곧 시작";
  }

  // 알림 내역 (#303). pg_cron 이 같은 리마인더를 두 번 쏘더라도 한 줄만 남도록 시각까지 키에 포함.
  await recordNotifications(supabase, targetIds, {
    kind: "reminder",
    title,
    body,
    scheduleId: rec.id,
    dedupeKey: `reminder:${rec.id}:${rec.start_date}:${rec.start_time ?? ""}`,
  });

  const devices = await selectDevices(supabase, ["fcm_token"], (q) => q.in("user_id", targetIds));
  if (devices.length === 0) {
    return new Response("no devices for reminder", { status: 200 });
  }

  const fcm = await fcmContextFromEnv(supabase);
  const message = scheduleMessage(title, body, {
    schedule_id: rec.id,
    couple_id: rec.couple_id,
    reason: "start_reminder",
  });

  for (const dev of devices) {
    await sendToDevice(fcm, dev, message, { prefix: "[push]" });
  }
  return new Response(
    JSON.stringify({ sent: devices.length, reason: "start_reminder" }),
    { headers: { "Content-Type": "application/json" }, status: 200 },
  );
}

serve(async (req) => {
  try {
    const payload: Payload = await req.json();
    if (
      payload.type !== "INSERT" &&
      payload.type !== "UPDATE" &&
      payload.type !== "DELETE" &&
      payload.type !== "START_REMINDER"
    ) {
      return new Response(`skipped (${payload.type})`, { status: 200 });
    }

    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    if (payload.type === "START_REMINDER") {
      return await handleStartReminder(payload, supabase);
    }
    return await handleWriteAction(payload, supabase);
  } catch (e) {
    console.error("[push] error", e);
    return new Response(String(e), { status: 500 });
  }
});

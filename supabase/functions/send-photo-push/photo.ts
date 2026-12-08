// send-photo-push 순수 로직 (#526). DB · 네트워크 없이 테스트할 수 있게 index.ts 에서 분리.

/** 연속 업로드를 한 묶음으로 보는 최대 간격 (ms). 이보다 오래 쉬면 새 묶음 → 새 알림. */
export const BURST_GAP_MS = 20_000;

/**
 * 트리거 호출 뒤 묶음 판정까지 기다리는 시간 (ms). `BURST_GAP_MS` 보다 조금 길게 잡아,
 * 간격 안에 들어온 다음 사진이 커밋되어 보일 여유를 둔다 (경계에서 두 번 알리는 것 방지).
 */
export const DEBOUNCE_MS = BURST_GAP_MS + 3_000;

/** 기준 사진이 이보다 오래됐으면 (재전송 · 수동 호출) 알리지 않는다 (ms). */
export const MAX_AGE_MS = 5 * 60_000;

/** 묶음 판정에 필요한 `couple_photos` 컬럼. */
export interface PhotoRow {
  id: string;
  taken_on: string;
  created_at: string;
}

/**
 * 기준 시각 (트리거를 일으킨 사진의 `created_at`) 에서 거꾸로, 간격이 `gapMs` 이하로 이어지는 같은 업로더
 * 사진들 = 이번 묶음. 앞 묶음의 사진은 간격이 벌어진 지점에서 끊기므로 다시 세지 않는다.
 * 기준 사진이 그새 삭제됐어도 직전 사진이 간격 안이면 나머지로 묶음을 만든다.
 *
 * @param anchorCreatedAt 기준 사진의 `created_at`.
 * @param rowsDesc 기준 시각 이하의 같은 업로더 사진 (`created_at` 내림차순).
 * @param gapMs 묶음으로 보는 최대 간격.
 * @return 이번 묶음 (최신순). 없으면 빈 배열.
 */
export function currentBurst(
  anchorCreatedAt: string,
  rowsDesc: PhotoRow[],
  gapMs: number = BURST_GAP_MS,
): PhotoRow[] {
  let prev = Date.parse(anchorCreatedAt);
  if (Number.isNaN(prev)) return [];
  const burst: PhotoRow[] = [];
  for (const row of rowsDesc) {
    const at = Date.parse(row.created_at);
    if (Number.isNaN(at) || prev - at > gapMs) break;
    burst.push(row);
    prev = at;
  }
  return burst;
}

/**
 * "YYYY-MM-DD" → "9월 27일". 파싱 실패면 원문 그대로. send-schedule-push 와 같은 표기.
 *
 * @param iso 날짜 문자열.
 * @return 화면용 날짜.
 */
export function formatKoreanDate(iso: string): string {
  const [, m, d] = iso.split("-").map((v) => parseInt(v, 10));
  if (!m || !d) return iso;
  return `${m}월 ${d}일`;
}

/**
 * 알림 문구. 제목은 일정 알림 톤 (「OO 님이 일정을 수정했어요」) 을 따른다.
 * 본문은 「12월 8일 · 사진 3장」. 날짜가 여러 개면 가장 이른 날짜 + 「외」 (「12월 1일 외 · 사진 3장」).
 *
 * @param actorName 올린 사람 닉네임.
 * @param burst 이번 묶음 사진.
 * @return 제목 · 본문.
 */
export function photoAddedText(actorName: string, burst: PhotoRow[]): { title: string; body: string } {
  const title = `${actorName} 님이 사진을 추가했어요`;
  const dates = [...new Set(burst.map((p) => p.taken_on))].sort();
  let dateLabel = "";
  if (dates.length === 1) dateLabel = formatKoreanDate(dates[0]);
  else if (dates.length > 1) dateLabel = `${formatKoreanDate(dates[0])} 외`;
  const countLabel = `사진 ${burst.length}장`;
  return { title, body: dateLabel ? `${dateLabel} · ${countLabel}` : countLabel };
}

/**
 * 앱으로 넘길 data payload. 1.x 앱 호환을 위해 `type` (1.x 는 `outlook_sync` 여부만 봄) · `schedule_id` 는 쓰지 않고
 * `reason = photo_added` 로 구분한다 — 1.x 는 모르는 reason 을 무시하고 알림만 표시한다.
 *
 * @param coupleId 커플 id.
 * @param burst 이번 묶음 (최신순).
 * @return FCM data (문자열 값만).
 */
export function photoAddedData(coupleId: string, burst: PhotoRow[]): Record<string, string> {
  return {
    reason: "photo_added",
    couple_id: coupleId,
    photo_id: burst[0]?.id ?? "",
    taken_on: burst[0]?.taken_on ?? "",
    count: String(burst.length),
  };
}

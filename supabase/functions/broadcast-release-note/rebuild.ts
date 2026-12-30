// broadcast-release-note 순수 로직 (#611). DB · 네트워크 없이 테스트할 수 있게 index.ts 에서 분리.
//
// 같은 버전 재빌드 (빌드 번호만 증가) 판정:
//   - 버전 알림 (`release_broadcasts`) 이 아직 끝나지 않았으면 → 버전 릴리즈 알림 (기존 동작).
//   - 이미 끝났고 ASC buildUpload id 가 있으면 → 아이콘 교체 빌드인지 본다.
//     `upload-app-icon` 이 머지 직후 `app_icon_broadcasts` 에 남긴 대기 row 가 있을 때만 아이콘 알림을 보낸다.
//     대기 row 가 없으면 (Xcode Cloud 수동 재빌드 등) 지금처럼 알림 없이 끝난다.

/** 아이콘 교체 알림 제목. */
export const ICON_PUSH_TITLE = "🎨 앱 아이콘이 바뀌었어요";
/** 아이콘 교체 알림 본문. */
export const ICON_PUSH_BODY = "업데이트하고 새 아이콘을 확인해 보세요!";
/** 아이콘 교체 알림 내역 (#303) 제목. */
export const ICON_HISTORY_TITLE = "앱 아이콘 변경";
/** 아이콘 교체 알림 내역 (#303) 본문. */
export const ICON_HISTORY_BODY = "앱 아이콘이 바뀌었어요. 업데이트하고 새 아이콘을 확인해 보세요!";
/**
 * 아이콘 교체 push 의 `data.reason`. 앱은 모르는 reason 이면 딥링크 없이 앱만 연다 (`DeepLink(pushData:)`).
 * `release_note` 를 쓰면 탭 시 릴리즈 노트 화면으로 가서 엉뚱한 버전 노트를 보여 주므로 따로 둔다.
 */
export const ICON_PUSH_REASON = "app_icon";

/** 아이콘 업로드 기록이 이 시간 (ms) 안에 빌드로 이어지지 않으면 더는 알리지 않는다. */
export const ICON_PENDING_TTL_MS = 24 * 60 * 60_000;

/** `app_icon_broadcasts` 에서 판정에 쓰는 컬럼. */
export interface IconBroadcastRow {
  commit_sha: string;
  build_upload_id: string | null;
  request_id: string | null;
  completed_at: string | null;
}

/**
 * 버전 알림이 끝난 뒤 들어온 빌드를 어떻게 처리할지.
 *   - `skip`         버전 알림만 이미 끝났고 이 빌드는 아이콘 빌드가 아니거나 판정 불가 (buildUpload id 없음)
 *   - `icon_done`    이 빌드로 아이콘 알림을 이미 보냈다 (웹훅 재전송)
 *   - `icon_retry`   이 빌드로 아이콘 알림을 시작했지만 끝나지 않았다 (이전 시도 도중 실패) → 다시 보낸다
 *   - `icon_claim`   이 빌드로 아직 아무것도 안 했다 → 대기 중인 아이콘 업로드를 가져와 본다
 */
export type RebuildAction = "skip" | "icon_done" | "icon_retry" | "icon_claim";

/**
 * 버전 알림이 끝난 같은 버전 빌드의 처리 방법을 정한다.
 *
 * @param buildUploadId ASC buildUpload id. 수동 · 워크플로 호출이면 없다.
 * @param claimedRows 이 buildUpload id 로 이미 가져간 `app_icon_broadcasts` row.
 * @return 처리 방법.
 */
export function rebuildAction(buildUploadId: string | null, claimedRows: IconBroadcastRow[]): RebuildAction {
  if (!buildUploadId) return "skip";
  if (claimedRows.length === 0) return "icon_claim";
  return claimedRows.some((r) => r.completed_at) ? "icon_done" : "icon_retry";
}

/**
 * 테이블이 아직 없다는 오류인지 (마이그레이션 적용 전 함수만 먼저 배포된 경우).
 * Postgres `42P01` (undefined_table) 또는 PostgREST `PGRST205` (스키마 캐시에 테이블 없음).
 *
 * @param error supabase-js 오류 (`code` 만 본다).
 * @return 테이블 없음 오류면 true.
 */
export function isMissingTable(error: { code?: string } | null | undefined): boolean {
  return error?.code === "42P01" || error?.code === "PGRST205";
}

/**
 * 대기 중인 아이콘 업로드로 인정하는 가장 이른 기록 시각.
 *
 * @param now 기준 시각.
 * @return ISO 8601 문자열 (`created_at >=` 비교용).
 */
export function iconPendingSince(now: Date): string {
  return new Date(now.getTime() - ICON_PENDING_TTL_MS).toISOString();
}

/**
 * 아이콘 교체 알림 내역의 중복 방지 키. 빌드 단위라 같은 빌드는 한 번만, 다른 아이콘 빌드는 각각 남는다.
 *
 * @param buildUploadId ASC buildUpload id.
 * @return `notifications.dedupe_key` 값.
 */
export function iconDedupeKey(buildUploadId: string): string {
  return `app_icon:${buildUploadId}`;
}

/**
 * 아이콘 교체 push 의 data payload. FCM data 는 문자열 값만 허용.
 *
 * @param version 빌드의 버전 이름.
 * @param buildNumber 빌드 번호 (모르면 빈 값은 빼고 보낸다).
 * @return FCM `data`.
 */
export function iconPushData(version: string, buildNumber: string | null): Record<string, string> {
  return {
    reason: ICON_PUSH_REASON,
    version,
    ...(buildNumber ? { build: buildNumber } : {}),
  };
}

// upload-app-icon 순수 로직 (#588). 네트워크 없이 테스트할 수 있게 index.ts 에서 분리.
// 실행: `deno test supabase/functions/upload-app-icon/`

/** 앱 아이콘 한 변 px. iOS 아이콘 원본 규격. */
export const ICON_SIZE = 1024;

/** 업로드 최대 바이트 (5MB). 1024×1024 RGB PNG 는 압축 없이도 ~3MB 라 넉넉하다. */
export const MAX_UPLOAD_BYTES = 5 * 1024 * 1024;

/** 마지막 아이콘 교체 뒤 다음 교체까지 기다려야 하는 시간 (ms). 빌드가 연달아 쌓이는 것을 막는다. */
export const COOLDOWN_MS = 30 * 60_000;

/** 아이콘 교체 PR 의 head 브랜치 접두사. release-check.yml · release.yml 이 이 접두사로 아이콘 PR 을 구분한다. */
export const ICON_BRANCH_PREFIX = "icon/";

/**
 * 아이콘 교체 커밋 메시지에 넣는 trailer. release.yml 이 이 줄로 아이콘 커밋을 알아보고 릴리즈 생성을 건너뛴다.
 * squash 머지 커밋 메시지에도 그대로 넣는다.
 */
export const ICON_COMMIT_TRAILER = "Linker-App-Icon-Upload: true";

/** 아이콘 PR 이 붙는 브랜치. Xcode Cloud 가 이 브랜치 push 로 TestFlight 빌드를 만든다. */
export const BASE_BRANCH = "release";

/** 같은 이미지로 교체할 저장소 경로. AppIcon 3장 (라이트 · 다크 · 틴트) + 스플래시 로고 사본 2장. */
export const ICON_PATHS: readonly string[] = [
  "iosApp/iosApp/Assets.xcassets/AppIcon.appiconset/app-icon-1024.png",
  "iosApp/iosApp/Assets.xcassets/AppIcon.appiconset/app-icon-1024-dark.png",
  "iosApp/iosApp/Assets.xcassets/AppIcon.appiconset/app-icon-1024-tinted.png",
  // 빌드마다 iosApp/scripts/sync_app_logo.sh 가 AppIcon → AppLogo 로 복사하지만, 저장소 사본도 맞춰 둔다
  // (Preview 처럼 그 phase 를 거치지 않는 경로 · 로컬 빌드 뒤 git 변경이 생기지 않도록).
  "iosApp/iosApp/Assets.xcassets/AppLogo.imageset/app-logo.png",
  "iosApp/iosApp/Assets.xcassets/AppLogo.imageset/app-logo-dark.png",
];

/** 최근 교체 여부를 볼 때 쓰는 경로 (AppIcon 라이트 원본). */
export const COOLDOWN_PROBE_PATH = ICON_PATHS[0];

/** PNG 검사 결과. 실패면 사용자에게 보여 줄 한국어 메시지를 함께 준다. */
export type PngCheck =
  | { ok: true }
  | { ok: false; code: string; message: string };

const PNG_SIGNATURE = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

/** PNG color type 2 = RGB (알파 채널 없음). */
const COLOR_TYPE_RGB = 2;

/**
 * 업로드한 바이트가 iOS 앱 아이콘 규격 PNG 인지 검사한다.
 *
 * - PNG 시그니처 · 첫 청크가 IHDR
 * - 1024×1024
 * - 8bit RGB (color type 2) — 알파 채널 없음
 * - `tRNS` 청크 없음 (RGB 라도 투명색을 지정할 수 있다)
 * - 청크 구조가 `IEND` 까지 온전함 (잘린 파일 거부)
 *
 * @param bytes 업로드 본문.
 * @return 통과 여부와 실패 사유.
 */
export function checkIconPng(bytes: Uint8Array): PngCheck {
  if (bytes.length < 8 + 25 || PNG_SIGNATURE.some((b, i) => bytes[i] !== b)) {
    return { ok: false, code: "not_png", message: "PNG 이미지가 아니에요. PNG 파일만 올릴 수 있어요." };
  }
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const ihdrLength = view.getUint32(8);
  if (ihdrLength !== 13 || chunkType(bytes, 12) !== "IHDR") {
    return { ok: false, code: "invalid_png", message: "PNG 파일이 손상됐어요. 다른 이미지로 다시 시도해 주세요." };
  }
  const width = view.getUint32(16);
  const height = view.getUint32(20);
  const bitDepth = bytes[24];
  const colorType = bytes[25];
  if (width !== ICON_SIZE || height !== ICON_SIZE) {
    return {
      ok: false,
      code: "invalid_size",
      message: `아이콘은 ${ICON_SIZE}×${ICON_SIZE} px 이어야 해요. (받은 크기 ${width}×${height})`,
    };
  }
  if (colorType !== COLOR_TYPE_RGB || bitDepth !== 8) {
    return {
      ok: false,
      code: "has_alpha",
      message: "투명 배경 (알파 채널) 이 없는 8bit RGB PNG 만 올릴 수 있어요.",
    };
  }

  // 청크를 끝까지 따라가며 tRNS · 잘림을 확인한다. (길이 4 + 타입 4 + 데이터 + CRC 4)
  let offset = 8;
  while (offset + 12 <= bytes.length) {
    const length = view.getUint32(offset);
    const type = chunkType(bytes, offset + 4);
    const next = offset + 12 + length;
    if (next > bytes.length) break;
    if (type === "tRNS") {
      return { ok: false, code: "has_alpha", message: "투명 영역이 있는 PNG 는 아이콘으로 쓸 수 없어요." };
    }
    if (type === "IEND") return { ok: true };
    offset = next;
  }
  return { ok: false, code: "invalid_png", message: "PNG 파일이 손상됐어요. 다른 이미지로 다시 시도해 주세요." };
}

/**
 * `offset` 부터 4바이트를 ASCII 청크 타입으로 읽는다.
 *
 * @param bytes PNG 바이트.
 * @param offset 청크 타입 시작 위치.
 * @return 청크 타입 문자열 (예: `IHDR`).
 */
function chunkType(bytes: Uint8Array, offset: number): string {
  return String.fromCharCode(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3]);
}

/**
 * 아이콘 PR head 브랜치 이름. 같은 초에 겹치지 않도록 ms 까지 넣는다.
 *
 * @param now 기준 시각.
 * @return `icon/20261216-153012-123` 형식.
 */
export function iconBranchName(now: Date): string {
  const p = (n: number, w = 2) => String(n).padStart(w, "0");
  const stamp = `${now.getUTCFullYear()}${p(now.getUTCMonth() + 1)}${p(now.getUTCDate())}` +
    `-${p(now.getUTCHours())}${p(now.getUTCMinutes())}${p(now.getUTCSeconds())}-${p(now.getUTCMilliseconds(), 3)}`;
  return `${ICON_BRANCH_PREFIX}${stamp}`;
}

/**
 * 아이콘 교체 커밋 메시지. 개인정보를 남기지 않도록 업로더는 user id 만 적는다.
 *
 * @param uploaderId 업로더 auth uid.
 * @return 커밋 메시지 (제목 + 빈 줄 + 본문 + trailer).
 */
export function iconCommitMessage(uploaderId: string): string {
  return [
    `[#588] chore: 앱 아이콘 교체 (업로더 ${uploaderId})`,
    "",
    "앱 내 「앱 아이콘 변경」 에서 올린 이미지로 AppIcon (라이트 · 다크 · 틴트) 과 AppLogo 사본을 교체한다.",
    "release push 로 Xcode Cloud 가 새 TestFlight 빌드를 만든다.",
    "",
    ICON_COMMIT_TRAILER,
  ].join("\n");
}

/**
 * 다음 교체까지 남은 분. 쿨다운이 끝났으면 0.
 *
 * @param lastChangedAt 마지막 아이콘 교체 커밋 시각 (없으면 null).
 * @param now 기준 시각.
 * @param cooldownMs 쿨다운 길이.
 * @return 남은 분 (올림).
 */
export function cooldownRemainingMinutes(
  lastChangedAt: Date | null,
  now: Date,
  cooldownMs: number = COOLDOWN_MS,
): number {
  if (!lastChangedAt) return 0;
  const remaining = lastChangedAt.getTime() + cooldownMs - now.getTime();
  return remaining > 0 ? Math.ceil(remaining / 60_000) : 0;
}

/**
 * Uint8Array → base64. 큰 배열도 콜 스택을 넘지 않게 조각내 변환한다.
 *
 * @param bytes 변환할 바이트.
 * @return base64 문자열.
 */
export function toBase64(bytes: Uint8Array): string {
  let binary = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

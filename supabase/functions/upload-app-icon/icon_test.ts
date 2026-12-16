// upload-app-icon 순수 로직 테스트 (#588). 실행: `deno test supabase/functions/upload-app-icon/`

import { assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import {
  checkIconPng,
  cooldownRemainingMinutes,
  ICON_BRANCH_PREFIX,
  ICON_COMMIT_TRAILER,
  ICON_PATHS,
  iconBranchName,
  iconCommitMessage,
  toBase64,
} from "./icon.ts";

/**
 * 테스트용 PNG 청크 (CRC 는 검사하지 않으므로 0).
 *
 * @param type 청크 타입.
 * @param data 청크 데이터.
 */
function chunk(type: string, data: Uint8Array = new Uint8Array()): Uint8Array {
  const out = new Uint8Array(12 + data.length);
  const view = new DataView(out.buffer);
  view.setUint32(0, data.length);
  for (let i = 0; i < 4; i++) out[4 + i] = type.charCodeAt(i);
  out.set(data, 8);
  return out;
}

/**
 * 헤더만 맞춘 최소 PNG.
 *
 * @param width 가로 px.
 * @param height 세로 px.
 * @param colorType IHDR color type.
 * @param bitDepth IHDR bit depth.
 * @param extra IHDR 와 IEND 사이에 넣을 청크.
 * @param withEnd IEND 를 붙일지.
 */
function png(
  { width = 1024, height = 1024, colorType = 2, bitDepth = 8, extra = [] as Uint8Array[], withEnd = true } = {},
): Uint8Array {
  const ihdr = new Uint8Array(13);
  const view = new DataView(ihdr.buffer);
  view.setUint32(0, width);
  view.setUint32(4, height);
  ihdr[8] = bitDepth;
  ihdr[9] = colorType;
  const parts = [
    new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk("IHDR", ihdr),
    ...extra,
    chunk("IDAT", new Uint8Array([1, 2, 3])),
    ...(withEnd ? [chunk("IEND")] : []),
  ];
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let offset = 0;
  for (const p of parts) {
    out.set(p, offset);
    offset += p.length;
  }
  return out;
}

Deno.test("checkIconPng: 1024 8bit RGB 는 통과", () => {
  assertEquals(checkIconPng(png()), { ok: true });
});

Deno.test("checkIconPng: PNG 가 아니면 not_png", () => {
  const jpeg = new Uint8Array(64);
  jpeg.set([0xff, 0xd8, 0xff]);
  assertEquals(checkIconPng(jpeg).ok, false);
  assertEquals((checkIconPng(jpeg) as { code: string }).code, "not_png");
});

Deno.test("checkIconPng: 크기가 다르면 invalid_size", () => {
  assertEquals((checkIconPng(png({ width: 512, height: 512 })) as { code: string }).code, "invalid_size");
  assertEquals((checkIconPng(png({ height: 1000 })) as { code: string }).code, "invalid_size");
});

Deno.test("checkIconPng: 알파 채널 (RGBA · 16bit) 은 has_alpha", () => {
  assertEquals((checkIconPng(png({ colorType: 6 })) as { code: string }).code, "has_alpha");
  assertEquals((checkIconPng(png({ bitDepth: 16 })) as { code: string }).code, "has_alpha");
});

Deno.test("checkIconPng: tRNS 청크가 있으면 has_alpha", () => {
  const result = checkIconPng(png({ extra: [chunk("tRNS", new Uint8Array(6))] }));
  assertEquals((result as { code: string }).code, "has_alpha");
});

Deno.test("checkIconPng: IEND 없이 잘린 파일은 invalid_png", () => {
  assertEquals((checkIconPng(png({ withEnd: false })) as { code: string }).code, "invalid_png");
});

Deno.test("iconBranchName: icon/ 접두사 + UTC 타임스탬프", () => {
  const name = iconBranchName(new Date(Date.UTC(2026, 11, 16, 3, 4, 5, 6)));
  assertEquals(name, `${ICON_BRANCH_PREFIX}20261216-030405-006`);
});

Deno.test("iconCommitMessage: 제목에 이슈 · 업로더 id, 끝에 trailer", () => {
  const lines = iconCommitMessage("uid-1").split("\n");
  assertEquals(lines[0], "[#588] chore: 앱 아이콘 교체 (업로더 uid-1)");
  assertEquals(lines[lines.length - 1], ICON_COMMIT_TRAILER);
});

Deno.test("cooldownRemainingMinutes: 30분 안이면 남은 분 (올림), 지나면 0", () => {
  const now = new Date(Date.UTC(2026, 11, 16, 12, 0, 0));
  assertEquals(cooldownRemainingMinutes(null, now), 0);
  assertEquals(cooldownRemainingMinutes(new Date(now.getTime() - 10 * 60_000 - 1), now), 20);
  assertEquals(cooldownRemainingMinutes(new Date(now.getTime() - 30 * 60_000), now), 0);
});

Deno.test("ICON_PATHS: AppIcon 3장 + AppLogo 2장", () => {
  assertEquals(ICON_PATHS.filter((p) => p.includes("AppIcon.appiconset")).length, 3);
  assertEquals(ICON_PATHS.filter((p) => p.includes("AppLogo.imageset")).length, 2);
});

Deno.test("toBase64: 큰 배열도 btoa 와 같은 결과", () => {
  const bytes = new Uint8Array(100_000).map((_, i) => i % 251);
  let binary = "";
  for (const b of bytes) binary += String.fromCharCode(b);
  assertEquals(toBase64(bytes), btoa(binary));
});

// upload-app-icon 순수 로직 테스트 (#588). 실행: `deno test supabase/functions/upload-app-icon/`

import { assertEquals } from "https://deno.land/std@0.208.0/assert/mod.ts";
import {
  changedIconPaths,
  checkIconPng,
  type CommitSummary,
  cooldownRemainingMinutes,
  cooldownSince,
  DEFAULT_ICON_REF,
  defaultIconPlan,
  gitBlobSha,
  ICON_BRANCH_PREFIX,
  ICON_COMMIT_TRAILER,
  ICON_DIRECTORIES,
  ICON_PATHS,
  iconBranchName,
  iconCommitMessage,
  isIconUploadCommit,
  lastIconUploadAt,
  parseIconMode,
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

/**
 * 테스트용 `/commits` 항목.
 *
 * @param message 커밋 메시지.
 * @param date committer 시각 (ISO).
 */
function commit(message: string, date: string): CommitSummary {
  return { commit: { message, committer: { date } } };
}

/** #592/#593 squash 머지 커밋과 같은 모양 (제목 + 본문 + trailer). */
const SQUASHED_ICON_MESSAGE = [
  "[#588] chore: 앱 아이콘 교체 (업로더 uid-1) (#593)",
  "",
  "앱 내 「앱 아이콘 변경」 에서 올린 이미지로 AppIcon (라이트 · 다크 · 틴트) 과 AppLogo 사본을 교체한다.",
  "release push 로 Xcode Cloud 가 새 TestFlight 빌드를 만든다.",
  "",
  ICON_COMMIT_TRAILER,
].join("\n");

Deno.test("isIconUploadCommit: trailer 줄이 있는 커밋만", () => {
  assertEquals(isIconUploadCommit(SQUASHED_ICON_MESSAGE), true);
  assertEquals(isIconUploadCommit(iconCommitMessage("uid-1")), true);
  assertEquals(isIconUploadCommit(SQUASHED_ICON_MESSAGE.replaceAll("\n", "\r\n")), true);
  assertEquals(isIconUploadCommit("Merge pull request #577 from hyunjine/develop/v2.0.0\n\nrelease: v2.0.0"), false);
  // 본문 중간에 문자열로만 언급된 경우는 아님
  assertEquals(isIconUploadCommit(`docs: \`${ICON_COMMIT_TRAILER}\` 설명`), false);
});

Deno.test("lastIconUploadAt: 아이콘 커밋 중 가장 늦은 시각, 다른 커밋은 무시", () => {
  const commits = [
    commit("fix: 무언가", "2026-12-16T07:20:00Z"),
    commit(SQUASHED_ICON_MESSAGE, "2026-12-16T07:10:33Z"),
    commit(SQUASHED_ICON_MESSAGE, "2026-12-16T07:10:23Z"),
  ];
  assertEquals(lastIconUploadAt(commits), new Date("2026-12-16T07:10:33Z"));
  // 응답 순서와 무관
  assertEquals(lastIconUploadAt([...commits].reverse()), new Date("2026-12-16T07:10:33Z"));
});

Deno.test("lastIconUploadAt: 아이콘 커밋이 없으면 null (쿨다운 없음)", () => {
  assertEquals(lastIconUploadAt([]), null);
  assertEquals(lastIconUploadAt([commit("Merge pull request #577", "2026-12-16T07:00:00Z")]), null);
  assertEquals(lastIconUploadAt([{ commit: { message: SQUASHED_ICON_MESSAGE, committer: null } }]), null);
});

Deno.test("쿨다운: 같은 이미지를 연달아 올려도 (#592 → #593) 두 번째는 막힌다", () => {
  // #592 머지 10초 뒤 두 번째 업로드. 아이콘 경로가 안 바뀌어도 trailer 로 찾는다.
  const now = new Date("2026-12-16T07:10:33Z");
  const last = lastIconUploadAt([commit(SQUASHED_ICON_MESSAGE, "2026-12-16T07:10:23Z")]);
  assertEquals(cooldownRemainingMinutes(last, now), 30);
});

Deno.test("cooldownSince: 지금부터 30분 전 ISO", () => {
  assertEquals(cooldownSince(new Date("2026-12-16T12:00:00Z")), "2026-12-16T11:30:00.000Z");
});

Deno.test("gitBlobSha: git hash-object 와 같은 값", async () => {
  // `git hash-object /dev/null` · `printf 'hello\\n' | git hash-object --stdin`
  assertEquals(await gitBlobSha(new Uint8Array()), "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391");
  assertEquals(
    await gitBlobSha(new TextEncoder().encode("hello\n")),
    "ce013625030ba8dba906f756967f9e9ca394464a",
  );
});

Deno.test("changedIconPaths: 모두 같으면 빈 배열 (icon_unchanged)", () => {
  const current = new Map(ICON_PATHS.map((p) => [p, "aaa"]));
  assertEquals(changedIconPaths(current, "aaa"), []);
});

Deno.test("changedIconPaths: 일부만 같으면 다른 경로만", () => {
  const current = new Map(ICON_PATHS.map((p, i) => [p, i === 0 ? "new" : "old"]));
  assertEquals(changedIconPaths(current, "new"), ICON_PATHS.slice(1));
  assertEquals(changedIconPaths(current, "other"), [...ICON_PATHS]);
});

Deno.test("changedIconPaths: 현재 release 에 없는 경로는 바뀌는 것으로 본다", () => {
  const current = new Map(ICON_PATHS.slice(1).map((p) => [p, "aaa"]));
  assertEquals(changedIconPaths(current, "aaa"), [ICON_PATHS[0]]);
});

Deno.test("ICON_DIRECTORIES: AppIcon · AppLogo 두 디렉터리", () => {
  assertEquals(ICON_DIRECTORIES, [
    "iosApp/iosApp/Assets.xcassets/AppIcon.appiconset",
    "iosApp/iosApp/Assets.xcassets/AppLogo.imageset",
  ]);
});

// ── 기본 아이콘으로 되돌리기 (#597) ──

/** v2.0.0 의 실제 blob sha — 라이트 · 다크 · 틴트가 서로 다르고, AppLogo 는 라이트 · 다크 사본. */
const V200 = {
  light: "20ece0f69ae59905d6687fdcc6984058fb8b5b78",
  dark: "7dfb78b2b96a980c805f5f766707ebe553c87c0d",
  tinted: "d477091705fefc753eb118891bfc390c253d7d8e",
};
const DEFAULT_SHAS = new Map<string, string>([
  [ICON_PATHS[0], V200.light],
  [ICON_PATHS[1], V200.dark],
  [ICON_PATHS[2], V200.tinted],
  [ICON_PATHS[3], V200.light],
  [ICON_PATHS[4], V200.dark],
]);

Deno.test("DEFAULT_ICON_REF: v2.0.0 태그", () => {
  assertEquals(DEFAULT_ICON_REF, "v2.0.0");
});

Deno.test("parseIconMode: 쿼리 없음 · upload 는 업로드, default 는 복원, 그 밖은 null", () => {
  const base = "https://x.supabase.co/functions/v1/upload-app-icon";
  assertEquals(parseIconMode(base), "upload");
  assertEquals(parseIconMode(`${base}?mode=`), "upload");
  assertEquals(parseIconMode(`${base}?mode=upload`), "upload");
  assertEquals(parseIconMode(`${base}?mode=default`), "default");
  assertEquals(parseIconMode(`${base}?mode=DEFAULT`), null);
  assertEquals(parseIconMode(`${base}?mode=reset`), null);
});

Deno.test("defaultIconPlan: 경로마다 자기 원본 blob 으로 (업로드 뒤 상태 → 5경로 모두)", () => {
  const current = new Map(ICON_PATHS.map((p) => [p, "uploaded"]));
  const plan = defaultIconPlan(current, DEFAULT_SHAS);
  assertEquals(plan, {
    ok: true,
    entries: ICON_PATHS.map((path) => ({ path, sha: DEFAULT_SHAS.get(path)! })),
  });
});

Deno.test("defaultIconPlan: 지금 release 처럼 다크 · 틴트만 라이트로 덮여 있으면 그 경로만", () => {
  // 현재 release: 5경로 모두 v2.0.0 라이트 blob.
  const current = new Map(ICON_PATHS.map((p) => [p, V200.light]));
  assertEquals(defaultIconPlan(current, DEFAULT_SHAS), {
    ok: true,
    entries: [
      { path: ICON_PATHS[1], sha: V200.dark },
      { path: ICON_PATHS[2], sha: V200.tinted },
      { path: ICON_PATHS[4], sha: V200.dark },
    ],
  });
});

Deno.test("defaultIconPlan: 이미 기본 아이콘이면 빈 배열 (icon_unchanged)", () => {
  assertEquals(defaultIconPlan(new Map(DEFAULT_SHAS), DEFAULT_SHAS), { ok: true, entries: [] });
});

Deno.test("defaultIconPlan: 현재 release 에 없는 경로도 되살린다", () => {
  const current = new Map(DEFAULT_SHAS);
  current.delete(ICON_PATHS[3]);
  assertEquals(defaultIconPlan(current, DEFAULT_SHAS), {
    ok: true,
    entries: [{ path: ICON_PATHS[3], sha: V200.light }],
  });
});

Deno.test("defaultIconPlan: 기준 ref 에 없는 경로가 있으면 missing", () => {
  const defaults = new Map(DEFAULT_SHAS);
  defaults.delete(ICON_PATHS[2]);
  assertEquals(defaultIconPlan(new Map(), defaults), { ok: false, missing: [ICON_PATHS[2]] });
});

Deno.test("iconCommitMessage: 기본 아이콘 복원도 trailer 가 붙어 쿨다운 · 릴리즈 건너뛰기에 잡힌다", () => {
  const message = iconCommitMessage("uid-1", "default");
  const lines = message.split("\n");
  assertEquals(lines[0], "[#597] chore: 앱 아이콘을 기본 아이콘으로 되돌림 (요청자 uid-1)");
  assertEquals(lines[2].includes(DEFAULT_ICON_REF), true);
  assertEquals(lines[lines.length - 1], ICON_COMMIT_TRAILER);
  assertEquals(isIconUploadCommit(message), true);
  // 기본값은 업로드 문구 그대로
  assertEquals(iconCommitMessage("uid-1"), iconCommitMessage("uid-1", "upload"));
});

// Supabase Edge Function: upload-app-icon (#588)
//
// 앱 「더보기 → 앱 아이콘 변경」 에서 호출한다. iOS 는 런타임에 임의 이미지를 앱 아이콘으로 바꿀 수 없어서,
// 올린 PNG 로 저장소의 아이콘 파일을 교체하는 PR 을 `release` 브랜치에 만들고 바로 머지한다.
// release push → Xcode Cloud 가 새 TestFlight 빌드를 만들고, 그 빌드를 설치한 모든 사용자의 아이콘이 바뀐다.
//
// 흐름: JWT 확인 → PNG 규격 검사 → 동시 · 연속 교체 제한 → GitHub REST
//   release 최신 커밋 → 현재 아이콘과 비교 → blob 1개 → tree (같은 blob 을 바뀌는 경로에) → commit
//   → 브랜치 `icon/<timestamp>` → PR (base release) → squash 머지 → 브랜치 삭제
//
// 기본 아이콘으로 되돌리기 (#597, `?mode=default`): PNG 대신 태그 `DEFAULT_ICON_REF` (v2.0.0) 의 5경로 blob sha 를
//   GitHub API 로 읽어, 경로마다 자기 원본 blob 을 가리키는 tree 를 만든다 (라이트 · 다크 · 틴트가 서로 다른 이미지).
//   새 blob 은 만들지 않는다. 그 밖의 제한 · 커밋 trailer · PR · 머지 흐름은 업로드와 같다.
//
// 안전장치:
//   - PNG 시그니처 · IHDR 1024×1024 · 8bit RGB (알파 없음) · tRNS 없음. 아니면 400/413/415.
//   - 열린 `icon/` PR 이 있거나 최근 30분 안에 release 에 아이콘 커밋이 있으면 409/429.
//     아이콘 커밋은 경로 히스토리가 아니라 커밋 메시지의 trailer 로 찾는다 (같은 이미지를 올리면 경로가
//     안 바뀌어 히스토리에 안 잡히던 문제, #594).
//   - 올린 이미지 (또는 기본 아이콘) 가 5경로 모두의 현재 파일과 같으면 PR 을 만들지 않고 409 `icon_unchanged`.
//   - 동시에 두 요청이 검사를 통과해도, PR 을 만든 뒤 다시 열린 `icon/` PR 을 보고 번호가 더 낮은 쪽만 남긴다.
//
// CI 연동:
//   - release-check.yml 은 head 가 `icon/` 인 PR 을 건너뛴다 (승격 PR 검사 대상이 아님).
//   - release.yml 은 커밋 메시지의 `Linker-App-Icon-Upload: true` trailer (또는 `icon/` PR) 를 보고 태그 ·
//     GitHub Release 생성을 건너뛴다.
//
// 필요한 Supabase Secrets:
//   GITHUB_ICON_TOKEN  — fine-grained PAT. 대상 저장소 하나 · Contents RW · Pull requests RW.
//   GITHUB_ICON_REPO   — (선택) `owner/repo`. 기본 `hyunjine/linker-iOS`.
//   SUPABASE_URL · SUPABASE_ANON_KEY — 기본 제공.
//
// Request:
//   업로드     POST (쿼리 없음 또는 `?mode=upload`), body = PNG 바이트 그대로 (Content-Type: image/png), 최대 5MB.
//   기본 복원  POST `?mode=default`, body 없음 (보내도 무시). PNG 검사를 건너뛴다.
// Response:
//   200 { "pullRequestNumber": n, "pullRequestUrl": "...", "commitSha": "...", "merged": true }
//   400 · 413 · 415 PNG 규격 위반 · 알 수 없는 mode (`invalid_mode`) / 401 세션 없음 · JWT 무효 / 405 메서드
//   409 열린 아이콘 PR 있음 (`icon_pr_pending`) · 지금 아이콘과 같은 이미지 (`icon_unchanged`)
//   429 최근 30분 안에 교체됨 (`cooldown`)
//   500 서버 설정 누락 (GITHUB_ICON_TOKEN 등) · 기본 아이콘 ref 에 파일 없음 (`default_icon_missing`) / 502 GitHub API 실패
//   실패 본문은 모두 { "error": <코드>, "message": <사용자에게 보여 줄 한국어> }.

import { serve } from "https://deno.land/std@0.208.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  BASE_BRANCH,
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
  iconBranchName,
  iconCommitMessage,
  type IconMode,
  type IconTreeEntry,
  lastIconUploadAt,
  MAX_UPLOAD_BYTES,
  parseIconMode,
  toBase64,
} from "./icon.ts";

const DEFAULT_REPO = "hyunjine/linker-iOS";
const GITHUB_API = "https://api.github.com";
/** 아이콘 PR 에 붙일 라벨. 없으면 조용히 넘어간다. */
const ICON_PR_LABEL = "⚙️ Setting";

/** 사용자에게 메시지를 보여 주는 실패. 핸들러가 그대로 JSON 응답으로 바꾼다. */
class HttpError extends Error {
  /**
   * @param status HTTP 상태 코드.
   * @param code 기계용 오류 코드.
   * @param message 사용자에게 보여 줄 한국어 메시지.
   */
  constructor(readonly status: number, readonly code: string, message: string) {
    super(message);
  }
}

/**
 * JSON 응답 헬퍼.
 *
 * @param status HTTP 상태 코드.
 * @param body 응답 본문.
 * @return JSON Response.
 */
function jsonResponse(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/**
 * 실패 응답 — `{ error, message }`.
 *
 * @param status HTTP 상태 코드.
 * @param code 기계용 오류 코드.
 * @param message 사용자에게 보여 줄 한국어 메시지.
 * @return JSON Response.
 */
function errorResponse(status: number, code: string, message: string): Response {
  return jsonResponse(status, { error: code, message });
}

/** GitHub REST 호출기. 토큰 · 저장소를 묶어 둔다. */
class GitHub {
  /**
   * @param token fine-grained PAT.
   * @param repo `owner/repo`.
   */
  constructor(private readonly token: string, readonly repo: string) {}

  /**
   * GitHub REST 호출. 2xx 가 아니면 HttpError(502) 를 던진다 (`allow` 에 든 상태는 예외).
   *
   * @param method HTTP 메서드.
   * @param path `/repos/...` 처럼 API 루트 뒤 경로. `{repo}` 는 저장소로 바뀐다.
   * @param body JSON 본문 (선택).
   * @param allow 실패로 보지 않을 상태 코드.
   * @return 상태 코드와 파싱한 JSON (본문이 없으면 null).
   */
  async request<T = unknown>(
    method: string,
    path: string,
    body?: unknown,
    allow: number[] = [],
  ): Promise<{ status: number; data: T }> {
    const res = await fetch(`${GITHUB_API}${path.replace("{repo}", this.repo)}`, {
      method,
      headers: {
        Authorization: `Bearer ${this.token}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "linker-upload-app-icon",
        ...(body !== undefined ? { "Content-Type": "application/json" } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    const text = await res.text();
    const data = (text ? JSON.parse(text) : null) as T;
    if (!res.ok && !allow.includes(res.status)) {
      console.error(`[app-icon] GitHub ${method} ${path} → ${res.status} ${text.slice(0, 500)}`);
      if (res.status === 401 || res.status === 403) {
        throw new HttpError(500, "github_auth_failed", "서버의 GitHub 토큰이 유효하지 않아요. 관리자에게 알려 주세요.");
      }
      throw new HttpError(502, "github_failed", "GitHub 요청이 실패했어요. 잠시 뒤 다시 시도해 주세요.");
    }
    return { status: res.status, data };
  }
}

interface PullSummary {
  number: number;
  html_url: string;
  head: { ref: string };
}

/**
 * base 가 release 인 열린 아이콘 PR (head `icon/…`) 목록. 번호 오름차순.
 *
 * @param gh GitHub 호출기.
 * @return 열린 아이콘 PR.
 */
async function openIconPulls(gh: GitHub): Promise<PullSummary[]> {
  const { data } = await gh.request<PullSummary[]>(
    "GET",
    `/repos/{repo}/pulls?state=open&base=${BASE_BRANCH}&per_page=100`,
  );
  return data.filter((p) => p.head.ref.startsWith(ICON_BRANCH_PREFIX)).sort((a, b) => a.number - b.number);
}

/**
 * 쿨다운 구간 (지금부터 30분 전 ~) 안에 release 에 들어간 마지막 아이콘 업로드 커밋 시각. 없으면 null.
 *
 * 아이콘 파일 경로 히스토리 대신 커밋 메시지의 trailer 로 찾는다 — 같은 이미지를 올리면 경로가 안 바뀌어
 * 히스토리에 잡히지 않기 때문 (#594).
 *
 * @param gh GitHub 호출기.
 * @param now 기준 시각.
 * @return 마지막 아이콘 업로드 커밋의 committer 시각.
 */
async function lastIconUpload(gh: GitHub, now: Date): Promise<Date | null> {
  const since = encodeURIComponent(cooldownSince(now));
  const { data } = await gh.request<CommitSummary[]>(
    "GET",
    `/repos/{repo}/commits?sha=${BASE_BRANCH}&since=${since}&per_page=100`,
  );
  return lastIconUploadAt(data);
}

/**
 * 주어진 ref 시점의 아이콘 경로별 blob sha. 디렉터리 목록 (`/contents/<dir>`) 으로 한 번에 읽는다.
 *
 * @param gh GitHub 호출기.
 * @param ref 기준 커밋 SHA 또는 태그 (기본 아이콘 복원은 ``DEFAULT_ICON_REF``).
 * @return 경로 → blob sha (없는 파일은 빠진다).
 */
async function currentIconShas(gh: GitHub, ref: string): Promise<Map<string, string>> {
  const shas = new Map<string, string>();
  for (const dir of ICON_DIRECTORIES) {
    const { status, data } = await gh.request<{ path: string; sha: string; type: string }[]>(
      "GET",
      `/repos/{repo}/contents/${encodeURI(dir)}?ref=${ref}`,
      undefined,
      [404],
    );
    if (status === 404 || !Array.isArray(data)) continue;
    for (const entry of data) {
      if (entry.type === "file") shas.set(entry.path, entry.sha);
    }
  }
  return shas;
}

/**
 * 생성한 PR 을 닫고 브랜치를 지운다 (실패는 로그만).
 *
 * @param gh GitHub 호출기.
 * @param number PR 번호.
 * @param branch head 브랜치.
 */
async function abandon(gh: GitHub, number: number, branch: string): Promise<void> {
  try {
    await gh.request("PATCH", `/repos/{repo}/pulls/${number}`, { state: "closed" });
  } catch (e) {
    console.error(`[app-icon] PR #${number} 닫기 실패`, e);
  }
  await deleteBranch(gh, branch);
}

/**
 * head 브랜치 삭제 (실패는 로그만).
 *
 * @param gh GitHub 호출기.
 * @param branch 삭제할 브랜치.
 */
async function deleteBranch(gh: GitHub, branch: string): Promise<void> {
  try {
    await gh.request("DELETE", `/repos/{repo}/git/refs/heads/${branch}`, undefined, [404, 422]);
  } catch (e) {
    console.error(`[app-icon] 브랜치 ${branch} 삭제 실패`, e);
  }
}

/**
 * PR 을 squash 머지한다. 생성 직후엔 mergeable 계산이 끝나지 않아 405 가 날 수 있어 몇 번 다시 시도한다.
 *
 * @param gh GitHub 호출기.
 * @param number PR 번호.
 * @param headSha 머지할 head 커밋 (그 사이 다른 push 가 끼면 거부).
 * @param title squash 커밋 제목.
 * @param message squash 커밋 본문 (trailer 포함).
 * @return 머지 커밋 SHA. 끝내 실패하면 null.
 */
async function mergePull(
  gh: GitHub,
  number: number,
  headSha: string,
  title: string,
  message: string,
): Promise<string | null> {
  for (let attempt = 0; attempt < 4; attempt++) {
    if (attempt > 0) await new Promise((r) => setTimeout(r, 1500 * attempt));
    const { status, data } = await gh.request<{ merged?: boolean; sha?: string; message?: string }>(
      "PUT",
      `/repos/{repo}/pulls/${number}/merge`,
      { merge_method: "squash", sha: headSha, commit_title: title, commit_message: message },
      [405, 409],
    );
    if (status === 200 && data.merged && data.sha) return data.sha;
    console.warn(`[app-icon] 머지 재시도 ${attempt + 1} PR #${number} → ${status} ${data?.message ?? ""}`);
  }
  return null;
}

/**
 * 지금 아이콘과 같은 이미지라 교체할 것이 없을 때의 응답 (409 `icon_unchanged`).
 *
 * @param mode 요청 종류. 기본 아이콘 복원이면 "이미 기본 아이콘" 안내.
 * @return JSON Response.
 */
function unchangedResponse(mode: IconMode): Response {
  return errorResponse(
    409,
    "icon_unchanged",
    mode === "default" ? "이미 기본 아이콘이에요." : "지금 아이콘과 같은 이미지예요.",
  );
}

/**
 * 업로드 PNG 로 바꿀 tree 항목. 모든 경로가 같은 이미지면 빈 배열 — 이때는 blob 도 만들지 않는다.
 *
 * @param gh GitHub 호출기.
 * @param current 경로 → 현재 release blob sha.
 * @param bytes 검사를 통과한 PNG.
 * @return 바꿀 경로 · blob.
 */
async function uploadTreeEntries(
  gh: GitHub,
  current: Map<string, string>,
  bytes: Uint8Array,
): Promise<IconTreeEntry[]> {
  const changed = changedIconPaths(current, await gitBlobSha(bytes));
  if (changed.length === 0) return [];
  const { data: blob } = await gh.request<{ sha: string }>("POST", "/repos/{repo}/git/blobs", {
    content: toBase64(bytes),
    encoding: "base64",
  });
  return changed.map((path) => ({ path, sha: blob.sha }));
}

/**
 * 기본 아이콘 (``DEFAULT_ICON_REF``) 으로 되돌릴 tree 항목 (#597). 경로마다 그 ref 의 원본 blob 을 그대로 가리킨다.
 *
 * @param gh GitHub 호출기.
 * @param current 경로 → 현재 release blob sha.
 * @return 바꿀 경로 · blob. 이미 기본 아이콘이면 빈 배열.
 * @throws HttpError(500) 기준 ref 에 아이콘 파일이 없을 때 (태그 삭제 · 경로 변경).
 */
async function defaultTreeEntries(gh: GitHub, current: Map<string, string>): Promise<IconTreeEntry[]> {
  const plan = defaultIconPlan(current, await currentIconShas(gh, DEFAULT_ICON_REF));
  if (!plan.ok) {
    console.error(`[app-icon] ${DEFAULT_ICON_REF} 에 기본 아이콘 파일이 없음: ${plan.missing.join(", ")}`);
    throw new HttpError(
      500,
      "default_icon_missing",
      "서버에서 기본 아이콘 파일을 찾지 못했어요. 관리자에게 알려 주세요.",
    );
  }
  return plan.entries;
}

serve(async (req) => {
  if (req.method !== "POST") {
    return errorResponse(405, "method_not_allowed", "POST 만 허용해요.");
  }
  const mode = parseIconMode(req.url);
  if (!mode) return errorResponse(400, "invalid_mode", "알 수 없는 요청이에요. 앱을 최신 버전으로 업데이트해 주세요.");

  try {
    // 1. 로그인 사용자 확인 (권한: 로그인한 누구나).
    const jwt = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
    if (!jwt) return errorResponse(401, "missing_authorization", "로그인이 필요해요.");
    const authClient = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
      global: { headers: { Authorization: `Bearer ${jwt}` } },
    });
    const { data: userData, error: userErr } = await authClient.auth.getUser(jwt);
    if (userErr || !userData?.user) {
      console.error("[app-icon] JWT 검증 실패", userErr?.message);
      return errorResponse(401, "invalid_jwt", "로그인이 만료됐어요. 다시 로그인해 주세요.");
    }
    const uploaderId = userData.user.id;

    // 2. 서버 설정. 토큰이 없으면 GitHub 을 부르기 전에 명확히 실패한다.
    const token = Deno.env.get("GITHUB_ICON_TOKEN")?.trim();
    if (!token) {
      console.error("[app-icon] GITHUB_ICON_TOKEN secret 이 없음 — Supabase 함수 secret 등록 필요");
      return errorResponse(
        500,
        "github_token_missing",
        "서버에 GitHub 토큰 (GITHUB_ICON_TOKEN) 이 아직 설정되지 않았어요. 관리자에게 알려 주세요.",
      );
    }
    const gh = new GitHub(token, Deno.env.get("GITHUB_ICON_REPO")?.trim() || DEFAULT_REPO);

    // 3. 본문 크기 · PNG 규격 (업로드만). 기본 아이콘 복원은 본문을 읽지 않는다.
    let bytes = new Uint8Array();
    if (mode === "upload") {
      const declared = Number(req.headers.get("content-length") ?? "0");
      if (declared > MAX_UPLOAD_BYTES) {
        return errorResponse(413, "too_large", "이미지가 너무 커요. 5MB 이하 PNG 만 올릴 수 있어요.");
      }
      const contentType = (req.headers.get("content-type") ?? "").toLowerCase();
      if (contentType && !contentType.startsWith("image/png") && !contentType.startsWith("application/octet-stream")) {
        return errorResponse(415, "unsupported_media_type", "PNG 이미지만 올릴 수 있어요.");
      }
      bytes = new Uint8Array(await req.arrayBuffer());
      if (bytes.length === 0) return errorResponse(400, "empty_body", "이미지가 비어 있어요.");
      if (bytes.length > MAX_UPLOAD_BYTES) {
        return errorResponse(413, "too_large", "이미지가 너무 커요. 5MB 이하 PNG 만 올릴 수 있어요.");
      }
      const png = checkIconPng(bytes);
      if (!png.ok) return errorResponse(400, png.code, png.message);
    }

    // 4. 동시 · 연속 교체 제한.
    const pending = await openIconPulls(gh);
    if (pending.length > 0) {
      return errorResponse(
        409,
        "icon_pr_pending",
        "다른 아이콘 교체가 진행 중이에요. 잠시 뒤 다시 시도해 주세요.",
      );
    }
    const now = new Date();
    const remaining = cooldownRemainingMinutes(await lastIconUpload(gh, now), now);
    if (remaining > 0) {
      return errorResponse(
        429,
        "cooldown",
        `아이콘은 30분에 한 번만 바꿀 수 있어요. ${remaining}분 뒤에 다시 시도해 주세요.`,
      );
    }

    // 5. release 최신 커밋 위에 아이콘만 바꾼 커밋을 만든다.
    const { data: ref } = await gh.request<{ object: { sha: string } }>(
      "GET",
      `/repos/{repo}/git/ref/heads/${BASE_BRANCH}`,
    );
    const baseSha = ref.object.sha;
    const { data: baseCommit } = await gh.request<{ tree: { sha: string } }>(
      "GET",
      `/repos/{repo}/git/commits/${baseSha}`,
    );

    // 지금 아이콘과 같으면 빈 커밋 · 불필요한 빌드가 생기니 거부한다. 일부 경로만 같으면 나머지만 바꾼다.
    const current = await currentIconShas(gh, baseSha);
    const entries = mode === "default"
      ? await defaultTreeEntries(gh, current)
      : await uploadTreeEntries(gh, current, bytes);
    if (entries.length === 0) return unchangedResponse(mode);

    const { data: tree } = await gh.request<{ sha: string }>("POST", "/repos/{repo}/git/trees", {
      base_tree: baseCommit.tree.sha,
      tree: entries.map(({ path, sha }) => ({ path, mode: "100644", type: "blob", sha })),
    });
    // 안전망: 위 비교와 별개로 tree 가 그대로면 (예: blob sha 계산 불일치) 역시 거부한다.
    if (tree.sha === baseCommit.tree.sha) return unchangedResponse(mode);
    const message = iconCommitMessage(uploaderId, mode);
    const { data: commit } = await gh.request<{ sha: string }>("POST", "/repos/{repo}/git/commits", {
      message,
      tree: tree.sha,
      parents: [baseSha],
    });

    // 6. 브랜치 → PR.
    const branch = iconBranchName(new Date());
    await gh.request("POST", "/repos/{repo}/git/refs", { ref: `refs/heads/${branch}`, sha: commit.sha });
    const title = message.split("\n")[0];
    const { data: pr } = await gh.request<{ number: number; html_url: string }>("POST", "/repos/{repo}/pulls", {
      title,
      head: branch,
      base: BASE_BRANCH,
      body: [
        "### 🔗 연결된 이슈",
        mode === "default" ? "Related #588, #597" : "Related #588",
        "",
        "✨ 주요 작업사항",
        "> 앱 「더보기 → 앱 아이콘 변경」 에서 자동으로 만든 PR 이에요. 함수가 바로 머지해요.",
        mode === "default"
          ? `- AppIcon (라이트 · 다크 · 틴트) · AppLogo 사본을 기본 아이콘 (\`${DEFAULT_ICON_REF}\` 원본) 으로 되돌림 (요청자 \`${uploaderId}\`)`
          : `- AppIcon (라이트 · 다크 · 틴트) · AppLogo 사본을 업로드한 1024×1024 PNG 로 교체 (업로더 \`${uploaderId}\`)`,
        "- release push 로 Xcode Cloud 가 새 TestFlight 빌드를 만들어요. 새 빌드를 설치하면 모든 사용자의 아이콘이 바뀌어요.",
        "- 승격 PR 이 아니라 Release Check · Release Automation (태그 · GitHub Release) 은 건너뛰어요.",
        "",
        ICON_COMMIT_TRAILER,
      ].join("\n"),
    });
    console.log(`[app-icon] PR #${pr.number} 생성 mode=${mode} branch=${branch} uploader=${uploaderId}`);

    // 동시 요청 경합: 열린 아이콘 PR 중 번호가 가장 낮은 것만 남긴다.
    const racing = await openIconPulls(gh);
    if (racing.length > 0 && racing[0].number !== pr.number) {
      console.warn(`[app-icon] 경합 — PR #${racing[0].number} 가 먼저라 #${pr.number} 를 닫음`);
      await abandon(gh, pr.number, branch);
      return errorResponse(409, "icon_pr_pending", "다른 아이콘 교체가 진행 중이에요. 잠시 뒤 다시 시도해 주세요.");
    }

    // 라벨은 있으면 붙인다 (개발자 노트 분류용). 실패해도 진행.
    try {
      await gh.request("POST", `/repos/{repo}/issues/${pr.number}/labels`, { labels: [ICON_PR_LABEL] });
    } catch (e) {
      console.warn(`[app-icon] 라벨 추가 실패 PR #${pr.number}`, e);
    }

    // 7. 머지 → 브랜치 정리.
    // squash 커밋 본문 = 우리 커밋 본문 (trailer 포함). 제목 줄은 commit_title 로 따로 넘긴다.
    const messageBody = message.split("\n").slice(2).join("\n");
    const mergeSha = await mergePull(gh, pr.number, commit.sha, `${title} (#${pr.number})`, messageBody);
    if (!mergeSha) {
      console.error(`[app-icon] PR #${pr.number} 머지 실패 — PR 을 닫고 브랜치를 지운다`);
      await abandon(gh, pr.number, branch);
      throw new HttpError(502, "merge_failed", "아이콘 PR 을 머지하지 못했어요. 잠시 뒤 다시 시도해 주세요.");
    }
    await deleteBranch(gh, branch);

    console.log(`[app-icon] 완료 PR #${pr.number} merge=${mergeSha} uploader=${uploaderId}`);
    return jsonResponse(200, {
      pullRequestNumber: pr.number,
      pullRequestUrl: pr.html_url,
      commitSha: mergeSha,
      merged: true,
    });
  } catch (e) {
    if (e instanceof HttpError) return errorResponse(e.status, e.code, e.message);
    console.error("[app-icon] error", e);
    return errorResponse(500, "internal_error", "알 수 없는 오류가 났어요. 잠시 뒤 다시 시도해 주세요.");
  }
});

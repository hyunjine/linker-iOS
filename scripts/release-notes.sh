#!/usr/bin/env bash
# 승격 PR (`develop/vX.Y.Z → release`) 본문에서 사용자용 릴리즈 노트를 뽑는다 (#586).
#
# 사용: scripts/release-notes.sh < pr-body.md > notes.md
#   release-check.yml (머지 전 검사) · release.yml (GitHub Release 본문) 이 같은 규칙을 쓰도록 둘 다 이 스크립트를 부른다.
#   로컬에서 미리 볼 때: gh pr view <N> --json body --jq .body | scripts/release-notes.sh
#
# 정리:
#   - CRLF → LF (GitHub 웹에서 쓴 본문은 CRLF 다)
#   - HTML 주석 (`<!-- … -->`, 여러 줄 포함) 제거. 주석만 있던 줄은 줄째 지운다
#   - `🤖 Generated with …` 줄 제거
#   - 앞뒤 빈 줄 제거
#
# 거부 (exit 1, 이유는 stderr):
#   - `- ` 목록 항목이 하나도 없다 (빈 본문 · 템플릿만 남은 본문)
#   - `## [` 로 시작하는 줄이 있다 — 앱 릴리즈 노트 화면은 본문을 첫 `## [` 줄 앞까지만 보여 준다
#     (iosApp/iosApp/Features/ReleaseNotes/ReleaseNotesModel.swift `userSection`). release.yml 이 그 뒤에
#     `## [X.Y.Z · 개발자 노트]` 를 붙이므로, 사용자 노트 안에 있으면 앱에서 노트가 중간에 잘린다
#   - PR 템플릿 문구 (`🔗 연결된 이슈` · `주요 작업사항`) 가 남아 있다 — 그대로 사용자에게 나간다
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

notes=$(
  tr -d '\r' | awk '
    {
      line = $0; out = ""; touched = 0
      while (1) {
        if (incomment) {
          p = index(line, "-->")
          if (!p) { line = ""; touched = 1; break }
          line = substr(line, p + 3); incomment = 0; touched = 1
        }
        p = index(line, "<!--")
        if (!p) { out = out line; break }
        out = out substr(line, 1, p - 1); line = substr(line, p + 4); incomment = 1; touched = 1
      }
      if (touched && out ~ /^[ \t]*$/) next
      print out
    }
  ' | grep -v -E '^[[:space:]]*🤖 Generated with' | awk '
    NF { while (blank > 0) { print ""; blank-- }; print; started = 1; next }
    started { blank++ }
  '
) || true

[ -n "$notes" ] || die "릴리즈 노트가 비어 있다. 승격 PR 본문에 사용자용 노트 (### 신규 기능 · ### 개선 · ### 버그 수정 아래 \`- \` 항목) 를 쓴다."

grep -q -E '^[[:space:]]*- ' <<<"$notes" ||
  die "\`- \` 목록 항목이 없다. 승격 PR 본문에 사용자용 노트를 \`- \` 항목으로 쓴다."

if bad=$(grep -n -E '^[[:space:]]*## \[' <<<"$notes"); then
  die "\`## [\` 로 시작하는 줄은 쓸 수 없다 — 앱 릴리즈 노트 화면이 거기서 노트를 자른다 (개발자 노트 헤더는 자동으로 붙는다): $bad"
fi

if bad=$(grep -n -E '🔗 연결된 이슈|주요 작업사항' <<<"$notes"); then
  die "PR 템플릿 문구가 남아 있다 — 본문을 사용자용 노트로 바꾼다: $bad"
fi

printf '%s\n' "$notes"

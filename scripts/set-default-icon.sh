#!/usr/bin/env bash
# 기본 앱 아이콘 (디자이너 아이콘) 을 바꾼다 (#604).
#
# 사용: scripts/set-default-icon.sh <png>
#
# 앱은 라이트 아이콘 한 장만 쓴다. 아래 6곳에 **같은 파일을 바이트 그대로** 복사한다.
#   - AppIcon 라이트 · 다크 · 틴트 (홈 화면 아이콘)
#   - AppLogo 라이트 · 다크 (스플래시 로고 사본 — 빌드 때 sync_app_logo.sh 도 AppIcon 에서 복사한다)
#   - iosApp/iosApp/Resources/DefaultAppIcon.png (앱 「기본 아이콘으로 되돌리기」 가 올리는 원본)
# 그래서 디자인을 바꾸면 홈 화면 아이콘과 되돌리기 대상이 함께 바뀐다. 아이콘 파일은 손으로 바꾸지 말고 이 스크립트로만 바꾼다.
#
# 검사 (Edge Function upload-app-icon 의 checkIconPng 와 같은 규칙 — 통과하지 못하면 앱에서 되돌리기가 400 이 된다):
#   - PNG 시그니처 · 첫 청크 IHDR · 5MB 이하
#   - 1024×1024 · 8bit RGB (color type 2, 알파 채널 없음)
#   - tRNS 청크 없음 · IEND 까지 청크 구조 온전
#
# 이미 같은 파일인 곳은 건드리지 않는다 (여러 번 실행해도 결과가 같다). 바뀐 경로를 출력한다.
# 커밋은 하지 않는다 — git diff 로 확인한 뒤 직접 커밋한다.
set -euo pipefail

die() { echo "error: $*" >&2; exit 1; }

[ $# -eq 1 ] || die "사용: scripts/set-default-icon.sh <png>"
SRC="$1"
[ -f "$SRC" ] || die "파일이 없다: $SRC"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ICON_DIR="$ROOT/iosApp/iosApp/Assets.xcassets/AppIcon.appiconset"
LOGO_DIR="$ROOT/iosApp/iosApp/Assets.xcassets/AppLogo.imageset"
TARGETS=(
  "$ICON_DIR/app-icon-1024.png"
  "$ICON_DIR/app-icon-1024-dark.png"
  "$ICON_DIR/app-icon-1024-tinted.png"
  "$LOGO_DIR/app-logo.png"
  "$LOGO_DIR/app-logo-dark.png"
  "$ROOT/iosApp/iosApp/Resources/DefaultAppIcon.png"
)

command -v python3 >/dev/null || die "python3 가 필요하다 (Xcode Command Line Tools)"

# PNG 규격 검사 — supabase/functions/upload-app-icon/icon.ts checkIconPng 를 그대로 옮겼다.
python3 -I - "$SRC" <<'PY' || exit 1
import struct, sys

MAX_BYTES = 5 * 1024 * 1024
SIZE = 1024
path = sys.argv[1]
data = open(path, "rb").read()

def fail(message):
    print(f"error: {path}: {message}", file=sys.stderr)
    sys.exit(1)

if len(data) > MAX_BYTES:
    fail(f"5MB 를 넘는다 ({len(data)} bytes)")
if len(data) < 8 + 25 or data[:8] != b"\x89PNG\r\n\x1a\n":
    fail("PNG 가 아니다")
if struct.unpack(">I", data[8:12])[0] != 13 or data[12:16] != b"IHDR":
    fail("PNG 가 손상됐다 (첫 청크가 IHDR 이 아님)")
width, height = struct.unpack(">II", data[16:24])
bit_depth, color_type = data[24], data[25]
if (width, height) != (SIZE, SIZE):
    fail(f"{SIZE}×{SIZE} 이어야 한다 (지금 {width}×{height})")
if color_type != 2 or bit_depth != 8:
    fail(f"알파 채널 없는 8bit RGB (color type 2) 여야 한다 (지금 color type {color_type}, {bit_depth}bit)")

offset = 8
while offset + 12 <= len(data):
    length = struct.unpack(">I", data[offset:offset + 4])[0]
    kind = data[offset + 4:offset + 8]
    nxt = offset + 12 + length
    if nxt > len(data):
        break
    if kind == b"tRNS":
        fail("tRNS 청크 (투명색) 가 있다")
    if kind == b"IEND":
        sys.exit(0)
    offset = nxt
fail("PNG 가 손상됐다 (IEND 전에 끝남)")
PY

echo "검사 통과: $SRC (1024×1024 · 8bit RGB · 알파 없음)"

changed=0
for target in "${TARGETS[@]}"; do
  rel="${target#"$ROOT"/}"
  if [ -f "$target" ] && cmp -s "$SRC" "$target"; then
    echo "  그대로  $rel"
  else
    mkdir -p "$(dirname "$target")"
    cp "$SRC" "$target"
    echo "  교체    $rel"
    changed=$((changed + 1))
  fi
done

if [ "$changed" -eq 0 ]; then
  echo "바뀐 파일 없음 — 이미 이 아이콘이다."
else
  echo "${changed}개 파일을 바꿨다. git diff --stat 으로 확인한 뒤 커밋한다."
fi

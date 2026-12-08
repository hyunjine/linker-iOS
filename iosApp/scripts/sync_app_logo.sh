#!/bin/sh

# `Sync App Logo` Xcode Run Script phase 의 몸체 (#535).
#
# 왜 필요한가?
#   스플래시 (AuthGateView) 는 `Image("AppLogo")` 로 로고를 그린다. 앱 아이콘 (`AppIcon.appiconset`)
#   은 일반 이미지처럼 `Image(_:)` / `UIImage(named:)` 로 원본 해상도 · 다크 변형을 꺼내 쓸 수 없어
#   별도 `AppLogo.imageset` 을 두는데, 예전엔 이 imageset 에 아이콘 사본을 손으로 넣어 두었다가
#   아이콘만 바꾸고 사본을 잊어 스플래시에 이전 아이콘이 남는 일이 생겼다.
#
# 하는 일:
#   빌드마다 (에셋 카탈로그 컴파일 전에) AppIcon 의 1024 원본을 AppLogo 로 복사한다.
#     app-icon-1024.png      → app-logo.png       (라이트)
#     app-icon-1024-dark.png → app-logo-dark.png  (다크, AppLogo Contents.json 의 luminosity: dark)
#   내용이 같으면 건드리지 않아 불필요한 재컴파일 · git 변경이 생기지 않는다.
#   즉 앱 아이콘이 단일 원본이다. 아이콘 png 만 바꾸면 다음 빌드 (로컬 · Xcode Cloud) 에서 스플래시도 바뀐다.
#   복사본은 저장소에도 커밋돼 있어 SwiftUI Preview 처럼 이 phase 를 거치지 않는 경로에서도 보인다.
#
# 실패 정책:
#   원본이 없거나 AppIcon Contents.json 이 이 파일명을 더 이상 참조하지 않으면 (Xcode 에서 아이콘을
#   다른 파일명으로 교체한 경우 등) 빌드를 실패시킨다. 조용히 넘어가면 스플래시에 이전 아이콘이 남는다.
#
# 경로는 모두 $SRCROOT (= iosApp/) 기준이라 로컬 · Xcode Cloud 어디서나 같다. 외부 도구는 쓰지 않는다.
# 읽고 쓰는 파일은 Run Script phase 의 input / output 에 모두 선언돼 있어 User Script Sandboxing 을 켜도 동작한다.

set -eu

ASSETS="${SRCROOT:?SRCROOT 가 없습니다 — Xcode Run Script phase 에서 호출하세요}/iosApp/Assets.xcassets"
ICON_DIR="$ASSETS/AppIcon.appiconset"
LOGO_DIR="$ASSETS/AppLogo.imageset"

sync_one() {
  src_name="$1"
  dst_name="$2"
  src="$ICON_DIR/$src_name"
  dst="$LOGO_DIR/$dst_name"

  if [ ! -f "$src" ]; then
    echo "error: [Sync App Logo] 앱 아이콘 원본이 없습니다: $src"
    exit 1
  fi
  if ! grep -q "\"$src_name\"" "$ICON_DIR/Contents.json"; then
    echo "error: [Sync App Logo] AppIcon Contents.json 이 $src_name 를 참조하지 않습니다. 아이콘 파일명이 바뀌었다면 iosApp/scripts/sync_app_logo.sh 와 Run Script phase 의 input 경로를 함께 고치세요."
    exit 1
  fi

  if cmp -s "$src" "$dst"; then
    echo "[Sync App Logo] $dst_name 최신 상태"
  else
    cp "$src" "$dst"
    echo "[Sync App Logo] $src_name → $dst_name 갱신"
  fi
}

sync_one "app-icon-1024.png" "app-logo.png"
sync_one "app-icon-1024-dark.png" "app-logo-dark.png"

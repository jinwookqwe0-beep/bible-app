#!/bin/bash
# Windows의 Git Bash에서 시험한다. 6.4.4로 컴파일·실행, 6.2.4로 타입 검사.
# 사용: bash check.sh [진짜 본문.json]     시간 재기: PERF=1 bash check.sh [진짜 본문.json]
# 도구 폴더는 SWIFT_CHECK (기본 $HOME/swift-check). 빌드 결과는 저장소 밖 임시 폴더에 둔다.
set -e
cd "$(dirname "$0")"
T=${SWIFT_CHECK:-$HOME/swift-check}
OUT=$(mktemp -d); trap 'rm -rf "$OUT"' EXIT
SRC="Core/*.swift App/DemoText.swift Tests/main.swift"   # DemoText는 Foundation만 쓴다
OPT=; ARG=; if [ -n "$PERF" ]; then OPT=-O; ARG=--perf; fi
( . "$T/env.sh"
  swiftc --version 2>/dev/null | head -1
  swiftc -swift-version 5 $OPT $SRC -o "$(cygpath -w "$OUT/test.exe")"
  if [ -n "$1" ]; then export BIBLE_JSON="$(cygpath -w "$1")"; fi
  "$OUT/test.exe" $ARG
  # 화면 코드(UIKit)는 여기서 컴파일되지 않아 문법만 본다
  for f in App/*.swift; do swiftc -frontend -parse -swift-version 5 "$f" || exit 1; done
  echo "App 문법 검사 통과: $(ls App/*.swift | wc -l)개" )
if [ -z "$PERF" ]; then
  ( . "$T/env.sh"; . "$T/sdk62.sh"
    swift-frontend.exe -typecheck -sdk "$SDKROOT" -swift-version 5 -module-name m $SRC
    echo "6.2.4 타입 검사 통과" )
fi

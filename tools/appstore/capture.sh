#!/bin/sh
# Captures the App Store screenshots from the debug showcase library on a
# connected iPad, then composes them (tools/appstore/compose.py).
# Usage: tools/appstore/capture.sh <device UDID> <output folder>
set -e
D="$1"; O="$2"; mkdir -p "$O"
shot() { name=$1; shift
  xcrun devicectl device process launch --device "$D" --terminate-existing io.github.jangmyun.openink -- -showcaseLibrary "$@" >/dev/null 2>&1
  sleep 6
  xcrun devicectl device capture screenshot --device "$D" --destination "$O/raw-$name.png" >/dev/null 2>&1; }
for lang in ko en; do
  if [ $lang = en ]; then set -- -AppleLanguages "(en)"; PDF="Lecture 3 · Eigenvalues"; FLOW="Service Flowchart"; BOARD="Launch Board"; LAB="Pendulum Lab"
  else set --; PDF="3강 · 고유값과 고유벡터"; FLOW="서비스 흐름도"; BOARD="앱 출시 보드"; LAB="진자 실험 보고서"; fi
  shot $lang-1-library "$@"
  shot $lang-2-pdf -debugOpen "$PDF" "$@"
  shot $lang-3-shapes -debugOpen "$FLOW" -debugUI fit "$@"
  shot $lang-4-board -debugOpen "$BOARD" -debugUI fit "$@"
  shot $lang-5-lab -debugOpen "$LAB" "$@"
  shot $lang-6-settings -debugOpen "$PDF" -debugUI toolbarEdit "$@"
done
python3 "$(dirname "$0")/compose.py" "$O"

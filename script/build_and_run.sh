#!/usr/bin/env bash
set -euo pipefail
MODE="${1:-run}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/Build/Products/Debug/BingPaper.app"
case "$MODE" in
  run|--debug|--logs|--telemetry|--verify) ;;
  *) echo "usage: $0 [--debug|--logs|--telemetry|--verify]" >&2; exit 2 ;;
esac
cd "$ROOT_DIR"
xcodebuild -workspace BingPaper.xcworkspace -scheme BingPaper -configuration Debug \
  -derivedDataPath "$BUILD_DIR" CODE_SIGNING_ALLOWED=NO build
# Keep the installed app running if compilation fails.
pkill -x BingPaper >/dev/null 2>&1 || true
case "$MODE" in
  --debug) lldb -- "$APP_BUNDLE/Contents/MacOS/BingPaper" ;;
  --logs|--telemetry)
    open "$APP_BUNDLE"
    /usr/bin/log stream --info --style compact --predicate 'process == "BingPaper"'
    ;;
  --verify)
    open "$APP_BUNDLE"
    sleep 2
    pgrep -x BingPaper >/dev/null
    ;;
  run) open "$APP_BUNDLE" ;;
esac

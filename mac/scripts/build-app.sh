#!/bin/bash
# 목소리 변조.app 만들기(애플 칩·인텔 둘 다). 사용: mac/scripts/build-app.sh
# 서명: SIGN_IDENTITY 가 있으면 그 인증서로, 없으면 임시 서명(ad-hoc).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/목소리 변조.app"
cd "$ROOT"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/VoiceMask"
mkdir -p build
if [[ -d "$APP" ]]; then mkdir -p build/old; mv "$APP" "build/old/$(date +%s).app"; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/VoiceMask"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ ! -f build/AppIcon.icns ]]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
SIGN="${SIGN_IDENTITY:--}"
TIME=(--timestamp=none); [[ "$SIGN" == "Developer ID"* ]] && TIME=(--timestamp)
codesign --force --options runtime "${TIME[@]}" --entitlements Resources/VoiceMask.entitlements --sign "$SIGN" "$APP"
codesign --verify --strict "$APP"
lipo -archs "$APP/Contents/MacOS/VoiceMask"
echo "$APP"

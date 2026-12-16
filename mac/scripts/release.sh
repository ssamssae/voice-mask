#!/bin/bash
# 배포용 DMG 만들기: 빌드 → Developer ID 서명 → 애플 공증 → 표 붙이기. 서명 인증서가 있는 맥에서만 된다.
# 사용: SIGN_IDENTITY="Developer ID Application: …" NOTARY_KEY=<p8 경로> NOTARY_KEY_ID=… NOTARY_ISSUER=… mac/scripts/release.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
: "${SIGN_IDENTITY:?}" "${NOTARY_KEY:?}" "${NOTARY_KEY_ID:?}" "${NOTARY_ISSUER:?}"
"$ROOT/scripts/build-app.sh"
STAGE="$(mktemp -d)"; DMG="$ROOT/build/VoiceMask-macos.dmg"
cp -R "$ROOT/build/목소리 변조.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "목소리 변조" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
xcrun notarytool submit "$DMG" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait | grep -E '^ *status' | tail -1
xcrun stapler staple -q "$DMG"
xcrun stapler validate -q "$DMG"
spctl --assess --type open --context context:primary-signature -v "$DMG"
shasum -a 256 "$DMG"

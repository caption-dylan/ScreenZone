#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash Scripts/build.sh
mkdir -p Dist
stage="$(mktemp -d "$PWD/Dist/.package.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
ditto Dist/ScreenZone.app "$stage/ScreenZone.app"
ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -volname ScreenZone -srcfolder "$stage" Dist/ScreenZone.dmg
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  [[ -n "${SIGN_IDENTITY:-}" ]] || { echo "Developer ID signature required" >&2; exit 1; }
  codesign --force --sign "$SIGN_IDENTITY" Dist/ScreenZone.dmg
  xcrun notarytool submit Dist/ScreenZone.dmg --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple Dist/ScreenZone.dmg
fi

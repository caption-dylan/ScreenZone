#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
fail() { echo "error: $*" >&2; exit 1; }
profile="${SZ_NOTARY_PROFILE:-${NOTARY_PROFILE:-AC_NOTARY}}"
identity="${SZ_SIGN_IDENTITY:-${SIGN_IDENTITY:-}}"
mode=release
skip=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --local) mode=local; shift ;;
    --sign-only) mode=sign; shift ;;
    --skip-build) skip=1; shift ;;
    --profile) [[ $# -ge 2 ]] || fail "missing profile"; profile="$2"; shift 2 ;;
    --identity) [[ $# -ge 2 ]] || fail "missing identity"; identity="$2"; shift 2 ;;
    --help|-h) echo "Usage: bash Scripts/package.sh [--local|--sign-only] [--skip-build] [--profile NAME] [--identity HASH]"; exit 0 ;;
    *) fail "unknown option: $1" ;;
  esac
done
[[ "$(uname -s)" == Darwin ]] || fail "macOS and Xcode required"
if [[ "$mode" != local ]]; then
  if [[ -z "$identity" ]]; then
    identities="$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ {print $2}')"
    [[ -n "$identities" ]] || fail "No valid Developer ID Application certificate"
    [[ "$(printf '%s\n' "$identities" | wc -l | tr -d ' ')" == 1 ]] || fail "Multiple certificates; use --identity HASH"
    identity="$identities"
  fi
  security find-identity -v -p codesigning | grep -F -- "$identity" | grep 'Developer ID Application:' >/dev/null || fail "Invalid Developer ID Application identity"
fi
if [[ "$mode" == release ]]; then
  xcrun notarytool history --keychain-profile "$profile" >/dev/null
fi
mkdir -p Dist
work="$(mktemp -d "$PWD/Dist/.package.XXXXXXXX")"
trap 'echo "Working directory: $work"' EXIT
exec > >(tee "$work/release.log") 2>&1
# Build with an ad-hoc signature; sign the staged copy for distribution.
[[ "$skip" == 1 ]] || SIGN_IDENTITY=- bash Scripts/build.sh
app="$work/ScreenZone.app"
[[ -d Dist/ScreenZone.app ]] || fail "Missing build product"
ditto Dist/ScreenZone.app "$app"
[[ -s "$app/Contents/Resources/AppIcon.icns" ]] || fail "Missing packaged app icon"
if [[ -f Dist/ScreenZone.app/Contents/Resources/Assets.car ]]; then
  [[ -s "$app/Contents/Resources/Assets.car" ]] || fail "Missing packaged modern icon assets"
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
[[ "$version" =~ ^[A-Za-z0-9._-]+$ ]] || fail "Invalid version"
sign_code() { codesign --force --sign "$identity" --options runtime --timestamp "$1"; }
if [[ "$mode" != local ]]; then
  # Sign nested Mach-O code and bundles before the outer application.
  find "$app/Contents" -type f -print0 > "$work/files.list"
  while IFS= read -r -d '' file; do
    [[ "$file" != "$app/Contents/MacOS/ScreenZone" ]] || continue
    if /usr/bin/file -b "$file" | grep -q 'Mach-O'; then sign_code "$file"; fi
  done < "$work/files.list"
  find "$app/Contents" -depth -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.appex' \) -print0 > "$work/bundles.list"
  while IFS= read -r -d '' bundle; do
    sign_code "$bundle"
  done < "$work/bundles.list"
  sign_code "$app"
fi
codesign --verify --deep --strict --verbose=2 "$app"
if [[ "$mode" == sign ]]; then
  echo "Signed only (not notarized): $app"
  exit 0
fi
notarize() {
  local input="$1" result="$2" status id
  if ! xcrun notarytool submit "$input" --keychain-profile "$profile" --wait --output-format json > "$result"; then
    echo "Notary command failed: $result" >&2
  fi
  status="$(/usr/bin/plutil -extract status raw -o - "$result" 2>/dev/null || true)"
  if [[ "$status" != Accepted ]]; then
    id="$(/usr/bin/plutil -extract id raw -o - "$result" 2>/dev/null || true)"
    if [[ -n "$id" ]]; then xcrun notarytool log "$id" --keychain-profile "$profile" "$result.errors.json" || true; fi
    fail "Notarization not accepted: $result"
  fi
}
if [[ "$mode" == release ]]; then
  ditto -c -k --keepParent "$app" "$work/submission.zip"
  notarize "$work/submission.zip" "$work/notarization-app.json"
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  codesign --verify --deep --strict --verbose=2 "$app"
  spctl --assess --type execute --verbose=4 "$app"
fi
mkdir "$work/dmg-root"
ditto "$app" "$work/dmg-root/ScreenZone.app"
ln -s /Applications "$work/dmg-root/Applications"
dmg="$work/ScreenZone-$version.dmg"
hdiutil create -format UDZO -volname ScreenZone -srcfolder "$work/dmg-root" "$dmg"
if [[ "$mode" == release ]]; then
  codesign --force --sign "$identity" --timestamp "$dmg"
  notarize "$dmg" "$work/notarization-dmg.json"
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  codesign --verify --verbose=2 "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose=4 "$dmg"
fi
(cd "$work"; shasum -a 256 "ScreenZone-$version.dmg" > SHA256SUMS.txt)
if [[ "$mode" == local ]]; then
  mv -f "$dmg" Dist/ScreenZone.dmg
  echo "Local DMG (not notarized): Dist/ScreenZone.dmg"
else
  out="$PWD/Dist/ScreenZone-$version-$(date +%Y%m%d-%H%M%S)-${work##*.}"
  mkdir "$out"
  mv "$app" "$dmg" "$work/SHA256SUMS.txt" "$work/notarization-app.json" "$work/notarization-dmg.json" "$out/"
  cp "$work/release.log" "$out/release.log"
  echo "Release successful: $out"
fi

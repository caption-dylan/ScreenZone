#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "$(uname -s)" == Darwin ]] || { echo "macOS and Xcode required" >&2; exit 1; }
mkdir -p Dist
xcodebuild -project ScreenZone.xcodeproj -target ScreenZone -configuration Release ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO CONFIGURATION_BUILD_DIR="$PWD/Dist" OBJROOT="$PWD/Dist/.build/obj" SYMROOT="$PWD/Dist/.build/products" CODE_SIGNING_ALLOWED=NO build
[[ -s Dist/ScreenZone.app/Contents/Resources/AppIcon.icns ]] || { echo "Missing bundled AppIcon.icns" >&2; exit 1; }
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' Dist/ScreenZone.app/Contents/Info.plist)" == AppIcon.icns ]] || { echo "Incorrect CFBundleIconFile" >&2; exit 1; }
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" Dist/ScreenZone.app
codesign --verify --strict Dist/ScreenZone.app
lipo -archs Dist/ScreenZone.app/Contents/MacOS/ScreenZone

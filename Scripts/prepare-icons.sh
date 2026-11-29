#!/bin/bash
# Invoked by Xcode before signing; all generated intermediates stay under Dist.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
[[ $# -eq 1 ]] || { echo "usage: $0 bundle-resources-directory" >&2; exit 2; }
resources="$1"
source="$root/AppIcons/ScreenZone_AppIcon_1024.png"
[[ -f "$source" ]] || { echo "Missing app icon: $source" >&2; exit 1; }
mkdir -p "$root/Dist" "$resources"
work="$(mktemp -d "$root/Dist/.icons.XXXXXX")"
trap 'rm -rf "$work"' EXIT
width="$(sips -g pixelWidth "$source" | awk '/pixelWidth:/ {print $2}')"
height="$(sips -g pixelHeight "$source" | awk '/pixelHeight:/ {print $2}')"
[[ "$width" == 1024 && "$height" == 1024 ]] || { echo "Expected a 1024x1024 app icon, got ${width}x${height}" >&2; exit 1; }

# Xcode 26+ uses the system's current mask/appearance pipeline.
# An authored Icon Composer document is preferred if one is later provided.
# For the current flat PNG, generate a single full-bleed artwork layer.
major="${XCODE_VERSION_MAJOR:-}"
if [[ -z "$major" ]]; then
    major="$(xcodebuild -version | awk '/^Xcode / {split($2,a,"."); print a[1]*100}')"
fi
host_major="$(sw_vers -productVersion | awk -F. '{print $1}')"
requested_mode="${SCREENZONE_ICON_MODE:-auto}"
mode="$requested_mode"
case "$mode" in
    auto) if [[ "$major" -ge 2600 && "$host_major" -ge 26 ]]; then mode=modern; else mode=legacy; fi ;;
    modern|legacy) ;;
    *) echo "Invalid SCREENZONE_ICON_MODE: $mode" >&2; exit 2 ;;
esac
mkdir -p "$work/compiled"
if [[ "$mode" == modern ]]; then
    [[ "$major" -ge 2600 && "$host_major" -ge 26 ]] || { echo "Modern app icon requires macOS 26+ and Xcode 26+; use legacy mode on older build hosts" >&2; exit 1; }
    document="$work/AppIcon.icon"
    if [[ -d "$root/AppIcons/AppIcon.icon" ]]; then
        ditto "$root/AppIcons/AppIcon.icon" "$document"
    else
        mkdir -p "$document/Assets"
        cp "$source" "$document/Assets/Artwork.png"
        cat > "$document/icon.json" <<'JSON'
{
  "fill": { "solid": "srgb:0.14,0.16,0.19,1.0" },
  "groups": [
    {
      "name": "Artwork",
      "layers": [
        { "image-name": "Artwork.png", "name": "ScreenZone", "position": { "scale": 1, "translation-in-points": [0, 0] } }
      ],
      "specular": false,
      "translucency": { "enabled": false, "value": 0 }
    }
  ],
  "supported-platforms": { "squares": ["macOS"] }
}
JSON
    fi
    if ! xcrun actool "$document" --app-icon AppIcon --compile "$work/compiled" \
        --output-partial-info-plist "$work/icon-info.plist" \
        --minimum-deployment-target "${MACOSX_DEPLOYMENT_TARGET:-13.0}" --platform macosx --target-device mac \
        || [[ ! -s "$work/compiled/Assets.car" ]]; then
        if [[ "$requested_mode" == modern ]]; then
            echo "Modern icon compilation failed; explicit modern mode cannot fall back" >&2; exit 1
        fi
        echo "warning: modern icon compilation failed on this host; using transparent rounded ICNS fallback" >&2
        mode=legacy
        rm -rf "$work/compiled"
        mkdir -p "$work/compiled"
    fi
fi

# Always generate our own high-resolution compatible icon. This keeps the
# old-system shape predictable even when actool emits a lower-resolution fallback.
    # Clip the source to a
    # transparent rounded square at native resolution and create all icon sizes.
    xcrun swift "$root/Scripts/render-legacy-icon.swift" "$source" "$work/rounded.png"
    iconset="$work/AppIcon.iconset"
    mkdir -p "$iconset"
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$work/rounded.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "$double" "$double" "$work/rounded.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$work/compiled/AppIcon.icns"
    [[ -s "$work/compiled/AppIcon.icns" ]] || { echo "Legacy icon generation failed" >&2; exit 1; }

# Replace resources only after successful compilation. This removes stale
# modern assets when rebuilding with an older toolchain or testing legacy mode.
cp "$work/compiled/AppIcon.icns" "$resources/AppIcon.icns"
if [[ "$mode" == modern ]]; then
    cp "$work/compiled/Assets.car" "$resources/Assets.car"
else
    rm -f "$resources/Assets.car"
fi
echo "ScreenZone app icon: $mode -> $resources"

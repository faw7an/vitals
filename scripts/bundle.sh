#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin_path="$(swift build -c release --show-bin-path)"
output="${1:-$PWD/build}"
mkdir -p "$output"
stage="$(mktemp -d "$output/.vitals.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Vitals.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/Vitals.iconset"
install -m 755 "$bin_path/Vitals" "$app/Contents/MacOS/Vitals"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
"$bin_path/Vitals" --write-icon "$stage/icon.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$stage/icon.png" --out "$stage/Vitals.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$stage/icon.png" --out "$stage/Vitals.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$stage/Vitals.iconset" -o "$app/Contents/Resources/Vitals.icns"
# CI stamps the release version; local builds keep the version in Resources/Info.plist.
if [[ -n "${VITALS_VERSION:-}" ]]; then
    [[ "$VITALS_VERSION" =~ ^[0-9]+(\.[0-9]+){1,3}$ ]] || { echo "Invalid VITALS_VERSION: $VITALS_VERSION" >&2; exit 2; }
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VITALS_VERSION" "$app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${VITALS_BUILD:-$VITALS_VERSION}" "$app/Contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
rm -rf "$output/Vitals.app"
mv "$app" "$output/Vitals.app"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
destination="${1:-dist}"
swift build -c release --product Oplist
bin="$(swift build -c release --show-bin-path)"
stage="$(mktemp -d .build/app.XXXXXX)"
app="$stage/Oplist.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$stage/AppIcon.iconset" "$destination"
install -m 755 "$bin/Oplist" "$app/Contents/MacOS/Oplist"
# Remove the linker's local debug map, which includes absolute checkout paths.
xcrun strip -S -x "$app/Contents/MacOS/Oplist"
if LC_ALL=C grep -aFq "$HOME/" "$app/Contents/MacOS/Oplist"; then
    printf '%s\n' 'A local home path remains in the build.' >&2
    exit 1
fi
cp Scripts/Info.plist "$app/Contents/Info.plist"
xcrun swift Scripts/Icon.swift "$stage/AppIcon.iconset"
iconutil -c icns -o "$app/Contents/Resources/AppIcon.icns" "$stage/AppIcon.iconset"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
ditto "$app" "$destination/Oplist.app"
codesign --verify --strict --verbose=2 "$destination/Oplist.app"
printf 'Built %s/Oplist.app\n' "$destination"

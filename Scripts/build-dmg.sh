#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

destination="${1:-dist}"
mkdir -p .build "$destination"
stage="$(mktemp -d "$PWD/.build/dmg.XXXXXX")"
mount="$stage/mounted"
image="$stage/Oplist.dmg"
mounted=false
cleanup() {
    if [[ "$mounted" == true ]]; then
        hdiutil detach "$mount" -quiet || return 1
    fi
    rm -rf "$stage"
}
trap cleanup EXIT

# Only the app and the Applications shortcut belong on the disk image.
./Scripts/build-app.sh --universal "$stage/payload"
ln -s /Applications "$stage/payload/Applications"
hdiutil create -quiet -volname Oplist -srcfolder "$stage/payload" -fs HFS+ -format UDZO "$image"
hdiutil verify -quiet "$image"

# Verify the copy users will install, including both slices of the executable.
mkdir "$mount"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$image"
mounted=true
app="$mount/Oplist.app"
if [[ "$(readlink "$mount/Applications")" != /Applications || ! -x "$app/Contents/MacOS/Oplist" ]]; then
    echo 'The disk image is missing the app or the Applications shortcut.' >&2
    exit 1
fi
architectures="$(xcrun lipo -archs "$app/Contents/MacOS/Oplist")"
for architecture in arm64 x86_64; do
    if [[ " $architectures " != *" $architecture "* ]]; then
        printf 'Missing %s in the packaged app (%s)\n' "$architecture" "$architectures" >&2
        exit 1
    fi
done
codesign --verify --strict --all-architectures --verbose=2 "$app"
request='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'
version="$("$app/Contents/MacOS/Oplist" --mcp <<< "$request" | plutil -extract result.serverInfo.version raw -)"
if [[ "$version" != "$(plutil -extract CFBundleShortVersionString raw Scripts/Info.plist)" ]]; then
    echo 'The packaged MCP version does not match the release version.' >&2
    exit 1
fi
hdiutil detach -quiet "$mount"
mounted=false

mv "$image" "$destination/Oplist.dmg"
(cd "$destination" && shasum -a 256 Oplist.dmg > Oplist.dmg.sha256)
printf 'Built %s/Oplist.dmg and Oplist.dmg.sha256\n' "$destination"

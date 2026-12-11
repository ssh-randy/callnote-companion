#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/Callnote Companion.app"
mkdir -p "$app/Contents/MacOS" build/module-cache
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos13" -module-cache-path build/module-cache Sources/*.swift -o "build/CallnoteCompanion-$arch"
done
lipo -create build/CallnoteCompanion-arm64 build/CallnoteCompanion-x86_64 -output "$app/Contents/MacOS/CallnoteCompanion"
cp Info.plist "$app/Contents/"
if [[ -n "${CALLNOTE_SIGN_IDENTITY:-}" ]]; then
    codesign --force --options runtime --timestamp --sign "$CALLNOTE_SIGN_IDENTITY" "$app"
else
    codesign --force --sign - "$app"
fi

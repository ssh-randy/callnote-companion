#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="build/Callnote Companion.app"
mkdir -p "$app/Contents/MacOS" build/module-cache
swiftc -O -target "$(uname -m)-apple-macos13" -module-cache-path build/module-cache Sources/*.swift -o "$app/Contents/MacOS/CallnoteCompanion"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"

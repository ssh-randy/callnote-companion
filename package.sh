#!/bin/bash
set -eu
cd "$(dirname "$0")"
./build.sh
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "build/Callnote Companion.app" "$stage/Callnote Companion.app"
ln -s /Applications "$stage/Applications"
codesign --verify --strict "$stage/Callnote Companion.app"
hdiutil create -ov -volname "Callnote Companion" -srcfolder "$stage" -format UDZO "build/Callnote-Companion.dmg"

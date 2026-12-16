#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?请提供要打包的版本号}"
derived="${DERIVED_DATA_PATH:-$PWD/build/DerivedData}"
app="$derived/Build/Products/Release/Reader.app"
plist="$app/Contents/Info.plist"
test "$(plutil -extract CFBundleShortVersionString raw "$plist")" = "$version"
test "$(plutil -extract CFBundleIdentifier raw "$plist")" = com.kurt.reader
test "$(lipo -archs "$app/Contents/MacOS/Reader")" = arm64
codesign --verify --deep --strict "$app"

mkdir -p dist
archive="Reader-$version-macOS-arm64.zip"
ditto -c -k --keepParent --norsrc "$app" "dist/$archive"
cd dist
unzip -tq "$archive"
shasum -a 256 "$archive" > "$archive.sha256"
shasum -a 256 -c "$archive.sha256"

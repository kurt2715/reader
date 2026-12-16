#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

derived="${DERIVED_DATA_PATH:-$PWD/build/DerivedData}"
args=(-project Reader.xcodeproj -scheme Reader -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived")
xcodebuild "${args[@]}" -configuration Debug test
xcodebuild "${args[@]}" -configuration Release CODE_SIGN_IDENTITY=- build
app="$derived/Build/Products/Release/Reader.app"
codesign --verify --deep --strict "$app"
for resource in Assets.car AppIcon.icns Reader.js; do
    test -s "$app/Contents/Resources/$resource" || { echo "缺少资源 $resource" >&2; exit 1; }
done
cmp Resources/Reader.js "$app/Contents/Resources/Reader.js"
echo "已验证 $app"

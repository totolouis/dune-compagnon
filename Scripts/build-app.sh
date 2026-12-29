#!/bin/bash
# Build build/Dune.app.  UNIVERSAL=1 for Intel + Apple silicon, VERSION=1.2.3 to stamp a version.
set -euo pipefail
cd "$(dirname "$0")/.."
version="${VERSION:-0.1.0}"
flags=(-c release --product Dune)
if [ "${UNIVERSAL:-0}" = "1" ]; then flags+=(--arch arm64 --arch x86_64); fi
swift build "${flags[@]}"
bin="$(swift build "${flags[@]}" --show-bin-path)/Dune"

app=build/Dune.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Dune"
cp Resources/cat.png Resources/cat.json Resources/AppIcon.icns "$app/Contents/Resources/"
sed "s/@VERSION@/$version/g" Resources/Info.plist > "$app/Contents/Info.plist"
# Ad-hoc signature: enough to run locally, not notarized.
codesign --force --sign "${SIGN_IDENTITY:--}" "$app"
echo "Built $app ($version)"

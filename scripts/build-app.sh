#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
bundle="$build_dir/PluginShelf.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$build_dir/PluginShelf.iconset" dist
bins=()
for arch in arm64 x86_64; do
    triple="$arch-apple-macosx15.0"
    swift build -c release --triple "$triple" --product PluginShelf
    bin_dir=$(swift build -c release --triple "$triple" --show-bin-path)
    bins+=("$bin_dir/PluginShelf")
done
lipo -create "${bins[@]}" -output "$bundle/Contents/MacOS/PluginShelf"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
swift scripts/icon.swift "$build_dir/PluginShelf.iconset"
iconutil -c icns "$build_dir/PluginShelf.iconset" -o "$bundle/Contents/Resources/PluginShelf.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime --entitlements Resources/Automation.entitlements "$bundle"
codesign --verify --strict --all-architectures "$bundle"
ditto -c -k --keepParent "$bundle" "$build_dir/PluginShelf-universal.zip"
# Only replace the two products owned by this script.
ditto "$bundle" dist/PluginShelf.app
mv -f "$build_dir/PluginShelf-universal.zip" dist/PluginShelf-universal.zip
codesign --verify --strict --all-architectures dist/PluginShelf.app
shasum -a 256 dist/PluginShelf-universal.zip

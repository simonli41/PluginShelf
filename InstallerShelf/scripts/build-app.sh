#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

export MACOSX_DEPLOYMENT_TARGET=15.0
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
build_dir="$(mktemp -d)"
trap 'rm -rf "$build_dir"' EXIT
bundle="$build_dir/InstallerShelf.app"
output="${DIST_DIR:-dist}"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$build_dir/InstallerShelf.iconset" "$output"

read -r -a architectures <<< "${BUILD_ARCHS:-arm64 x86_64}"
archive=InstallerShelf-universal.zip
if [[ "${#architectures[@]}" -eq 1 ]]; then
    archive="InstallerShelf-${architectures[0]}.zip"
fi
bins=()
for arch in "${architectures[@]}"; do
    flags=(--scratch-path ".build/package-$sdk_version" --sdk "$sdk_path"
        --triple "$arch-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
        -Xlinker -platform_version -Xlinker macos -Xlinker "$MACOSX_DEPLOYMENT_TARGET" -Xlinker "$sdk_version")
    if (( ${sdk_version%%.*} >= 27 )); then
        flags+=(-Xswiftc -D -Xswiftc SHELF_MACOS27_SDK)
    fi
    swift build -c release "${flags[@]}" --product InstallerShelf
    bin_dir="$(swift build -c release "${flags[@]}" --show-bin-path)"
    bins+=("$bin_dir/InstallerShelf")
done

lipo -create "${bins[@]}" -output "$bundle/Contents/MacOS/InstallerShelf"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
cp LICENSE "$bundle/Contents/Resources/LICENSE"
swift scripts/icon.swift "$build_dir/InstallerShelf.iconset"
iconutil -c icns "$build_dir/InstallerShelf.iconset" -o "$bundle/Contents/Resources/InstallerShelf.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime "$bundle"
codesign --verify --strict --all-architectures "$bundle"
ditto -c -k --keepParent "$bundle" "$build_dir/$archive"
ditto "$bundle" "$output/InstallerShelf.app"
mv -f "$build_dir/$archive" "$output/$archive"
codesign --verify --strict --all-architectures "$output/InstallerShelf.app"
shasum -a 256 "$output/$archive"

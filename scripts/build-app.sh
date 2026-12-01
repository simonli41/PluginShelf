#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=15.0
sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
sdk_version="$(xcrun --sdk macosx --show-sdk-version)"
if [[ -n "${REQUIRED_SDK_VERSION:-}" && "$sdk_version" != "$REQUIRED_SDK_VERSION" ]]; then
    echo "Required macOS SDK $REQUIRED_SDK_VERSION, selected $sdk_version ($sdk_path)" >&2
    exit 1
fi
scratch_path=".build/packaging-sdk-$sdk_version"
export SDKROOT="$sdk_path"
build_dir=$(mktemp -d)
trap 'rm -rf "$build_dir"' EXIT
bundle="$build_dir/PluginShelf.app"
output="${DIST_DIR:-dist}"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$build_dir/PluginShelf.iconset" "$output"
read -r -a architectures <<< "${BUILD_ARCHS:-arm64 x86_64}"
archive=PluginShelf-universal.zip
if [[ "${#architectures[@]}" -eq 1 ]]; then
    archive="PluginShelf-${architectures[0]}.zip"
fi
bins=()
for arch in "${architectures[@]}"; do
    triple="$arch-apple-macosx$MACOSX_DEPLOYMENT_TARGET"
    build_flags=(--build-system native --scratch-path "$scratch_path" --triple "$triple" --sdk "$sdk_path")
    if (( ${sdk_version%%.*} >= 27 )); then
        build_flags+=(-Xswiftc -D -Xswiftc SHELF_REQUIRE_NATIVE_GLASS)
    fi
    swift build -c release "${build_flags[@]}" --product PluginShelf
    bin_dir=$(swift build -c release "${build_flags[@]}" --show-bin-path)
    bins+=("$bin_dir/PluginShelf")
done
lipo -create "${bins[@]}" -output "$bundle/Contents/MacOS/PluginShelf"
for arch in "${architectures[@]}"; do
    xcrun vtool -arch "$arch" -show-build "$bundle/Contents/MacOS/PluginShelf" |
        awk -v sdk="$sdk_version" -v minimum="$MACOSX_DEPLOYMENT_TARGET" '
            $1 == "sdk" && $2 == sdk { seenSDK = 1 }
            $1 == "minos" && $2 == minimum { seenMinimum = 1 }
            END { exit !(seenSDK && seenMinimum) }' || {
                echo "Unexpected SDK or deployment target in $arch binary" >&2
                exit 1
            }
done
cp Resources/Info.plist "$bundle/Contents/Info.plist"
swift scripts/icon.swift "$build_dir/PluginShelf.iconset"
iconutil -c icns "$build_dir/PluginShelf.iconset" -o "$bundle/Contents/Resources/PluginShelf.icns"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime --entitlements Resources/Automation.entitlements "$bundle"
codesign --verify --strict --all-architectures "$bundle"
ditto -c -k --keepParent "$bundle" "$build_dir/$archive"
# Only replace the two products owned by this script.
ditto "$bundle" "$output/PluginShelf.app"
mv -f "$build_dir/$archive" "$output/$archive"
codesign --verify --strict --all-architectures "$output/PluginShelf.app"
shasum -a 256 "$output/$archive"

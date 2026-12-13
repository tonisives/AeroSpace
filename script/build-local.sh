#!/usr/bin/env bash
# Build the app and CLI in the shared macOS build worker, into .release
set -euo pipefail
cd "$(dirname "$0")/.."

git update-index -q --refresh || true
if ! git diff --quiet HEAD; then
    echo "Commit your changes first. The binaries report the commit they were built from" >&2
    exit 1
fi

version=$(git describe --tags --abbrev=0 --match 'v*')
hash=$(git rev-parse HEAD)
bins=(aerospace AeroSpaceApp)

rm -rf .release && mkdir .release

# SwiftPM doesn't track the build info file, so a binary with unchanged sources keeps the previous commit hash.
# Removing the binaries forces a relink
# shellcheck disable=SC2016
~/.agents/scripts/buildctl run --cwd "$PWD" \
    --output ".build/release/aerospace=$PWD/.release/aerospace" \
    --output ".build/release/AeroSpaceApp=$PWD/.release/AeroSpaceApp" \
    -- /bin/bash -lc '
        set -e
        export DEVELOPER_DIR="${BUILD_SERVICE_XCODE_DEVELOPER_DIR:?}"
        export SDKROOT="$DEVELOPER_DIR/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
        info="$PWD/.build-info.txt"
        printf "%s\n%s\n%.8s\n" "$1" "$2" "$2" > "$info"
        shift 2
        for bin in "$@"; do
            rm -f ".build/release/$bin"
            swift build --build-system native --sdk "$SDKROOT" -c release -j 4 --product "$bin" \
                -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __aero_build -Xlinker "$info"
        done
    ' -- "${version#v}" "$hash" "${bins[@]}"

for bin in "${bins[@]}"; do
    if ! grep -aq "$hash" ".release/$bin"; then
        echo ".release/$bin was not built from $hash" >&2
        exit 1
    fi
done
echo "Built ${version#v} $hash in .release"

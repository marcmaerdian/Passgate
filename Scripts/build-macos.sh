#!/bin/sh
#
#  Passgate
#
#  Builds `passgate` and `passgate-askpass` as universal binaries (arm64 and x86_64) and packs
#  them into dist/passgate-macos-universal.tar.gz, the archive the Homebrew formula installs.
#  Runs on macOS with an Xcode that has Swift 6.4.
#
set -eu

cd "$(dirname "$0")/.."
SWIFT="${SWIFT:-swift}"
ARCHS="--arch arm64 --arch x86_64"
mkdir -p dist

# One product per call: with several --product flags, swift build only builds the last one.
for product in passgate passgate-askpass; do
    # shellcheck disable=SC2086
    "$SWIFT" build -c release $ARCHS --product "$product"
done
# shellcheck disable=SC2086
bin="$("$SWIFT" build -c release $ARCHS --show-bin-path)"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
for product in passgate passgate-askpass; do
    archs="$(lipo -archs "$bin/$product")"
    case "$archs" in
        *arm64*x86_64*|*x86_64*arm64*) ;;
        *) echo "$product is not universal: $archs" >&2; exit 1 ;;
    esac
    cp "$bin/$product" "$stage/"
done
cp LICENSE "$stage/"

tar -czf dist/passgate-macos-universal.tar.gz -C "$stage" passgate passgate-askpass LICENSE
tar -tzf dist/passgate-macos-universal.tar.gz
shasum -a 256 dist/passgate-macos-universal.tar.gz

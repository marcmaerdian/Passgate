#!/bin/sh
#
#  Passgate
#
#  Builds the static Linux helper `passgate-remote` for x86_64 and aarch64 into dist/,
#  with a SHA256SUMS file. Runs on macOS and on Linux (the release workflow). Needs the open
#  source Swift toolchain and the matching Swift Static Linux SDK, see the README.
#
set -eu

cd "$(dirname "$0")/.."
SWIFT="${SWIFT:-swift}"
mkdir -p dist

for arch in x86_64 aarch64; do
    sdk="$arch-swift-linux-musl"
    # -s strips the symbols: about 6 MB instead of 36 MB.
    "$SWIFT" build -c release --swift-sdk "$sdk" --product passgate-remote -Xlinker -s
    bin="$("$SWIFT" build -c release --swift-sdk "$sdk" --show-bin-path)/passgate-remote"
    cp "$bin" "dist/passgate-remote-linux-$arch"
    if command -v file >/dev/null 2>&1; then
        file "dist/passgate-remote-linux-$arch"
    fi
done

# sha256sum on Linux, shasum on macOS; both write the same format.
cd dist
if command -v sha256sum >/dev/null 2>&1; then
    sha256sum passgate-remote-linux-* > SHA256SUMS
else
    shasum -a 256 passgate-remote-linux-* > SHA256SUMS
fi
cat SHA256SUMS

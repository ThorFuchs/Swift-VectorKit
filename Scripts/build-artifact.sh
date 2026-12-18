#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Builds the Rust bridge for one target and prelinks it into a static archive
# that exports only the C API (Rust/exports.txt). The Rust standard library and
# all dependencies become private, so the archive can share an app with other
# Rust libraries such as the Swift-Typst bridge (see Spike/LinkProbe).
# Usage: Scripts/build-artifact.sh <rust-target>
set -eu
target=${1:?"Usage: build-artifact.sh <rust-target>"}
case "$target" in
  aarch64-apple-darwin) triple=arm64-apple-macos15.0 sdk=macosx ;;
  x86_64-apple-darwin) triple=x86_64-apple-macos15.0 sdk=macosx ;;
  aarch64-apple-ios) triple=arm64-apple-ios18.0 sdk=iphoneos ;;
  aarch64-apple-ios-sim) triple=arm64-apple-ios18.0-simulator sdk=iphonesimulator ;;
  x86_64-apple-ios) triple=x86_64-apple-ios18.0-simulator sdk=iphonesimulator ;;
  aarch64-apple-visionos) triple=arm64-apple-xros2.0 sdk=xros ;;
  aarch64-apple-visionos-sim) triple=arm64-apple-xros2.0-simulator sdk=xrsimulator ;;
  *) echo "Unsupported Rust target: $target" >&2; exit 1 ;;
esac
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
# No global *_DEPLOYMENT_TARGET: it also applies to the host proc-macro libraries Cargo
# builds, which then fail to load. The bridge has no C code, and Rust's own minimum
# deployment targets are below the package's.
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$root/.build/rust}"
cargo build --manifest-path "$root/Rust/Cargo.toml" --locked --release --target "$target"

out="$root/.build/artifacts/$target"
mkdir -p "$out"
# Always Xcode's default toolchain: an open-source Swift toolchain selected by
# TOOLCHAINS brings its own clang, whose relocatable link treats the export
# list differently.
unset TOOLCHAINS
sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
# A relocatable link through the clang driver, which passes the platform version to ld.
xcrun clang -target "$triple" -isysroot "$sysroot" -r -nostdlib \
  -Wl,-exported_symbols_list,"$root/Rust/exports.txt" \
  -Wl,-all_load "$CARGO_TARGET_DIR/$target/release/libvectorkit_bridge.a" \
  -o "$out/vectorkit_bridge.o"
rm -f "$out/libvectorkit_bridge.a"
xcrun libtool -static -o "$out/libvectorkit_bridge.a" "$out/vectorkit_bridge.o" 2>/dev/null
rm "$out/vectorkit_bridge.o"

exported=$(nm -gU "$out/libvectorkit_bridge.a" | awk 'NF == 3 { print $3 }' | sort)
expected=$(sort "$root/Rust/exports.txt")
if [ "$exported" != "$expected" ]; then
  echo "Exported symbols differ from Rust/exports.txt:" >&2
  printf '%s\n' "$exported" | diff - "$root/Rust/exports.txt" >&2 || true
  exit 1
fi
printf '%s: %s bytes, %s exported symbols\n' "$target" "$(wc -c < "$out/libvectorkit_bridge.a" | tr -d ' ')" "$(printf '%s\n' "$exported" | wc -l | tr -d ' ')"

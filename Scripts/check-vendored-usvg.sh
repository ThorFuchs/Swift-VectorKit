#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Checks that Rust/vendor/usvg is the published crate plus Rust/vendor/usvg.patch.
# Usage: Scripts/check-vendored-usvg.sh
set -eu
root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
version=0.47.0
checksum=d46cf96c5f498d36b7a9693bc6a7075c0bb9303189d61b2249b0dc3d309c07de

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
curl --fail --silent --show-error --location --retry 5 \
  --output "$work/usvg.crate" "https://static.crates.io/crates/usvg/usvg-$version.crate"
actual=$(python3 -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$work/usvg.crate")
[ "$actual" = "$checksum" ] || { echo "error: usvg $version has checksum $actual" >&2; exit 1; }
tar -xzf "$work/usvg.crate" -C "$work"
patch -s -p1 -d "$work/usvg-$version" < "$root/Rust/vendor/usvg.patch"
diff -r "$work/usvg-$version" "$root/Rust/vendor/usvg"
echo "Rust/vendor/usvg is usvg $version with usvg.patch"

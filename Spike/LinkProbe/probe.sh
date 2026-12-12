#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Can two Rust static libraries, each with its own copy of the Rust standard library,
# be linked into one Apple binary? Compares a naive link with prelinked archives that
# export only their C entry points (ld -r -exported_symbols_list).
# Usage: Spike/LinkProbe/probe.sh <rust-target> <clang-target> <sdk> [run]
set -eu
rust_target=$1 clang_target=$2 sdk=$3 run=${4:-}
cd "$(dirname "$0")"
out=".build/$rust_target"
rm -rf "$out" && mkdir -p "$out"
sysroot=$(xcrun --sdk "$sdk" --show-sdk-path)
for crate in alpha beta; do
  cargo build --quiet --manifest-path "$crate/Cargo.toml" --release --target "$rust_target"
  cp "$crate/target/$rust_target/release/lib$crate.a" "$out/lib$crate.a"
done
echo "## $rust_target"
for archive in "$out"/*.a; do echo "$(wc -c < "$archive" | tr -d ' ') $archive"; done
echo "Global symbols defined by both archives (sample):"
nm -gU "$out/libalpha.a" 2>/dev/null | awk 'NF==3{print $3}' | sort -u > "$out/alpha.syms"
nm -gU "$out/libbeta.a" 2>/dev/null | awk 'NF==3{print $3}' | sort -u > "$out/beta.syms"
comm -12 "$out/alpha.syms" "$out/beta.syms" | tee "$out/shared.syms" | head -5
echo "shared global symbols: $(wc -l < "$out/shared.syms")"

link() { # name, archives...
  name=$1; shift
  if xcrun clang -target "$clang_target" -isysroot "$sysroot" -o "$out/$name" main.c "$@" > "$out/$name.log" 2>&1; then
    echo "$name: linked"
    if [ -n "$run" ]; then
      if "$out/$name" 2>/dev/null; then echo "$name: ran correctly"; else echo "$name: WRONG RESULT"; return 1; fi
    fi
  else
    echo "$name: LINK FAILED"; grep -m3 -i "duplicate\|error" "$out/$name.log" || true; return 1
  fi
}

link naive "$out/libalpha.a" "$out/libbeta.a" || naive_failed=1

for crate in alpha beta; do
  # A relocatable link through the clang driver, which passes the platform version to ld.
  xcrun clang -target "$clang_target" -isysroot "$sysroot" -r -nostdlib \
    -Wl,-exported_symbols_list,"$crate.exports" -Wl,-all_load "$out/lib$crate.a" \
    -o "$out/$crate-hidden.o" 2> "$out/$crate-ld.log" || { cat "$out/$crate-ld.log"; exit 1; }
  xcrun libtool -static -o "$out/lib$crate-hidden.a" "$out/$crate-hidden.o" 2>/dev/null
  echo "lib$crate-hidden.a exports: $(nm -gU "$out/lib$crate-hidden.a" | awk 'NF==3{print $3}' | tr '\n' ' ')"
done
link hidden "$out/libalpha-hidden.a" "$out/libbeta-hidden.a"
if [ -n "${naive_failed:-}" ]; then echo "naive link: failed"; else echo "naive link: succeeded"; fi

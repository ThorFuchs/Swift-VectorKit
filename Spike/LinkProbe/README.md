# Probe: two Rust static libraries in one Apple binary

**Question.** An app may link Swift-Typst's Rust bridge and Swift-VectorKit's
Rust bridge. Each Rust static library contains its own copy of the Rust
standard library. Can both be linked into one binary?

**Setup.** Two minimal crates (`alpha`, `beta`) built as `staticlib` with the
Swift-Typst release profile (fat LTO, one codegen unit, `panic = "unwind"`).
Each formats strings and catches a panic. `main.c` calls both. `probe.sh` links
them naively and as prelinked archives that export only their C entry points:

```sh
clang -target <target> -isysroot <sdk> -r -nostdlib \
  -Wl,-exported_symbols_list,alpha.exports -Wl,-all_load libalpha.a -o alpha-hidden.o
libtool -static -o libalpha-hidden.a alpha-hidden.o
```

**Result** (CI run 48880724313, `xcode-27` runner, Xcode 27.2, Rust 1.94.1):

| Target | Shared global symbols | Naive link | Prelinked, C symbols only |
| --- | ---: | --- | --- |
| macOS arm64 | 607 | fails: duplicate `_rust_eh_personality`, `std::panicking::EMPTY_PANIC` | links and runs; both caught panics work |
| iOS Simulator arm64 | 607 | fails (same symbols) | links |
| iOS device arm64 | 607 | fails (same symbols) | links |

**Consequence.** Every Rust bridge in the engine family must ship as a
prelinked archive that exports only its C API. Then any combination of
packages links, and each keeps its own release cadence. Swift-Typst needs the
same step before an app can use it together with Swift-VectorKit. Apple's
`ld -r` requires a platform version, so the relocatable link goes through the
clang driver with the target triple.

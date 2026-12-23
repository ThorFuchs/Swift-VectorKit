# Contributing

Thanks for helping improve Swift-VectorKit. Open an issue for a reproducible bug
or a focused proposal before starting larger work, then submit a pull request
against `main`.

## Set up

Use macOS with Xcode 27.2 or newer (Swift 6.4) and Rust 1.95.0 with the Apple
targets you build.

```sh
rustup toolchain install 1.95.0 && rustup default 1.95.0
rustup target add aarch64-apple-darwin aarch64-apple-ios-sim
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim
swift test
SWIFT_VECTORKIT_BENCHMARK=1 swift test -c release --filter RenderBenchmark   # timings for the README
cargo test --manifest-path Rust/Cargo.toml --release
Scripts/build-docc.sh                          # DocC and symbol documentation
Scripts/license-inventory.py --check           # after dependency changes: --write
```

CI runs these steps, the iOS Simulator tests, clippy, `shellcheck` and the
license gate; see the [workflow](.github/workflows/ci.yml).

## Make a change

- Keep changes focused, and add a regression test for every behavioral fix.
- Treat SVG as untrusted: never load files or URLs, and keep limits in place.
- Keep the C interface in `Rust/include` and `Rust/exports.txt` in sync; the
  build fails if the prelinked archive exports anything else.
- Every Rust entry point catches panics; never let unwinding cross the C API.
- Document every public symbol; `Scripts/build-docc.sh` fails on undocumented
  public API and on DocC warnings.
- Dependency updates must keep every license permissive; regenerate the
  inventory and review it.
- Adopt a dependency version only after it has been public for two weeks.
  `Scripts/check-dependency-age.py` checks `Rust/Cargo.lock` in CI, and
  Dependabot waits as long. usvg, resvg, krilla and krilla-svg are updated
  together by hand, because usvg must match the version krilla-svg uses. The
  bridge builds a patched copy of usvg; see `Rust/vendor/README.md`.
- Add an entry to [CHANGELOG.md](CHANGELOG.md).

## Licensing and conduct

Contributions are licensed under the [Apache License 2.0](LICENSE), section 5.
Follow the [Code of Conduct](CODE_OF_CONDUCT.md), and report vulnerabilities
privately as described in [SECURITY.md](SECURITY.md).

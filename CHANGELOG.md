# Changelog

## 0.4.0 (2026-12-24)

`Package.swift` points at the bridge-v0.3.0 asset.

- Combined emoji, flags and skin tones are drawn next to other text. Before,
  such a label kept boxes for every character missing from its font. The bridge
  builds usvg 0.47 with a patched font fallback; see `Rust/vendor/README.md`.
- Fallback glyphs use the weight closest to the text's. Before, Japanese could
  come out hairline thin, and bold had no effect.
- `VectorFontSet.system` and `coreText(...)` include the system's fallback
  families, for example for Japanese, Korean and emoji. Pass `fallbacks: false`
  for only the named families.
- Fonts whose glyphs can't be read, such as PingFang with its `hvgl` outlines,
  are left out and replaced by another font. Before, their text was blank.
- Emoji are drawn on iOS too. The images in its emoji font are in a private
  format, so CoreText draws the emoji a document uses, as images.

## 0.3.0 (2026-12-18)

- visionOS 2 or later is supported. `Package.swift` points at the
  bridge-v0.2.0 asset, which adds visionOS device and simulator slices to the
  macOS and iOS ones, and CI builds the package for the visionOS Simulator.
- The bridge builds with Rust 1.95.0, the first release with a prebuilt
  standard library for visionOS, and `Scripts/build-xcframework.sh` builds the
  visionOS device and simulator slices by default. The Release bridge workflow
  installs those targets and builds the package for visionOS against the
  asset. The license inventory of the Rust standard library is the 1.95.0 one.

## 0.2.0 (2026-12-13)

### Breaking changes

- The package now requires macOS 15 and iOS 18 or later, the platform floor
  shared by every package in the engine portfolio. The bridge build targets
  the same versions; 0.2.0 keeps using the published bridge-v0.1.0 asset.

## 0.1.0 (2026-12-12)

- `VectorRenderer` converts SVG to a one-page vector PDF (searchable text,
  subset fonts) or a PNG, synchronously and safely from any thread.
- `VectorFontSet` with CoreText fonts (`system`, `coreText(...)`) or font data;
  fonts that can't be read as files are rebuilt from their tables.
- `SVGFlattener` turns WebKit-rendered SVG with `<foreignObject>` labels into
  static SVG.
- Hardened parsing: no DTDs, node, size and pixel limits, no file or network
  access for images.
- Rust bridge (usvg 0.47, krilla 0.8, resvg 0.47) prelinked to export only its
  C API.
- The bridge ships as a release asset (`bridge-v…`) referenced by URL and
  checksum; a local build in `Artifacts/` takes precedence. The asset contains
  the license inventory of the 80 linked crates, krilla's upstream notices and
  source, and the Rust standard library's licenses.

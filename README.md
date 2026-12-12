# Swift-VectorKit

SVG to vector PDF and PNG for Apple platforms, without WebKit.

Swift-VectorKit is the shared rendering core of the Swift engine packages
(Swift-Mermaid, Swift-KaTeX, Swift-ECharts and their successors). Engines
produce SVG; VectorKit turns it into a searchable vector PDF or a PNG in a few
milliseconds, on any thread, with the system's fonts.

> **Status:** in development, not released. The API may change before 0.1.0.

## How it works

- A Rust bridge built from [usvg](https://github.com/linebender/resvg) (parsing),
  [krilla](https://github.com/LaurenzV/krilla) with krilla-svg (vector PDF) and
  [resvg](https://github.com/linebender/resvg) (PNG), shipped as a prelinked
  XCFramework that exports only its C API, so it can share an app with other
  Rust libraries such as the Swift-Typst bridge
  ([why](Spike/LinkProbe/README.md)).
- Fonts come from CoreText: the system font for `sans-serif`, common families
  by name, and `-apple-system`/`system-ui` mapped to the system font.
- `SVGFlattener` turns SVG rendered in WebKit, with HTML labels in
  `<foreignObject>`, into static SVG at the browser's exact layout
  ([experiment](https://github.com/ThorFuchs/Swift-Mermaid/tree/experiment/svg-to-pdf/Experiments/SVGToPDF)).

## Usage

```swift
import VectorKit

let renderer = VectorRenderer()               // fonts: .system
let pdf = try renderer.pdf(from: svg)         // VectorPDF: data and size in points
let png = try renderer.png(from: svg, scale: 2)
```

## Security and limits

SVG is treated as untrusted input: DTDs are rejected, XML nodes are limited to
1,000,000, SVG text to 32 MiB and PNGs to 64 million pixels. `<image>` draws
only embedded PNG, JPEG, GIF and WebP data; files and URLs are never loaded,
and nested SVG images, scripts, animations and links are ignored.

## Building

Requires Xcode 27.2, Swift 6.4 tools and Rust 1.94.1 with the Apple targets.

```sh
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim   # or no arguments for every target
swift test
cargo test --manifest-path Rust/Cargo.toml --release
```

Supported platforms: macOS 14 and iOS 17 or later. visionOS is a tier 3 Rust
target without a prebuilt standard library; supporting it needs a pinned
nightly toolchain with `build-std`, which is an open decision.

## License

Apache License 2.0. The Rust dependencies are MIT, Apache-2.0 or similarly
permissive; a full third-party license inventory ships with the first release.

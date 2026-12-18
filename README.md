# Swift-VectorKit

[![Version](https://img.shields.io/github/v/tag/ThorFuchs/Swift-VectorKit?sort=semver&filter=%21bridge-%2A&label=version)](https://github.com/ThorFuchs/Swift-VectorKit/tags)
[![CI](https://github.com/ThorFuchs/Swift-VectorKit/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ThorFuchs/Swift-VectorKit/actions/workflows/ci.yml)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-orange.svg)](https://www.swift.org)
[![Platforms](https://img.shields.io/badge/platforms-macOS%2015%20%7C%20iOS%2018-lightgrey.svg)](#requirements)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)

SVG to vector PDF and PNG for Apple platforms, without WebKit.

Swift-VectorKit is the shared rendering core of the Swift diagram engines
(Swift-ECharts, Swift-Vega-Lite, Swift-AntV, Swift-GraphViz and
Swift-PlantUML). Engines produce SVG; VectorKit turns it into a searchable
vector PDF or a PNG in a few milliseconds, on any thread, with the system's
fonts.

## Installation

Add the package to `Package.swift`:

```swift
.package(url: "https://github.com/ThorFuchs/Swift-VectorKit.git", from: "0.2.0"),
```

and the product `VectorKit` to your target. SwiftPM downloads the prebuilt
bridge from the GitHub release; no Rust toolchain is needed.

## Performance

Release build on the GitHub Actions `xcode-27` macOS runner (Xcode 27.2), measured
by `SWIFT_VECTORKIT_BENCHMARK=1 swift test -c release --filter RenderBenchmark`
(CI run of 2026-12-16 on `64d8d7e`; absolute times vary with hardware and load):

| SVG from the test fixtures | PDF | PNG at 2x |
| --- | --- | --- |
| ECharts bar chart | 3.7 ms | 11.5 ms |
| ECharts gauge | 3.3 ms | 16.8 ms |
| Mermaid flowchart | 12.7 ms | 34.3 ms |
| Mermaid class diagram | 11.1 ms | 20.8 ms |

The first PDF in a process (the Mermaid flowchart, including loading the system fonts) took 12.9 ms.

## Requirements

- Swift 6.4 tools and Xcode 27.2 or newer.
- macOS 15 or iOS 18. visionOS follows with the next bridge release (see
  [Building](#building)).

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

Requires Xcode 27.2, Swift 6.4 tools and Rust 1.95.0 with the Apple targets.

```sh
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
Scripts/build-xcframework.sh aarch64-apple-darwin aarch64-apple-ios-sim   # or no arguments for every target
swift test
cargo test --manifest-path Rust/Cargo.toml --release
```

Supported platforms: macOS 15 and iOS 18 or later. Since Rust 1.95 visionOS
(`aarch64-apple-visionos`, `-sim`) is a tier 2 Rust target with a prebuilt
standard library, so `Scripts/build-xcframework.sh` builds it by default; the
package declares visionOS once a bridge release carries those slices.

## Releasing the bridge

Apps resolve the bridge as a release asset; `Package.swift` names the release
and its checksum, and a local build in `Artifacts/` takes precedence.

1. Create the GitHub release (for example `bridge-v0.1.0`).
2. Run the **Release bridge** workflow with that release name. It builds every
   Apple target, tests the asset, uploads it, and prints the checksum.
3. Run `Scripts/set-bridge-release.py bridge-v0.1.0 <checksum>` and commit.

`Scripts/make-release-asset.sh` builds the same asset locally.

## Documentation

The DocC reference and guides are published on the [Swift Package
Index](https://swiftpackageindex.com/ThorFuchs/Swift-VectorKit). Run
`Scripts/build-docc.sh` to validate and build them locally.

## Related projects

Swift-VectorKit is the shared rendering core of the Swift diagram family:
Swift-ECharts, Swift-Vega-Lite, Swift-AntV, Swift-GraphViz and Swift-PlantUML
draw their PDF and PNG with it.
[Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) puts the engines
behind one API.

| Package | What it is |
| --- | --- |
| [Swift-Diagrams](https://github.com/ThorFuchs/Swift-Diagrams) | One API for every engine below: a registry that finds the engine by fence or file extension, shared request, artwork and error types, and the adapters. Apps that show more than one kind of diagram depend on this. |
| [Swift-Mermaid](https://github.com/ThorFuchs/Swift-Mermaid) | Mermaid diagrams (flowcharts, sequence, class, state, Gantt and more), drawn by bundled Mermaid in offscreen WebKit. |
| [Swift-PlantUML](https://github.com/ThorFuchs/Swift-PlantUML) | PlantUML diagrams, drawn by PlantUML's JavaScript build in JavaScriptCore with Graphviz from Swift-GraphViz. |
| [Swift-GraphViz](https://github.com/ThorFuchs/Swift-GraphViz) | DOT graphs with all eight Graphviz layout engines, from a Rust port of Graphviz linked into the app. |
| [Swift-Vega-Lite](https://github.com/ThorFuchs/Swift-Vega-Lite) | Vega-Lite charts from JSON, drawn in JavaScriptCore. |
| [Swift-ECharts](https://github.com/ThorFuchs/Swift-ECharts) | Apache ECharts charts from JSON, drawn in JavaScriptCore. |
| [Swift-AntV](https://github.com/ThorFuchs/Swift-AntV) | AntV G2 charts from JSON, drawn in JavaScriptCore. |
| [Swift-Diagram-Gallery](https://github.com/ThorFuchs/Swift-Diagram-Gallery) | A macOS demo app with every engine's examples side by side and a playground. |

Beyond diagrams:

| Package | Relationship |
| --- | --- |
| [Swift-Typst](https://github.com/ThorFuchs/Swift-Typst) | Embedded Typst; its Rust bridge shares an app with VectorKit's because each exports only its C API. |

## Contributing and support

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull request, ask
questions and report bugs as described in [SUPPORT.md](SUPPORT.md), and report
vulnerabilities privately as described in [SECURITY.md](SECURITY.md). Everyone
taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## License

Apache License 2.0. The Rust bridge links 80 crates under MIT, Apache-2.0, BSD,
Zlib, ISC, Unicode-3.0 and similar permissive licenses; see
[THIRD-PARTY.md](THIRD-PARTY.md) and the texts in [`Licenses/Rust`](Licenses/Rust),
which also ship inside the XCFramework. CI fails if a dependency's license
isn't allowed or the inventory is out of date
(`Scripts/license-inventory.py --write` regenerates it).

// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import PackageDescription

// The Rust bridge is a prebuilt, prelinked XCFramework. Build it locally with
// `Scripts/build-xcframework.sh` (all targets) or pass only the targets you
// need, for example `Scripts/build-xcframework.sh aarch64-apple-darwin`.
let package = Package(
    name: "Swift-VectorKit",
    // visionOS needs Rust's standard library built from source (a tier 3 target); not yet included.
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "VectorKit", targets: ["VectorKit"]),
    ],
    targets: [
        .binaryTarget(name: "CVectorKitBridge", path: "Artifacts/CVectorKitBridge.xcframework"),
        .target(name: "VectorKit", dependencies: ["CVectorKitBridge"], resources: [.copy("Resources/flatten-svg.js")]),
        .testTarget(name: "VectorKitTests", dependencies: ["VectorKit"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v6]
)

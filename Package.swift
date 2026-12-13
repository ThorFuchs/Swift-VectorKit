// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import Foundation
import PackageDescription

// The Rust bridge is a prebuilt XCFramework, prelinked to export only its C API.
// Apps resolve the release asset below. Contributors build it locally with
// `Scripts/build-xcframework.sh`; a local build in Artifacts/ takes precedence.
// `Scripts/set-bridge-release.py` updates the release and checksum.
let bridgeRelease = "bridge-v0.1.0"
let bridgeChecksum = "f070cde8b59c82dbe66e0d8f7a247995ed74a3b41e1f0929561509160debfa7e"

let localBridge = "Artifacts/CVectorKitBridge.xcframework"
let bridge: Target = FileManager.default.fileExists(atPath: Context.packageDirectory + "/" + localBridge)
    ? .binaryTarget(name: "CVectorKitBridge", path: localBridge)
    : .binaryTarget(
        name: "CVectorKitBridge",
        url: "https://github.com/ThorFuchs/Swift-VectorKit/releases/download/\(bridgeRelease)/CVectorKitBridge.xcframework.zip",
        checksum: bridgeChecksum
    )

let package = Package(
    name: "Swift-VectorKit",
    // visionOS needs Rust's standard library built from source (a tier 3 target);
    // engine packages keep their WebKit PDF path there.
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "VectorKit", targets: ["VectorKit"]),
    ],
    targets: [
        bridge,
        .target(name: "VectorKit", dependencies: ["CVectorKitBridge"], resources: [.copy("Resources/flatten-svg.js")]),
        .testTarget(name: "VectorKitTests", dependencies: ["VectorKit"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageModes: [.v6]
)

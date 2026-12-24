// swift-tools-version: 6.4
// SPDX-License-Identifier: Apache-2.0
import Foundation
import PackageDescription

// The Rust bridge is a prebuilt XCFramework, prelinked to export only its C API.
// Apps resolve the release asset below. Contributors build it locally with
// `Scripts/build-xcframework.sh`; a local build in Artifacts/ takes precedence.
// `Scripts/set-bridge-release.py` updates the release and checksum.
let bridgeRelease = "bridge-v0.3.0"
let bridgeChecksum = "b9955f5e887fa1a8393aeaca764438a191062e34a9fb8f32b4ec8363c3436a9c"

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
    platforms: [.macOS(.v15), .iOS(.v18), .visionOS(.v2)],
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

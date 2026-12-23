// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import Testing
@testable import VectorKit

enum Fixtures {
    /// Engine output from the SVG-to-PDF experiment, with a word each must contain.
    static let all: [(name: String, word: String)] = [
        ("echarts-bar", "Weekly sales"), ("echarts-gauge", "Score"), ("mermaid-flowchart", "Subroutine"), ("mermaid-class", "Library"),
    ]

    static func svg(_ name: String) throws -> String {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Fixtures"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Keeps a rendering for visual review when `VECTORKIT_TEST_OUTPUT` names a directory.
    static func save(_ data: Data, as name: String) {
        guard let directory = ProcessInfo.processInfo.environment["VECTORKIT_TEST_OUTPUT"] else { return }
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try? data.write(to: URL(fileURLWithPath: directory).appendingPathComponent(name))
    }
}

/// The text of the first page of a PDF.
func pdfText(_ data: Data) -> String {
    PDFDocument(data: data)?.page(at: 0)?.string ?? ""
}

/// The RGBA pixels of an image, row by row.
private func rgba(_ png: Data) throws -> (pixels: [UInt8], width: Int, height: Int) {
    let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let (width, height) = (image.width, image.height)
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(
            data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return true
    }
    try #require(drawn)
    return (pixels, width, height)
}

/// The RGBA bytes of each pixel column, from left to right.
func columns(_ png: Data) throws -> [[UInt8]] {
    let (pixels, width, height) = try rgba(png)
    return (0..<width).map { x in (0..<height).flatMap { y in pixels[((y * width + x) * 4)..<((y * width + x) * 4 + 4)] } }
}

/// The share of pixels with alpha above one half.
func inkCoverage(_ png: Data) throws -> Double {
    let (pixels, width, height) = try rgba(png)
    let inked = stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + (pixels[$1] > 127 ? 1 : 0) }
    return Double(inked) / Double(width * height)
}

func text(_ content: String, family: String = "sans-serif", weight: Int = 400, size: Int = 24) -> String {
    #"<svg xmlns="http://www.w3.org/2000/svg" width="320" height="48"><text x="4" y="34" font-family="\#(family)" font-weight="\#(weight)" font-size="\#(size)">\#(content)</text></svg>"#
}

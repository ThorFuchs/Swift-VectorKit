// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import CVectorKitBridge
import Foundation

/// Converts SVG to vector PDF or to PNG, without WebKit.
///
/// Rendering runs synchronously on the calling thread and is safe from any
/// thread or task; renderers and ``VectorFontSet``s can be shared freely.
///
/// ```swift
/// let renderer = VectorRenderer()
/// let pdf = try renderer.pdf(from: svg)      // vector PDF, one page of the SVG's size
/// let png = try renderer.png(from: svg, scale: 2)
/// ```
///
/// Input is treated as untrusted: DTDs are rejected, the number of XML nodes is
/// bounded, and `<image>` elements only draw embedded PNG, JPEG, GIF or WebP
/// data. Files and URLs are never loaded, and scripts, animations and links are
/// ignored. Text is drawn with the fonts of ``fonts``.
public struct VectorRenderer: Sendable {
    /// The longest SVG accepted, in UTF-8 bytes.
    public static let maximumSVGLength = 32 * 1024 * 1024

    /// The largest PNG produced, in pixels.
    public static let maximumPixelCount = 64_000_000

    /// The most XML nodes an SVG may have.
    public static let maximumNodeCount = 1_000_000

    /// The fonts for text in the SVG.
    public var fonts: VectorFontSet

    /// Whether PDF text stays selectable and searchable; otherwise glyphs become outlines.
    public var embedsText: Bool

    /// The resolution of SVG filters, which PDF can only hold as images, relative to the SVG's size.
    public var filterScale: Double

    /// Creates a renderer.
    /// - Parameters:
    ///   - fonts: The fonts for text in the SVG.
    ///   - embedsText: Whether PDF text stays selectable and searchable.
    ///   - filterScale: The resolution of rasterized SVG filters in PDF.
    public init(fonts: VectorFontSet = .system, embedsText: Bool = true, filterScale: Double = 2) {
        self.fonts = fonts
        self.embedsText = embedsText
        self.filterScale = filterScale
    }

    /// Renders an SVG as a one-page vector PDF of the SVG's size.
    /// - Parameter svg: The SVG document.
    /// - Returns: The PDF and the SVG's size in points.
    /// - Throws: ``VectorKitError``.
    public func pdf(from svg: String) throws -> VectorPDF {
        let output = try render(svg, format: 0, scale: 1)
        return VectorPDF(data: output.data, size: output.size)
    }

    /// Renders an SVG as a PNG with a transparent background.
    /// - Parameters:
    ///   - svg: The SVG document.
    ///   - scale: Pixels per SVG user unit (point).
    /// - Returns: The PNG and its size in pixels and points.
    /// - Throws: ``VectorKitError``, ``VectorKitError/tooLarge(_:)`` if the image would exceed ``maximumPixelCount``.
    public func png(from svg: String, scale: Double = 2) throws -> VectorImage {
        guard scale.isFinite, scale > 0 else {
            throw VectorKitError.invalidOptions("The scale must be finite and positive")
        }
        let output = try render(svg, format: 1, scale: scale)
        return VectorImage(data: output.data, pixelWidth: output.pixelWidth, pixelHeight: output.pixelHeight, size: output.size)
    }

    private struct Output {
        var data: Data
        var size: CGSize
        var pixelWidth: Int
        var pixelHeight: Int
    }

    private func render(_ svg: String, format: UInt32, scale: Double) throws -> Output {
        var svg = svg
        let length = svg.utf8.count
        guard length <= Self.maximumSVGLength else {
            throw VectorKitError.tooLarge("The SVG has \(length) bytes; the limit is \(Self.maximumSVGLength)")
        }
        guard filterScale.isFinite, filterScale > 0 else {
            throw VectorKitError.invalidOptions("The filter scale must be finite and positive")
        }
        let options = VKRenderOptions(
            format: format, scale: Float(scale), maximum_pixels: UInt64(Self.maximumPixelCount),
            maximum_nodes: UInt32(Self.maximumNodeCount), embed_text: embedsText, filter_scale: Float(filterScale)
        )
        let fonts = fonts.prepared(for: svg)
        let handle = withExtendedLifetime(fonts) {
            svg.withUTF8 { vk_render($0.baseAddress, $0.count, fonts.handle, options) }
        }
        guard let handle else { throw VectorKitError.renderer("The renderer returned no result") }
        defer { vk_result_free(handle) }
        switch vk_result_status(handle) {
        case 0:
            var width = 0.0, height = 0.0
            var pixelWidth: UInt32 = 0, pixelHeight: UInt32 = 0
            vk_result_size(handle, &width, &height)
            vk_result_pixel_size(handle, &pixelWidth, &pixelHeight)
            let data = Data(bytes: vk_result_data(handle), count: vk_result_length(handle))
            return Output(data: data, size: CGSize(width: width, height: height), pixelWidth: Int(pixelWidth), pixelHeight: Int(pixelHeight))
        case let status:
            let message = String(decoding: UnsafeBufferPointer(start: vk_result_message(handle), count: vk_result_message_length(handle)), as: UTF8.self)
            switch status {
            case 1: throw VectorKitError.invalidSVG(message)
            case 2: throw VectorKitError.tooLarge(message)
            default: throw VectorKitError.renderer(message)
            }
        }
    }
}

/// A one-page vector PDF rendered from an SVG.
public struct VectorPDF: Sendable, Equatable {
    /// The PDF document.
    public let data: Data
    /// The page size in points, the SVG's size.
    public let size: CGSize
}

/// A PNG rendered from an SVG.
public struct VectorImage: Sendable, Equatable {
    /// The PNG file data.
    public let data: Data
    /// The image width in pixels.
    public let pixelWidth: Int
    /// The image height in pixels.
    public let pixelHeight: Int
    /// The SVG's size in points.
    public let size: CGSize
}

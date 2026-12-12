// SPDX-License-Identifier: Apache-2.0
import Foundation

/// An error from rendering an SVG or loading fonts.
public enum VectorKitError: Error, Sendable, Equatable, CustomStringConvertible {
    /// The SVG isn't well-formed XML, uses a DTD, isn't valid UTF-8, or has no positive size.
    case invalidSVG(String)
    /// The SVG or the requested image exceeds a limit, such as
    /// ``VectorRenderer/maximumSVGLength`` or ``VectorRenderer/maximumPixelCount``.
    case tooLarge(String)
    /// A render option is out of range, such as a scale that isn't finite and positive.
    case invalidOptions(String)
    /// No font in the data passed to ``VectorFontSet/init(fonts:sansSerif:serif:monospace:)`` could be read.
    case fonts(String)
    /// The renderer failed unexpectedly.
    case renderer(String)

    /// A description of the error for logs and diagnostics.
    public var description: String {
        switch self {
        case .invalidSVG(let message): "Invalid SVG: \(message)"
        case .tooLarge(let message): "Too large: \(message)"
        case .invalidOptions(let message): "Invalid options: \(message)"
        case .fonts(let message): "Fonts: \(message)"
        case .renderer(let message): "Renderer: \(message)"
        }
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation

/// JavaScript that turns an SVG rendered in a web view into static SVG for ``VectorRenderer``.
///
/// Engines that run in WebKit often draw labels as HTML inside `<foreignObject>`,
/// which a static SVG renderer can't lay out. Load ``script`` into the page after
/// the engine has rendered, then call `vectorKitFlattenSVG(svgElement, options)`:
///
/// ```swift
/// try await webView.evaluateJavaScript(SVGFlattener.script)
/// let svg = try await webView.callAsyncJavaScript(
///     "const svg = document.querySelector('#chart svg'); vectorKitFlattenSVG(svg, { vectorShadows: true }); return svg.outerHTML;",
///     contentWorld: .page) as? String
/// let pdf = try VectorRenderer().pdf(from: svg ?? "")
/// ```
///
/// The flattener replaces each `<foreignObject>` with SVG text at the positions the
/// browser laid out, writes every computed style as an attribute and removes
/// `<style>`, and, unless `vectorShadows` is `false`, replaces CSS drop shadows with
/// vector shapes. The SVG keeps the browser's layout exactly.
public enum SVGFlattener {
    /// The flattener script, which defines `vectorKitFlattenSVG(svg, options)`.
    public static let script: String = {
        guard let url = Bundle.module.url(forResource: "flatten-svg", withExtension: "js"),
              let script = try? String(contentsOf: url, encoding: .utf8) else {
            preconditionFailure("flatten-svg.js is missing from the VectorKit bundle")
        }
        return script
    }()
}

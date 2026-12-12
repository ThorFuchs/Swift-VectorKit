// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import WebKit
@testable import VectorKit

/// The flattener in WebKit, end to end: an HTML label in a foreignObject becomes
/// SVG text that VectorRenderer turns into searchable PDF text.
@MainActor @Suite(.serialized) struct Flattening {
    @MainActor final class Loader: NSObject, WKNavigationDelegate {
        var continuation: CheckedContinuation<Void, Error>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            continuation?.resume(); continuation = nil
        }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            continuation?.resume(throwing: error); continuation = nil
        }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            continuation?.resume(throwing: error); continuation = nil
        }
    }

    static let page = """
    <!doctype html><html><head><meta charset="utf-8"></head><body style="margin:0;background:#fff">
    <svg id="chart" xmlns="http://www.w3.org/2000/svg" width="320" height="140" viewBox="0 0 320 140">
      <style>.node rect { fill: #ececff; stroke: #9370db; filter: drop-shadow(1px 2px 2px rgb(185, 185, 185)); }
             .label { font: 16px sans-serif; color: #333; text-align: center; } .edge { background: #e8e8e8; }</style>
      <g class="node"><rect x="10" y="10" width="300" height="80"/>
        <foreignObject x="20" y="18" width="280" height="64"><div xmlns="http://www.w3.org/1999/xhtml" class="label">
          Hello <b>bold</b> world, a label that has to wrap<br/>onto more lines</div></foreignObject></g>
      <foreignObject x="20" y="100" width="200" height="30"><span xmlns="http://www.w3.org/1999/xhtml" class="edge">edge label</span></foreignObject>
    </svg></body></html>
    """

    @Test(.timeLimit(.minutes(1))) func foreignObjectLabelsBecomeSearchablePDFText() async throws {
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let loader = Loader()
        webView.navigationDelegate = loader
        try await withCheckedThrowingContinuation { continuation in
            loader.continuation = continuation
            webView.loadHTMLString(Self.page, baseURL: nil)
        }
        _ = try await webView.evaluateJavaScript(SVGFlattener.script + "\ntrue;")
        let result = try await webView.callAsyncJavaScript(
            """
            const svg = document.getElementById('chart');
            const replaced = vectorKitFlattenSVG(svg, { vectorShadows: true });
            return { replaced, svg: new XMLSerializer().serializeToString(svg) };
            """,
            arguments: [:], in: nil, contentWorld: .page
        ) as? [String: Any]
        let replaced = try #require(result?["replaced"] as? Int)
        let svg = try #require(result?["svg"] as? String)
        Fixtures.save(Data(svg.utf8), as: "flattened.svg")
        #expect(replaced == 2)
        #expect(!svg.contains("foreignObject") && !svg.contains("<style") && !svg.contains("drop-shadow"))
        #expect(svg.contains("<text") && svg.contains("textLength"))

        let renderer = VectorRenderer()
        let pdf = try renderer.pdf(from: svg)
        Fixtures.save(pdf.data, as: "flattened.pdf")
        Fixtures.save(try renderer.png(from: svg).data, as: "flattened.png")
        let text = pdfText(pdf.data)
        for word in ["Hello", "bold", "world", "onto more lines", "edge label"] {
            #expect(text.contains(word), "\(word) in \(text)")
        }
    }
}

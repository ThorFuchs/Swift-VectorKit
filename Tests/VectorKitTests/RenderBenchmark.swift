// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
@testable import VectorKit

/// Prints rendering times for the README. Runs only when `SWIFT_VECTORKIT_BENCHMARK` is set, so ordinary test runs stay fast.
@Suite(.serialized) struct RenderBenchmark {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_VECTORKIT_BENCHMARK"] != nil))
    func measureRendering() throws {
        let clock = ContinuousClock()
        let renderer = VectorRenderer()
        var lines: [String] = []
        func milliseconds(_ duration: Duration) -> String {
            String(format: "%.1f ms", Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000)
        }
        let first = try clock.measure { _ = try renderer.pdf(from: Fixtures.svg("mermaid-flowchart")) }
        lines.append("first PDF (loads system fonts): \(milliseconds(first))")
        for fixture in Fixtures.all {
            let svg = try Fixtures.svg(fixture.name)
            let pdf = try clock.measure { _ = try renderer.pdf(from: svg) }
            let png = try clock.measure { _ = try renderer.png(from: svg, scale: 2) }
            lines.append("\(fixture.name): PDF \(milliseconds(pdf)), PNG @2x \(milliseconds(png))")
        }
        print("SWIFT_VECTORKIT_BENCHMARK\n" + lines.joined(separator: "\n"))
    }
}

// SPDX-License-Identifier: Apache-2.0
import Foundation
import PDFKit
import Testing
@testable import VectorKit

@Suite struct Rendering {
    let renderer = VectorRenderer()

    @Test(arguments: Fixtures.all.map(\.name))
    func engineOutputBecomesVectorPDFAndPNG(_ name: String) throws {
        let svg = try Fixtures.svg(name)
        let word = try #require(Fixtures.all.first { $0.name == name }?.word)
        let pdf = try renderer.pdf(from: svg)
        Fixtures.save(pdf.data, as: "\(name).pdf")
        let document = try #require(PDFDocument(data: pdf.data))
        #expect(document.pageCount == 1)
        let page = try #require(document.page(at: 0))
        // PDF stores coordinates with fewer decimal places.
        let mediaBox = page.bounds(for: .mediaBox).size
        #expect(abs(mediaBox.width - pdf.size.width) < 0.001 && abs(mediaBox.height - pdf.size.height) < 0.001, "\(mediaBox) vs \(pdf.size)")
        #expect(page.string?.contains(word) == true, "\(name): searchable text")

        let png = try renderer.png(from: svg, scale: 2)
        Fixtures.save(png.data, as: "\(name).png")
        #expect(png.pixelWidth == Int((pdf.size.width * 2).rounded(.up)) && png.pixelHeight == Int((pdf.size.height * 2).rounded(.up)))
        #expect(try inkCoverage(png.data) > 0.01)
    }

    @Test func outputIsDeterministic() throws {
        let svg = try Fixtures.svg("mermaid-flowchart")
        #expect(try renderer.pdf(from: svg) == renderer.pdf(from: svg))
        #expect(try renderer.png(from: svg) == renderer.png(from: svg))
    }

    @Test func textCanBecomeOutlines() throws {
        let svg = try Fixtures.svg("echarts-bar")
        #expect(pdfText(try renderer.pdf(from: svg).data).contains("Weekly sales"))
        let outlines = VectorRenderer(embedsText: false)
        #expect(!pdfText(try outlines.pdf(from: svg).data).contains("Weekly sales"))
    }

    @Test func invalidInputAndLimitsThrow() throws {
        func error(_ body: () throws -> Void) -> VectorKitError? {
            do { try body(); return nil } catch let error as VectorKitError { return error } catch { return nil }
        }
        let square = #"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><rect width="50" height="50"/></svg>"#
        if case .invalidSVG = error({ _ = try renderer.pdf(from: "<svg") }) {} else { Issue.record("unterminated XML") }
        let dtd = #"<!DOCTYPE svg [<!ENTITY a "x">]><svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>"#
        if case .invalidSVG = error({ _ = try renderer.pdf(from: dtd) }) {} else { Issue.record("DTD") }
        if case .invalidOptions = error({ _ = try renderer.png(from: square, scale: 0) }) {} else { Issue.record("scale 0") }
        if case .tooLarge = error({ _ = try renderer.png(from: square, scale: 100) }) {} else { Issue.record("pixel limit") }
        let huge = String(repeating: " ", count: VectorRenderer.maximumSVGLength + 1)
        if case .tooLarge = error({ _ = try renderer.pdf(from: huge) }) {} else { Issue.record("length limit") }
        if case .invalidOptions = error({ _ = try VectorRenderer(filterScale: .nan).pdf(from: square) }) {} else { Issue.record("filter scale") }
    }

    @Test func filesAndURLsAreNeverLoaded() throws {
        let local = try #require(Bundle.module.url(forResource: "echarts-bar", withExtension: "svg", subdirectory: "Fixtures"))
        for href in [local.path, local.absoluteString, "https://example.com/image.png"] {
            let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><image width="40" height="40" href="\#(href)"/></svg>"#
            #expect(try inkCoverage(renderer.png(from: svg).data) == 0, "\(href)")
        }
    }

    @Test func rendersConcurrently() async throws {
        let svg = try Fixtures.svg("echarts-gauge")
        let expected = try renderer.pdf(from: svg)
        let renderer = renderer
        try await withThrowingTaskGroup(of: VectorPDF.self) { group in
            for _ in 0..<8 { group.addTask { try renderer.pdf(from: svg) } }
            for try await pdf in group { #expect(pdf == expected) }
        }
    }

    @Test func timing() throws {
        let svgs = try Fixtures.all.map { try Fixtures.svg($0.name) }
        let clock = ContinuousClock()
        let fonts = clock.measure { _ = VectorFontSet.coreText() }
        let pdf = try clock.measure { for svg in svgs { _ = try renderer.pdf(from: svg) } }
        let png = try clock.measure { for svg in svgs { _ = try renderer.png(from: svg) } }
        print("VectorKit timing: font set \(fonts), \(svgs.count) PDFs \(pdf), \(svgs.count) PNGs at 2x \(png)")
    }
}

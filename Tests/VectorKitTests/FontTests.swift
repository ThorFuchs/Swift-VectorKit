// SPDX-License-Identifier: Apache-2.0
import CoreText
import Foundation
import Testing
@testable import VectorKit

@Suite struct Fonts {
    @Test func systemSetResolvesThroughCoreText() {
        let set = VectorFontSet.system
        #expect(set.faceCount > 0)
        #expect(set.identity.count == 64)
        #expect(VectorFontSet.coreText().identity == set.identity, "stable identity")
        print("System font set: \(set.faceCount) faces")
    }

    @Test func systemAliasesUseTheSystemFont() throws {
        let renderer = VectorRenderer()
        let reference = try renderer.png(from: text("Weekly sales")).data
        for family in ["-apple-system", "system-ui", "BlinkMacSystemFont", "NoSuchFamily, sans-serif", "NoSuchFamily"] {
            #expect(try renderer.png(from: text("Weekly sales", family: family)).data == reference, "\(family)")
        }
        #expect(pdfText(try renderer.pdf(from: text("Weekly sales", family: "-apple-system")).data).contains("Weekly sales"))
    }

    @Test func boldIsHeavierThanRegular() throws {
        let renderer = VectorRenderer()
        let regular = try inkCoverage(renderer.png(from: text("Weekly sales", weight: 400)).data)
        let bold = try inkCoverage(renderer.png(from: text("Weekly sales", weight: 700)).data)
        Fixtures.save(try renderer.png(from: text("Weekly sales", weight: 700)).data, as: "bold.png")
        #expect(bold > regular * 1.15, "regular \(regular), bold \(bold)")
    }

    @Test func namedFamiliesAndFallbackGlyphs() throws {
        let renderer = VectorRenderer()
        let serif = try renderer.png(from: text("Weekly sales", family: "Times New Roman")).data
        let sans = try renderer.png(from: text("Weekly sales")).data
        #expect(serif != sans)
        #expect(try inkCoverage(renderer.png(from: text("Größe ✓ → ±")).data) > 0.01)
    }

    @Test func fontsBuiltFromTablesMatchFontFiles() throws {
        // The path used when a font file isn't readable in the sandbox.
        let tables = VectorFontSet.coreText(sansSerif: nil, serif: "Times New Roman", monospace: "Menlo", families: [], readFiles: false)
        #expect(tables.faceCount > 0)
        let renderer = VectorRenderer(fonts: tables)
        let pdf = try renderer.pdf(from: text("Weekly sales"))
        #expect(pdfText(pdf.data).contains("Weekly sales"))
        let fromTables = try inkCoverage(renderer.png(from: text("Weekly sales")).data)
        let fromFiles = try inkCoverage(VectorRenderer().png(from: text("Weekly sales")).data)
        #expect(abs(fromTables - fromFiles) < fromFiles * 0.05, "tables \(fromTables), files \(fromFiles)")
    }

    @Test func fontDataSets() throws {
        let font = try #require(CTFontCreateUIFontForLanguage(.system, 12, nil))
        let data = try #require(FontTables.data(for: font))
        let set = try VectorFontSet(fonts: [data], sansSerif: 0)
        #expect(set.faceCount >= 1)
        #expect(try inkCoverage(VectorRenderer(fonts: set).png(from: text("Weekly sales")).data) > 0.01)
        #expect(throws: VectorKitError.self) { _ = try VectorFontSet(fonts: [Data("not a font".utf8)]) }
        #expect(throws: VectorKitError.self) { _ = try VectorFontSet(fonts: [data], sansSerif: 1) }
    }
}

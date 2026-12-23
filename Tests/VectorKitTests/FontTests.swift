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
        let tables = VectorFontSet.coreText(sansSerif: nil, serif: "Times New Roman", monospace: "Menlo", families: [], fallbacks: false, readFiles: false)
        #expect(tables.faceCount > 0)
        let renderer = VectorRenderer(fonts: tables)
        let pdf = try renderer.pdf(from: text("Weekly sales"))
        #expect(pdfText(pdf.data).contains("Weekly sales"))
        let fromTables = try inkCoverage(renderer.png(from: text("Weekly sales")).data)
        let fromFiles = try inkCoverage(VectorRenderer().png(from: text("Weekly sales")).data)
        #expect(abs(fromTables - fromFiles) < fromFiles * 0.05, "tables \(fromTables), files \(fromFiles)")
    }

    /// Characters without a font all become the same box, so two different words would look alike.
    @Test func systemSetHasGlyphsForEveryScript() throws {
        let renderer = VectorRenderer()
        for (name, first, second) in [
            ("japanese", "日本", "図木"), ("korean", "한국", "나무"), ("arabic", "شجرة", "رسمة"), ("hebrew", "עץ", "גן"),
        ] {
            let image = try renderer.png(from: text(first)).data
            Fixtures.save(image, as: "script-\(name).png")
            #expect(try inkCoverage(image) > 0.003, "\(name)")
            #expect(try image != renderer.png(from: text(second)).data, "\(name)")
        }
        #expect(pdfText(try renderer.pdf(from: text("日本語")).data).contains("日本語"))
        let boxes = VectorRenderer(fonts: .coreText(families: [], fallbacks: false))
        #expect(try boxes.png(from: text("日本")).data == boxes.png(from: text("図木")).data)
    }

    @Test func fallbackGlyphsFollowTheWeight() throws {
        let renderer = VectorRenderer()
        func ink(_ weight: Int) throws -> Double {
            let image = try renderer.png(from: text("日本語テキスト", weight: weight)).data
            Fixtures.save(image, as: "japanese-\(weight).png")
            return try inkCoverage(image)
        }
        let regular = try ink(400), bold = try ink(700)
        #expect(bold > regular * 1.15, "regular \(regular), bold \(bold)")
        #if os(macOS)
        // Other systems don't install the thin weights.
        let thin = try ink(100)
        #expect(regular > thin * 1.15, "thin \(thin), regular \(regular)")
        #endif
    }

    @Test func combinedEmojiAreDrawnNextToOtherText() throws {
        let renderer = VectorRenderer()
        let boxes = VectorRenderer(fonts: .coreText(fallbacks: false))
        for (name, emoji) in [("family", "👩‍👩‍👧"), ("flag", "🇯🇵"), ("skin", "👍🏽"), ("tree", "🌳")] {
            // The emoji alone always worked; other text must not change its pixels.
            var first = Data(), second = Data()
            let fresh = try ContinuousClock().measure { first = try renderer.png(from: text(emoji)).data }
            let cached = try ContinuousClock().measure { second = try renderer.png(from: text(emoji)).data }
            print("Emoji \(name): first \(fresh), again \(cached)")
            #expect(first == second)
            let alone = try columns(first)
            let end = try #require(alone.lastIndex { $0.contains { $0 != 0 } })
            #expect(end > 20, "\(name) wasn't drawn")
            #expect(try alone != columns(boxes.png(from: text(emoji)).data), "\(name) is a box")
            let references = emoji.unicodeScalars.map { "&#x\(String($0.value, radix: 16));" }.joined()
            #expect(try columns(renderer.png(from: text(references)).data) == alone, "\(name) as character references")
            Fixtures.save(try renderer.pdf(from: text("\(emoji) emoji")).data, as: "emoji-\(name).pdf")
            for other in ["emoji", "日本"] {
                let image = try renderer.png(from: text("\(emoji) \(other)")).data
                Fixtures.save(image, as: "emoji-\(name)-\(other == "emoji" ? "latin" : "japanese").png")
                #expect(try Array(columns(image)[...end]) == Array(alone[...end]), "\(name) \(other)")
            }
        }
    }

    #if os(macOS)
    /// iOS always draws emoji this way; here the font's own images are there to compare with.
    @Test func redrawnEmojiMatchTheFont() throws {
        #expect(VectorFontSet.system.prepared(for: "🌳") === VectorFontSet.system)
        let redrawn = VectorRenderer(fonts: .coreText(
            sansSerif: nil, serif: "Times New Roman", monospace: "Menlo", families: [], fallbacks: true, readFiles: true, redrawEmoji: true
        ))
        for (name, emoji) in [("family", "👩‍👩‍👧"), ("flag", "🇯🇵"), ("skin", "👍🏽"), ("tree", "🌳"), ("keycap", "1️⃣")] {
            let image = try redrawn.png(from: text("\(emoji) emoji")).data
            #expect(redrawn.fonts.prepared(for: emoji) !== redrawn.fonts, "\(name) wasn't redrawn")
            Fixtures.save(image, as: "redrawn-\(name).png")
            let pixels = try columns(image).joined(), original = try columns(VectorRenderer().png(from: text("\(emoji) emoji")).data).joined()
            let difference = zip(pixels, original).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(255 * original.count)
            print("Redrawn emoji \(name): mean difference \(difference)")
            #expect(difference < 0.002, "\(name)")
        }
    }

    @Test func pingFangTextIsDrawnWithAnotherFont() throws {
        let renderer = VectorRenderer(fonts: .coreText(families: ["PingFang SC", "PingFang TC"]))
        for (family, word) in [("PingFang SC", "简体汉语"), ("PingFang TC", "繁體漢語")] {
            let image = try renderer.png(from: text(word, family: family)).data
            Fixtures.save(image, as: "\(family).png")
            #expect(try inkCoverage(image) > 0.01, "\(family)")
        }
    }
    #endif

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

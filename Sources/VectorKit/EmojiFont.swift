// SPDX-License-Identifier: Apache-2.0
import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// A copy of the system's emoji font with PNG images for the emoji a document uses.
///
/// iOS stores the images of its emoji font in a private format (`emjc`), which
/// the Rust bridge can't read; macOS stores PNG. CoreText draws the glyphs that
/// are needed, and they replace the private images. Every other table stays, so
/// combined emoji are shaped as in the original.
struct EmojiFont {
    private let font: CTFont
    private let tables: [(tag: UInt32, data: Data)]
    private let glyphCount: Int
    /// The pixels per em of the images, the size of the largest ones in the font.
    private let pixelsPerEm: UInt16

    /// - Returns: `nil` if `font` has no `sbix` images, or, unless `always` is set, if they are PNG already.
    init?(replacing font: CTFont, always: Bool = false) {
        guard let sbix = CTFontCopyTable(font, FontTables.fourCC("sbix"), []) as Data?,
              let strike = SbixStrike(largestIn: sbix, glyphCount: CTFontGetGlyphCount(font)),
              always || !strike.hasPNG else { return nil }
        glyphCount = CTFontGetGlyphCount(font)
        pixelsPerEm = strike.pixelsPerEm
        self.font = CTFontCreateCopyWithAttributes(font, CGFloat(strike.pixelsPerEm), nil, nil)
        tables = FontTables.tables(of: font, except: [FontTables.fourCC("sbix")])
    }

    /// The glyphs for the emoji in `characters`.
    ///
    /// CoreText shapes each emoji as a whole. The glyphs of its parts are included
    /// for a sequence that the bridge shapes differently.
    func glyphs(for characters: Set<Character>) -> Set<CGGlyph> {
        var glyphs = Set<CGGlyph>()
        let name = CTFontCopyPostScriptName(font)
        for character in characters {
            let text = NSAttributedString(
                string: String(character), attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
            )
            for run in CTLineGetGlyphRuns(CTLineCreateWithAttributedString(text)) as? [CTRun] ?? [] {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                guard let used = attributes[kCTFontAttributeName as String],
                      CTFontCopyPostScriptName(used as! CTFont) == name else { continue }
                var shaped = [CGGlyph](repeating: 0, count: CTRunGetGlyphCount(run))
                CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &shaped)
                glyphs.formUnion(shaped)
            }
            for scalar in character.unicodeScalars {
                let units = Array(String(scalar).utf16)
                var parts = [CGGlyph](repeating: 0, count: units.count)
                if CTFontGetGlyphsForCharacters(font, units, &parts, units.count) { glyphs.insert(parts[0]) }
            }
        }
        // CoreText marks deleted glyphs with 0xFFFF; 0 is the box for a missing character.
        return glyphs.filter { $0 != 0 && Int($0) < glyphCount }
    }

    /// The font file with PNG images for `glyphs` only.
    func data(for glyphs: Set<CGGlyph>) -> Data {
        var images = Data()
        var offsets = Data()
        let start = 4 + 4 * (glyphCount + 1)
        for glyph in 0..<glyphCount {
            offsets.append(bigEndian: UInt32(start + images.count))
            guard glyphs.contains(CGGlyph(glyph)), let png = png(CGGlyph(glyph)) else { continue }
            images.append(bigEndian: UInt32(0)) // The origin, as in Apple's font.
            images.append(bigEndian: FontTables.fourCC("png "))
            images.append(png)
        }
        offsets.append(bigEndian: UInt32(start + images.count))
        var sbix = Data()
        sbix.append(bigEndian: UInt16(1)) // version
        sbix.append(bigEndian: UInt16(1)) // flags
        sbix.append(bigEndian: UInt32(1)) // one strike
        sbix.append(bigEndian: UInt32(12)) // its offset
        sbix.append(bigEndian: pixelsPerEm)
        sbix.append(bigEndian: UInt16(72)) // pixels per inch
        sbix.append(offsets)
        sbix.append(images)
        return FontTables.file(tables + [(FontTables.fourCC("sbix"), sbix)])
    }

    /// The glyph's image, cropped to the bounds CoreText reports: those of the font's own image.
    private func png(_ glyph: CGGlyph) -> Data? {
        var glyph = glyph
        let bounds = CTFontGetBoundingRectsForGlyphs(font, .horizontal, &glyph, nil, 1)
        let width = Int(bounds.width.rounded()), height = Int(bounds.height.rounded())
        guard (1...1024).contains(width), (1...1024).contains(height),
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        var position = CGPoint(x: -bounds.minX, y: -bounds.minY)
        CTFontDrawGlyphs(font, &glyph, &position, 1, context)
        let data = NSMutableData()
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The characters in an SVG that may be emoji, including those written as character references.
    static func candidates(in svg: String) -> Set<Character> {
        var characters = Set<Character>()
        func collect(_ text: some StringProtocol) {
            for character in text where character.unicodeScalars.contains(where: { !$0.isASCII && isEmojiPart($0) }) {
                characters.insert(character)
            }
        }
        if svg.utf8.contains(where: { $0 >= 0x80 }) { collect(svg) }
        if svg.contains("&#") {
            // Runs of references are decoded together, because a combined emoji spans several.
            let runs = /(?:&#(?:x[0-9A-Fa-f]{1,8}|[0-9]{1,10});|[^\x00-\x7F])+/.matchingSemantics(.unicodeScalar)
            let parts = /&#(?:x([0-9A-Fa-f]+)|([0-9]+));|([^&])/.matchingSemantics(.unicodeScalar)
            for run in svg.matches(of: runs) where run.output.contains("&") {
                var decoded = String.UnicodeScalarView()
                for part in run.output.matches(of: parts) {
                    if let hex = part.output.1 {
                        if let value = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(value) { decoded.append(scalar) }
                    } else if let decimal = part.output.2 {
                        if let value = UInt32(decimal), let scalar = Unicode.Scalar(value) { decoded.append(scalar) }
                    } else if let literal = part.output.3 {
                        decoded.append(contentsOf: literal.unicodeScalars)
                    }
                }
                collect(String(decoded))
            }
        }
        return characters
    }

    /// Emoji, and the combining enclosing keycap, which makes one of a digit.
    private static func isEmojiPart(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isEmoji || scalar.value == 0x20E3
    }
}

/// The images of one size in an `sbix` table.
struct SbixStrike {
    let pixelsPerEm: UInt16
    /// Whether the first image is PNG; a font uses one format for all.
    let hasPNG: Bool

    init?(largestIn sbix: Data, glyphCount: Int) {
        var largest: (offset: Int, size: UInt16)?
        guard let count = sbix.bigEndian32(at: 4) else { return nil }
        for index in 0..<min(Int(count), 64) {
            guard let offset = sbix.bigEndian32(at: 8 + 4 * index).map(Int.init), let head = sbix.bigEndian32(at: offset) else { return nil }
            let size = UInt16(head >> 16)
            if size > largest?.size ?? 0 { largest = (offset, size) }
        }
        guard let largest else { return nil }
        pixelsPerEm = largest.size
        for glyph in 0..<glyphCount {
            guard let start = sbix.bigEndian32(at: largest.offset + 4 + 4 * glyph).map(Int.init),
                  let end = sbix.bigEndian32(at: largest.offset + 8 + 4 * glyph).map(Int.init) else { return nil }
            guard end > start + 8, let format = sbix.bigEndian32(at: largest.offset + start + 4),
                  format != FontTables.fourCC("dupe") else { continue }
            hasPNG = format == FontTables.fourCC("png ")
            return
        }
        return nil
    }
}

extension Data {
    mutating func append<T: FixedWidthInteger>(bigEndian value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    func bigEndian32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return withUnsafeBytes { UInt32(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) }
    }
}

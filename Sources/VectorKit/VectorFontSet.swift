// SPDX-License-Identifier: Apache-2.0
import CoreText
import CryptoKit
import CVectorKitBridge
import Foundation
import Synchronization

/// The fonts available to text in an SVG.
///
/// A font set is immutable and safe to share across threads and renders.
/// ``system`` resolves the system font and common families through CoreText,
/// so text in a PDF or PNG uses the same fonts as text drawn by the app.
///
/// Families are matched by the names in an SVG's `font-family`. The generic
/// families `sans-serif`, `serif` and `monospace` map to the fonts chosen when
/// the set is created; `-apple-system`, `system-ui` and `BlinkMacSystemFont`
/// mean `sans-serif`. Text whose family isn't in the set uses `sans-serif`, and
/// characters missing from a font fall back to the first family in the set that
/// has them, in the weight closest to the text's. Sets from CoreText include the
/// system's fallback families, for example for Japanese and emoji. Fonts without
/// glyphs in a readable format, such as PingFang, are left out. The emoji font of
/// iOS is one of them; CoreText draws its emoji as images of 160 pixels per em or
/// the font's largest size.
public final class VectorFontSet: @unchecked Sendable {
    // The Rust font set is immutable after creation and safe to use from any thread.
    let handle: OpaquePointer

    /// The number of font faces in the set; a font collection adds several.
    public let faceCount: Int

    /// A stable identity of the fonts and generic families, for cache keys.
    ///
    /// Font files are identified by path, size and modification date, font data by its digest.
    public let identity: String

    /// The system font for `sans-serif`, plus ``commonFamilies`` and the system's fallback families, from CoreText.
    public static let system: VectorFontSet = coreText()

    /// Families often named by web content and diagram engines.
    public static let commonFamilies = [
        "Helvetica Neue", "Helvetica", "Arial", "Verdana", "Trebuchet MS", "Times New Roman", "Georgia",
        "Courier New", "Menlo",
    ]

    /// Creates a font set from font file data (TTF, OTF, or a collection).
    /// - Parameters:
    ///   - fonts: The font data; each element may contain several faces.
    ///   - sansSerif: The index in `fonts` of the font whose family is used for `sans-serif`.
    ///   - serif: The index in `fonts` of the font whose family is used for `serif`.
    ///   - monospace: The index in `fonts` of the font whose family is used for `monospace`.
    /// - Throws: ``VectorKitError/fonts(_:)`` if no font data can be read, or
    ///   ``VectorKitError/invalidOptions(_:)`` if an index is out of range.
    public convenience init(fonts: [Data], sansSerif: Int? = nil, serif: Int? = nil, monospace: Int? = nil) throws {
        for index in [sansSerif, serif, monospace].compactMap(\.self) where !fonts.indices.contains(index) {
            throw VectorKitError.invalidOptions("Font index \(index) is out of range")
        }
        let sources = fonts.map(Source.data)
        let generics = [sansSerif, serif, monospace]
        guard let built = Self.build(sources: sources, generics: generics) else {
            throw VectorKitError.fonts("Couldn't create a font set")
        }
        guard built.faceCount > 0 || fonts.isEmpty else {
            vk_font_set_free(built.handle)
            throw VectorKitError.fonts("None of the font data contains a readable face")
        }
        self.init(handle: built.handle, faceCount: built.faceCount, identity: built.identity)
    }

    /// Creates a font set from fonts installed on the system.
    /// - Parameters:
    ///   - sansSerif: The family for `sans-serif`, or `nil` for the system font.
    ///   - serif: The family for `serif`.
    ///   - monospace: The family for `monospace`.
    ///   - families: More families to include, matched by name.
    ///   - fallbacks: Whether to add the families the system uses for characters missing from the
    ///     others, such as Japanese, Arabic or emoji. Without them, those characters become boxes.
    /// - Returns: A font set with every face found; families that aren't installed are skipped.
    public static func coreText(
        sansSerif: String? = nil, serif: String = "Times New Roman", monospace: String = "Menlo",
        families: [String] = commonFamilies, fallbacks: Bool = true
    ) -> VectorFontSet {
        coreText(
            sansSerif: sansSerif, serif: serif, monospace: monospace, families: families, fallbacks: fallbacks, readFiles: true
        )
    }

    /// `readFiles: false` builds every font from its tables, the fallback used when a file can't be read.
    /// `redrawEmoji: true` replaces the emoji images even if the bridge can read them.
    static func coreText(
        sansSerif: String?, serif: String, monospace: String, families: [String], fallbacks: Bool, readFiles: Bool,
        redrawEmoji: Bool = false
    ) -> VectorFontSet {
        var sources: [Source] = []
        var seen = Set<URL>()
        var emoji: (font: EmojiFont, index: Int)?
        // Adds the faces of `fonts`; returns the index of the first source added.
        func add(_ fonts: [CTFont], filesOnly: Bool = false) -> Int? {
            var first: Int?
            for font in fonts {
                let url = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
                if let url, seen.contains(url) { continue }
                if let url { seen.insert(url) }
                let source: Source? = if readFiles, let url, FileManager.default.isReadableFile(atPath: url.path) {
                    .file(url)
                } else if filesOnly {
                    nil
                } else {
                    FontTables.data(for: font).map(Source.data)
                }
                guard let source else { continue }
                if emoji == nil, let replaced = EmojiFont(replacing: font, always: redrawEmoji) { emoji = (replaced, sources.count) }
                sources.append(source)
                first = first ?? sources.count - 1
            }
            return first
        }
        let sansIndex: Int?
        if let sansSerif {
            sansIndex = add(fonts(family: sansSerif))
        } else {
            sansIndex = add([CTFontCreateUIFontForLanguage(.system, 12, nil)].compactMap(\.self))
        }
        let serifIndex = add(fonts(family: serif))
        let monoIndex = add(fonts(family: monospace))
        for family in families { _ = add(fonts(family: family)) }
        if fallbacks {
            // Mapped files only: rebuilding this many fonts, emoji among them, would take a lot of memory.
            for font in fallbackFonts() { _ = add([font] + Self.fonts(family: CTFontCopyFamilyName(font) as String), filesOnly: true) }
            for family in readableChineseAndJapanese { _ = add(fonts(family: family), filesOnly: true) }
        }
        // Building from known-good system fonts only fails if Rust can't allocate.
        guard let built = build(sources: sources, generics: [sansIndex, serifIndex, monoIndex]) else {
            preconditionFailure("Couldn't create the CoreText font set")
        }
        return VectorFontSet(
            handle: built.handle, faceCount: built.faceCount, identity: built.identity,
            emoji: emoji.map { Emoji(font: $0.font, index: $0.index, sources: sources, generics: [sansIndex, serifIndex, monoIndex]) }
        )
    }

    /// Stand-ins for PingFang, whose outline format the Rust bridge can't read.
    private static let readableChineseAndJapanese = ["Hiragino Sans", "Hiragino Sans GB", "Heiti TC", "Heiti SC"]

    /// One font of each family the system falls back to, in its order for the user's languages.
    ///
    /// Helvetica Neue lists families that can be looked up by name; the system font's are private.
    private static func fallbackFonts() -> [CTFont] {
        let base = CTFontCreateWithName("Helvetica Neue" as CFString, 12, nil)
        let descriptors = CTFontCopyDefaultCascadeListForLanguages(base, nil) as? [CTFontDescriptor] ?? []
        return descriptors.map { CTFontCreateWithFontDescriptor($0, 12, nil) }
    }

    /// Every face of an installed family.
    static func fonts(family: String) -> [CTFont] {
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: family] as CFDictionary)
        guard let matches = CTFontDescriptorCreateMatchingFontDescriptors(descriptor, nil) as? [CTFontDescriptor] else { return [] }
        return matches.map { CTFontCreateWithFontDescriptor($0, 12, nil) }
    }

    enum Source {
        case file(URL)
        case data(Data)
    }

    /// What it takes to add emoji images to the set; see ``EmojiFont``.
    private final class Emoji {
        let font: EmojiFont
        /// The index of the original font in `sources`.
        let index: Int
        let sources: [Source]
        let generics: [Int?]
        let latest = Mutex<(glyphs: Set<CGGlyph>, set: VectorFontSet)?>(nil)

        init(font: EmojiFont, index: Int, sources: [Source], generics: [Int?]) {
            self.font = font
            self.index = index
            self.sources = sources
            self.generics = generics
        }
    }

    private let emoji: Emoji?

    /// The set to render `svg` with: this one, or one with images for the emoji in `svg`.
    ///
    /// The latest such set is kept and reused while it has every emoji needed.
    func prepared(for svg: String) -> VectorFontSet {
        guard let emoji else { return self }
        let needed = emoji.font.glyphs(for: EmojiFont.candidates(in: svg))
        guard !needed.isEmpty else { return self }
        return emoji.latest.withLock { latest in
            if let latest, needed.isSubset(of: latest.glyphs) { return latest.set }
            // Grow the set, so that documents with different emoji don't take turns
            // rebuilding it, but not without bound: an image takes about 20 KB.
            var glyphs = needed.union(latest?.glyphs ?? [])
            if glyphs.count > 500 { glyphs = needed }
            var sources = emoji.sources
            sources[emoji.index] = .data(emoji.font.data(for: glyphs))
            guard let built = Self.build(sources: sources, generics: emoji.generics) else { return self }
            let set = VectorFontSet(handle: built.handle, faceCount: built.faceCount, identity: identity)
            latest = (glyphs, set)
            return set
        }
    }

    private init(handle: OpaquePointer, faceCount: Int, identity: String, emoji: Emoji? = nil) {
        self.handle = handle
        self.emoji = emoji
        self.faceCount = faceCount
        self.identity = identity
    }

    /// Builds the Rust font set; the caller owns the returned handle.
    private static func build(sources: [Source], generics: [Int?]) -> (handle: OpaquePointer, faceCount: Int, identity: String)? {
        guard let builder = vk_font_builder_create() else { return nil }
        var hasher = SHA256()
        for source in sources {
            switch source {
            case .file(let url):
                _ = url.withUnsafeFileSystemRepresentation { path in path.map { vk_font_builder_add_file(builder, $0) } ?? 0 }
                let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attributes?[.size] as? Int) ?? 0
                let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                hasher.update(data: Data("file|\(url.path)|\(size)|\(modified)\n".utf8))
            case .data(let data):
                _ = data.withUnsafeBytes { vk_font_builder_add_data(builder, $0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
                hasher.update(data: Data("data|\(SHA256.hash(data: data).hex)\n".utf8))
            }
        }
        for (generic, index) in generics.enumerated() {
            guard let index else { continue }
            _ = vk_font_builder_set_generic(builder, UInt32(generic), index)
            hasher.update(data: Data("generic|\(generic)|\(index)\n".utf8))
        }
        guard let set = vk_font_builder_finish(builder) else { return nil }
        return (set, vk_font_set_face_count(set), hasher.finalize().hex)
    }

    deinit {
        vk_font_set_free(handle)
    }
}

extension Sequence where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

/// Rebuilds an SFNT font file from the tables CoreText exposes.
enum FontTables {
    static func data(for font: CTFont) -> Data? {
        let tables = tables(of: font)
        return tables.isEmpty ? nil : file(tables)
    }

    static func tables(of font: CTFont, except excluded: Set<UInt32> = []) -> [(tag: UInt32, data: Data)] {
        guard let array = CTFontCopyAvailableTables(font, []) else { return [] }
        // The array holds table tags as pointer-sized integers, not objects.
        let tags = (0..<CFArrayGetCount(array)).map { UInt32(truncatingIfNeeded: Int(bitPattern: CFArrayGetValueAtIndex(array, $0))) }
        return tags.filter { !excluded.contains($0) }.compactMap { tag in
            (CTFontCopyTable(font, tag, []) as Data?).map { (tag, $0) }
        }
    }

    /// An SFNT file with `tables`.
    static func file(_ tables: [(tag: UInt32, data: Data)]) -> Data {
        let tables = tables.sorted { $0.tag < $1.tag }
        let cff = tables.contains { $0.tag == fourCC("CFF ") || $0.tag == fourCC("CFF2") }
        var output = Data()
        let count = UInt16(tables.count)
        var power = UInt16(1), log2 = UInt16(0)
        while power * 2 <= count { power *= 2; log2 += 1 }
        output.append(bigEndian: cff ? fourCC("OTTO") : 0x0001_0000)
        output.append(bigEndian: count)
        output.append(bigEndian: power * 16)
        output.append(bigEndian: log2)
        output.append(bigEndian: count * 16 - power * 16)
        var offset = UInt32(12 + 16 * tables.count)
        for table in tables {
            output.append(bigEndian: table.tag)
            output.append(bigEndian: checksum(table.data))
            output.append(bigEndian: offset)
            output.append(bigEndian: UInt32(table.data.count))
            offset += UInt32((table.data.count + 3) & ~3)
        }
        for table in tables {
            output.append(table.data)
            output.append(contentsOf: [UInt8](repeating: 0, count: (4 - table.data.count % 4) % 4))
        }
        return output
    }

    static func fourCC(_ text: String) -> UInt32 {
        text.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func checksum(_ data: Data) -> UInt32 {
        var sum: UInt32 = 0
        var word: UInt32 = 0
        for (index, byte) in data.enumerated() {
            word = word << 8 | UInt32(byte)
            if index % 4 == 3 { sum &+= word; word = 0 }
        }
        let remainder = data.count % 4
        if remainder != 0 { sum &+= word << (8 * UInt32(4 - remainder)) }
        return sum
    }
}

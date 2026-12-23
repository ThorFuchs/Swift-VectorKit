// SPDX-License-Identifier: Apache-2.0
use resvg::tiny_skia;

use crate::fonts::{FontSet, FontSetBuilder, Generic};
use crate::render::{Format, RenderOptions, Status, render};

fn options(format: Format) -> RenderOptions {
    RenderOptions { format, scale: 2.0, maximum_pixels: 64_000_000, maximum_nodes: 1_000_000, embed_text: true, filter_scale: 2.0 }
}

fn empty_fonts() -> FontSet {
    FontSetBuilder::new().finish()
}

/// A font from the test machine, if any: text tests are skipped without one.
fn dejavu() -> Option<FontSet> {
    let path = ["/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", "/usr/share/fonts/dejavu/DejaVuSans.ttf"]
        .into_iter()
        .find(|p| std::path::Path::new(p).exists())?;
    let mut builder = FontSetBuilder::new();
    let (index, faces) = builder.add_file(path.into());
    assert!(faces > 0);
    assert!(builder.set_generic(Generic::SansSerif, index));
    Some(builder.finish())
}

const SQUARE: &str = r##"<svg xmlns="http://www.w3.org/2000/svg" width="120" height="80"><rect x="10" y="10" width="50" height="30" fill="#1f77b4"/></svg>"##;

#[test]
fn pdf_has_the_svg_size() {
    let output = render(SQUARE.as_bytes(), &empty_fonts(), &options(Format::Pdf)).unwrap();
    assert!(output.data.starts_with(b"%PDF-"));
    assert_eq!((output.width, output.height), (120.0, 80.0));

}

#[test]
fn pdf_is_deterministic() {
    let fonts = empty_fonts();
    let a = render(SQUARE.as_bytes(), &fonts, &options(Format::Pdf)).unwrap().data;
    let b = render(SQUARE.as_bytes(), &fonts, &options(Format::Pdf)).unwrap().data;
    assert_eq!(a, b);
}

#[test]
fn png_is_scaled_and_bounded() {
    let output = render(SQUARE.as_bytes(), &empty_fonts(), &options(Format::Png)).unwrap();
    assert_eq!((output.pixel_width, output.pixel_height), (240, 160));
    let pixmap = tiny_skia::Pixmap::decode_png(&output.data).unwrap();
    assert_eq!((pixmap.width(), pixmap.height()), (240, 160));
    // Inside the square: opaque blue; outside: transparent.
    let inside = pixmap.pixel(60, 40).unwrap();
    assert_eq!((inside.red(), inside.green(), inside.blue(), inside.alpha()), (0x1f, 0x77, 0xb4, 255));
    assert_eq!(pixmap.pixel(2, 2).unwrap().alpha(), 0);

    let mut small = options(Format::Png);
    small.maximum_pixels = 1000;
    let failure = render(SQUARE.as_bytes(), &empty_fonts(), &small).unwrap_err();
    assert_eq!(failure.status, Status::LimitExceeded);
}

#[test]
fn invalid_input_is_rejected() {
    for svg in [&b"<svg"[..], b"not xml", b"\xff\xfe<svg/>", br#"<svg xmlns="http://www.w3.org/2000/svg" width="0" height="10"/>"#] {
        let failure = render(svg, &empty_fonts(), &options(Format::Pdf)).unwrap_err();
        assert_eq!(failure.status, Status::InvalidInput, "{}", String::from_utf8_lossy(svg));
    }
}

#[test]
fn dtds_and_entities_are_rejected() {
    let svg = r#"<!DOCTYPE svg [<!ENTITY a "aaaaaaaaaa"><!ENTITY b "&a;&a;&a;&a;&a;">]><svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><text>&b;</text></svg>"#;
    assert_eq!(render(svg.as_bytes(), &empty_fonts(), &options(Format::Pdf)).unwrap_err().status, Status::InvalidInput);
}

#[test]
fn node_count_is_bounded() {
    let body: String = (0..200).map(|i| format!(r#"<rect x="{i}" width="1" height="1"/>"#)).collect();
    let svg = format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">{body}</svg>"#);
    let mut limited = options(Format::Pdf);
    limited.maximum_nodes = 100;
    assert_eq!(render(svg.as_bytes(), &empty_fonts(), &limited).unwrap_err().status, Status::LimitExceeded);
    assert!(render(svg.as_bytes(), &empty_fonts(), &options(Format::Pdf)).is_ok());
}

fn transparent(png: &[u8]) -> bool {
    tiny_skia::Pixmap::decode_png(png).unwrap().pixels().iter().all(|p| p.alpha() == 0)
}

#[test]
fn files_urls_and_nested_svg_are_never_loaded() {
    for href in ["/etc/hostname", "file:///etc/hostname", "https://example.com/a.png", "Cargo.toml",
                 "data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmciIHdpZHRoPSIxMCIgaGVpZ2h0PSIxMCI+PHJlY3Qgd2lkdGg9IjEwIiBoZWlnaHQ9IjEwIi8+PC9zdmc+"] {
        let svg = format!(r#"<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="10" height="10"><image width="10" height="10" xlink:href="{href}"/></svg>"#);
        let output = render(svg.as_bytes(), &empty_fonts(), &options(Format::Png)).unwrap();
        assert!(transparent(&output.data), "{href} was drawn");
    }
}

#[test]
fn embedded_raster_images_are_drawn() {
    let mut red = tiny_skia::Pixmap::new(2, 2).unwrap();
    red.fill(tiny_skia::Color::from_rgba8(255, 0, 0, 255));
    let encoded = base64(&red.encode_png().unwrap());
    let svg = format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><image width="10" height="10" href="data:image/png;base64,{encoded}"/></svg>"#);
    let output = render(svg.as_bytes(), &empty_fonts(), &options(Format::Png)).unwrap();
    assert!(!transparent(&output.data));
    assert!(render(svg.as_bytes(), &empty_fonts(), &options(Format::Pdf)).is_ok());
}

#[test]
fn system_aliases_use_the_sans_serif_font() {
    let Some(fonts) = dejavu() else { return };
    for family in ["-apple-system", "system-ui", "sans-serif", "NoSuchFamily"] {
        let svg = format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="200" height="40"><text x="5" y="30" font-family="{family}" font-size="20">Hello</text></svg>"#);
        let pdf = render(svg.as_bytes(), &fonts, &options(Format::Pdf)).unwrap().data;
        assert!(pdf.windows(10).any(|w| w == b"DejaVuSans"), "{family}: font not embedded");
        let png = render(svg.as_bytes(), &fonts, &options(Format::Png)).unwrap().data;
        assert!(!transparent(&png), "{family}: no glyphs drawn");
    }
}

/// The fonts in `tests/fonts`, in order; the first is `sans-serif`.
fn test_fonts(names: &[&str]) -> FontSet {
    let mut builder = FontSetBuilder::new();
    for name in names {
        builder.add_file(format!("{}/tests/fonts/{name}", env!("CARGO_MANIFEST_DIR")).into());
    }
    assert!(builder.set_generic(Generic::SansSerif, 0));
    builder.finish()
}

fn text_png(content: &str, attributes: &str, fonts: &FontSet) -> tiny_skia::Pixmap {
    let svg = format!(r#"<svg xmlns="http://www.w3.org/2000/svg" width="200" height="40"><text x="5" y="30" font-size="20" {attributes}>{content}</text></svg>"#);
    assert!(render(svg.as_bytes(), fonts, &options(Format::Pdf)).is_ok());
    tiny_skia::Pixmap::decode_png(&render(svg.as_bytes(), fonts, &options(Format::Png)).unwrap().data).unwrap()
}

const FAMILY: &str = "👩\u{200d}👩\u{200d}👧";

#[test]
fn fallback_uses_the_requested_weight() {
    for order in [["Thin", "Regular", "Bold"], ["Bold", "Regular", "Thin"], ["Regular", "Thin", "Bold"]] {
        let files = order.map(|weight| format!("Japanese-{weight}.otf"));
        let fonts = test_fonts(&["Latin-Regular.otf", &files[0], &files[1], &files[2]]);
        let mut renderings = Vec::new();
        for weight in [100, 400, 700] {
            let named = text_png("日本", &format!(r#"font-family="Test Japanese" font-weight="{weight}""#), &fonts);
            let fallback = text_png("日本", &format!(r#"font-weight="{weight}""#), &fonts);
            assert!(named == fallback, "{order:?}, weight {weight}");
            renderings.push(fallback);
        }
        assert!(renderings[0] != renderings[1] && renderings[1] != renderings[2]);
    }
}

#[test]
fn combined_emoji_are_drawn_next_to_other_text() {
    let fonts = test_fonts(&["Latin-Regular.otf", "Japanese-Regular.otf", "Emoji.ttf"]);
    // The emoji alone always worked; other text must not change its pixels.
    for emoji in [FAMILY, "🇯🇵", "🌳"] {
        let alone = text_png(emoji, "", &fonts);
        let end = (0..alone.width()).rev().find(|x| (0..alone.height()).any(|y| alone.pixel(*x, y).unwrap().alpha() > 0)).unwrap();
        assert!(end > 30, "{emoji} wasn't drawn");
        for other in ["ok", "日本", "日本 ok"] {
            let label = text_png(&format!("{emoji} {other}"), "", &fonts);
            let same = (0..=end).all(|x| (0..label.height()).all(|y| label.pixel(x, y) == alone.pixel(x, y)));
            assert!(same, "{emoji} {other}");
        }
    }
    // Characters after the emoji keep their own font.
    let missing = test_fonts(&["Latin-Regular.otf", "Emoji.ttf"]);
    let label = format!("{FAMILY} 日本");
    assert!(text_png(&label, "", &fonts) != text_png(&label, "", &missing));
}

#[test]
fn faces_without_readable_glyphs_are_skipped() {
    let fonts = test_fonts(&["Latin-Regular.otf", "Unreadable.otf", "Compressed.ttf", "Japanese-Regular.otf"]);
    assert_eq!(fonts.face_count(), 2);
    let expected = text_png("日本", "", &test_fonts(&["Latin-Regular.otf", "Japanese-Regular.otf"]));
    for family in ["sans-serif", "Test Unreadable", "Test Compressed"] {
        assert!(text_png("日本", &format!(r#"font-family="{family}""#), &fonts) == expected, "{family}");
    }
}

fn base64(data: &[u8]) -> String {
    const TABLE: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let mut out = String::new();
    for chunk in data.chunks(3) {
        let n = (u32::from(chunk[0]) << 16) | (u32::from(*chunk.get(1).unwrap_or(&0)) << 8) | u32::from(*chunk.get(2).unwrap_or(&0));
        for i in 0..4 {
            if i <= chunk.len() {
                out.push(TABLE[(n >> (18 - 6 * i) & 63) as usize] as char);
            } else {
                out.push('=');
            }
        }
    }
    out
}

// SPDX-License-Identifier: Apache-2.0
//! SVG to vector PDF (usvg + krilla-svg) and to PNG (resvg).
//!
//! Parsing is hardened for untrusted input: no DTDs (so no entity expansion),
//! a node limit, no file or network access for `<image>` (only embedded raster
//! data URLs), and no nested SVG images.

use std::sync::Arc;

use krilla::geom::Size;
use krilla::page::PageSettings;
use krilla::Document;
use krilla_svg::{SurfaceExt, SvgSettings};
use resvg::tiny_skia;
use usvg::fontdb::{self, Database, ID};
use usvg::{FontFamily, FontResolver, FontStretch, FontStyle, ImageHrefResolver, ImageKind, roxmltree};

use crate::fonts::FontSet;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(i32)]
pub enum Status {
    Ok = 0,
    InvalidInput = 1,
    LimitExceeded = 2,
    RenderFailed = 3,
    Internal = 4,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Format {
    Pdf,
    Png,
}

#[derive(Clone, Copy, Debug)]
pub struct RenderOptions {
    pub format: Format,
    /// PNG pixels per SVG user unit.
    pub scale: f32,
    pub maximum_pixels: u64,
    pub maximum_nodes: u32,
    /// Embed selectable text in PDF; otherwise glyphs become outlines.
    pub embed_text: bool,
    /// Resolution of filters, which PDF can only hold as images.
    pub filter_scale: f32,
}

#[derive(Debug)]
pub struct RenderOutput {
    pub data: Vec<u8>,
    pub width: f64,
    pub height: f64,
    pub pixel_width: u32,
    pub pixel_height: u32,
}

#[derive(Debug)]
pub struct Failure {
    pub status: Status,
    pub message: String,
}

fn fail(status: Status, message: impl Into<String>) -> Failure {
    Failure { status, message: message.into() }
}

pub fn render(svg: &[u8], fonts: &FontSet, options: &RenderOptions) -> Result<RenderOutput, Failure> {
    let text = std::str::from_utf8(svg).map_err(|e| fail(Status::InvalidInput, format!("SVG isn't valid UTF-8: {e}")))?;
    let xml_options = roxmltree::ParsingOptions { allow_dtd: false, nodes_limit: options.maximum_nodes, ..Default::default() };
    let xml = roxmltree::Document::parse_with_options(text, xml_options).map_err(|e| match e {
        roxmltree::Error::NodesLimitReached => fail(Status::LimitExceeded, "SVG has too many nodes"),
        other => fail(Status::InvalidInput, format!("SVG isn't well-formed XML: {other}")),
    })?;
    let usvg_options = usvg::Options {
        resources_dir: None,
        font_family: fonts.default_family.clone(),
        fontdb: fonts.db.clone(),
        font_resolver: font_resolver(),
        image_href_resolver: image_resolver(),
        ..Default::default()
    };
    let tree = usvg::Tree::from_xmltree(&xml, &usvg_options).map_err(|e| match e {
        usvg::Error::ElementsLimitReached => fail(Status::LimitExceeded, "SVG has too many elements"),
        other => fail(Status::InvalidInput, format!("Invalid SVG: {other}")),
    })?;
    let size = tree.size();
    let (width, height) = (size.width(), size.height());
    if !(width > 0.0 && height > 0.0 && width.is_finite() && height.is_finite()) {
        return Err(fail(Status::InvalidInput, "SVG has no positive size"));
    }
    match options.format {
        Format::Pdf => pdf(&tree, width, height, options),
        Format::Png => png(&tree, width, height, options),
    }
}

fn pdf(tree: &usvg::Tree, width: f32, height: f32, options: &RenderOptions) -> Result<RenderOutput, Failure> {
    let page_size = Size::from_wh(width, height).ok_or_else(|| fail(Status::InvalidInput, "SVG has no positive size"))?;
    let mut document = Document::new();
    let mut page = document.start_page_with(PageSettings::new(page_size));
    let mut surface = page.surface();
    let settings = SvgSettings { embed_text: options.embed_text, filter_scale: options.filter_scale };
    let drawn = surface.draw_svg(tree, page_size, settings);
    surface.finish();
    page.finish();
    drawn.ok_or_else(|| fail(Status::RenderFailed, "krilla couldn't draw the SVG"))?;
    let data = document.finish().map_err(|e| fail(Status::RenderFailed, format!("PDF export failed: {e:?}")))?;
    Ok(RenderOutput { data, width: width as f64, height: height as f64, pixel_width: 0, pixel_height: 0 })
}

fn png(tree: &usvg::Tree, width: f32, height: f32, options: &RenderOptions) -> Result<RenderOutput, Failure> {
    let scale = options.scale;
    if !(scale > 0.0 && scale.is_finite()) {
        return Err(fail(Status::InvalidInput, "Scale must be finite and positive"));
    }
    let (w, h) = ((width * scale).ceil(), (height * scale).ceil());
    if !(w >= 1.0 && h >= 1.0 && w <= u32::MAX as f32 && h <= u32::MAX as f32) {
        return Err(fail(Status::LimitExceeded, "Image size is out of range"));
    }
    let (w, h) = (w as u32, h as u32);
    if u64::from(w) * u64::from(h) > options.maximum_pixels {
        return Err(fail(Status::LimitExceeded, format!("{w} × {h} pixels exceed the limit of {}", options.maximum_pixels)));
    }
    let mut pixmap = tiny_skia::Pixmap::new(w, h).ok_or_else(|| fail(Status::LimitExceeded, "Couldn't allocate the image"))?;
    resvg::render(tree, tiny_skia::Transform::from_scale(scale, scale), &mut pixmap.as_mut());
    let data = pixmap.encode_png().map_err(|e| fail(Status::RenderFailed, format!("PNG encoding failed: {e}")))?;
    Ok(RenderOutput { data, width: width as f64, height: height as f64, pixel_width: w, pixel_height: h })
}

/// Maps a family name used by Apple and web content to a generic family.
fn alias(name: &str) -> Option<fontdb::Family<'static>> {
    match name.trim().to_ascii_lowercase().as_str() {
        "-apple-system" | "system-ui" | "blinkmacsystemfont" | "ui-sans-serif" | "ui-rounded" => Some(fontdb::Family::SansSerif),
        "ui-serif" => Some(fontdb::Family::Serif),
        "ui-monospace" => Some(fontdb::Family::Monospace),
        _ => None,
    }
}

/// Like usvg's default selector, with Apple and CSS system aliases and a
/// sans-serif (not serif) last resort.
fn font_resolver() -> FontResolver<'static> {
    FontResolver {
        select_font: Box::new(|font, db: &mut Arc<Database>| {
            let mut families: Vec<fontdb::Family> = font
                .families()
                .iter()
                .map(|family| match family {
                    FontFamily::Serif => fontdb::Family::Serif,
                    FontFamily::SansSerif => fontdb::Family::SansSerif,
                    FontFamily::Cursive => fontdb::Family::Cursive,
                    FontFamily::Fantasy => fontdb::Family::Fantasy,
                    FontFamily::Monospace => fontdb::Family::Monospace,
                    FontFamily::Named(name) => alias(name).unwrap_or(fontdb::Family::Name(name)),
                })
                .collect();
            families.push(fontdb::Family::SansSerif);
            let (weight, stretch, style) = traits(font);
            let query = fontdb::Query { families: &families, weight, stretch, style };
            let found: Option<ID> = db.query(&query);
            found
        }),
        select_fallback: Box::new(|c, font, used, db| fallback(c, font, used, db)),
    }
}

/// The weight, stretch and style an element asks for.
fn traits(font: &usvg::Font) -> (fontdb::Weight, fontdb::Stretch, fontdb::Style) {
    let stretch = match font.stretch() {
        FontStretch::UltraCondensed => fontdb::Stretch::UltraCondensed,
        FontStretch::ExtraCondensed => fontdb::Stretch::ExtraCondensed,
        FontStretch::Condensed => fontdb::Stretch::Condensed,
        FontStretch::SemiCondensed => fontdb::Stretch::SemiCondensed,
        FontStretch::Normal => fontdb::Stretch::Normal,
        FontStretch::SemiExpanded => fontdb::Stretch::SemiExpanded,
        FontStretch::Expanded => fontdb::Stretch::Expanded,
        FontStretch::ExtraExpanded => fontdb::Stretch::ExtraExpanded,
        FontStretch::UltraExpanded => fontdb::Stretch::UltraExpanded,
    };
    let style = match font.style() {
        FontStyle::Normal => fontdb::Style::Normal,
        FontStyle::Italic => fontdb::Style::Italic,
        FontStyle::Oblique => fontdb::Style::Oblique,
    };
    (fontdb::Weight(font.weight()), stretch, style)
}

/// The font for a character the fonts in `used` don't have: the first family in
/// the set with that character, in its face closest to the requested font.
/// usvg's default takes the first face, whatever its weight.
fn fallback(c: char, font: &usvg::Font, used: &[ID], db: &Database) -> Option<ID> {
    let usable = |id: ID| {
        !used.contains(&id)
            && db.with_face_data(id, |data, index| {
                ttf_parser::Face::parse(data, index).is_ok_and(|face| face.glyph_index(c).is_some())
            }) == Some(true)
    };
    let first = db.faces().find(|face| usable(face.id))?;
    let (weight, stretch, style) = traits(font);
    let families = [fontdb::Family::Name(&first.families.first()?.0)];
    let closest = db.query(&fontdb::Query { families: &families, weight, stretch, style });
    closest.filter(|id| usable(*id)).or(Some(first.id))
}

/// Embedded raster images only: no file paths, URLs or nested SVG documents.
fn image_resolver() -> ImageHrefResolver<'static> {
    ImageHrefResolver {
        resolve_data: Box::new(|mime: &str, data: Arc<Vec<u8>>, _: &usvg::Options| {
            let kind = match mime {
                "image/png" => "png",
                "image/jpg" | "image/jpeg" => "jpeg",
                "image/gif" => "gif",
                "image/webp" => "webp",
                "text/plain" | "" => sniff(&data)?,
                _ => return None,
            };
            Some(match kind {
                "png" => ImageKind::PNG(data),
                "jpeg" => ImageKind::JPEG(data),
                "gif" => ImageKind::GIF(data),
                _ => ImageKind::WEBP(data),
            })
        }),
        resolve_string: Box::new(|_: &str, _: &usvg::Options| None),
    }
}

fn sniff(data: &[u8]) -> Option<&'static str> {
    if data.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some("png")
    } else if data.starts_with(&[0xFF, 0xD8, 0xFF]) {
        Some("jpeg")
    } else if data.starts_with(b"GIF87a") || data.starts_with(b"GIF89a") {
        Some("gif")
    } else if data.len() > 12 && &data[0..4] == b"RIFF" && &data[8..12] == b"WEBP" {
        Some("webp")
    } else {
        None
    }
}

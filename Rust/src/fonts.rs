// SPDX-License-Identifier: Apache-2.0
//! Font sets: an immutable font database shared by renders on any thread.

use std::path::PathBuf;
use std::sync::Arc;

use usvg::fontdb::{Database, ID, Language, Source};

/// Which generic CSS family a source provides.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Generic {
    SansSerif = 0,
    Serif = 1,
    Monospace = 2,
}

impl Generic {
    pub fn from_raw(raw: u32) -> Option<Self> {
        match raw {
            0 => Some(Self::SansSerif),
            1 => Some(Self::Serif),
            2 => Some(Self::Monospace),
            _ => None,
        }
    }
}

/// Collects font files and data, then freezes them into a [`FontSet`].
///
/// Each added source gets an index; a generic family is assigned by naming the
/// source whose first face provides it, so callers never need to know the
/// family name stored inside a font file.
#[derive(Default)]
pub struct FontSetBuilder {
    db: Database,
    sources: Vec<Vec<ID>>,
    generics: [Option<usize>; 3],
}

impl FontSetBuilder {
    pub fn new() -> Self {
        Self::default()
    }

    /// Adds a font file (TTF, OTF or a collection). Its data is mapped, not
    /// copied. Returns the source index and the number of usable faces found.
    pub fn add_file(&mut self, path: PathBuf) -> (usize, usize) {
        let ids = self.db.load_font_source(Source::File(path));
        if let Some(id) = ids.first() {
            // Keeps the file mapped, so that looking for a fallback doesn't open
            // every font again.
            // SAFETY: as for the mapping usvg makes of each font it draws with,
            // font files are expected not to change while the set exists.
            unsafe { self.db.make_shared_face_data(*id) };
        }
        self.push(ids.to_vec())
    }

    /// Adds font data owned by the set. Returns the source index and the number
    /// of usable faces found.
    pub fn add_data(&mut self, data: Vec<u8>) -> (usize, usize) {
        let ids = self.db.load_font_source(Source::Binary(Arc::new(data)));
        self.push(ids.to_vec())
    }

    fn push(&mut self, mut ids: Vec<ID>) -> (usize, usize) {
        // A face whose glyphs can't be drawn would claim its characters and
        // leave the text blank, so it must not take part in font selection.
        ids.retain(|id| {
            let drawable = self.db.with_face_data(*id, is_drawable).unwrap_or(false);
            if !drawable {
                self.db.remove_face(*id);
            }
            drawable
        });
        let count = ids.len();
        self.sources.push(ids);
        (self.sources.len() - 1, count)
    }

    /// Uses the family of the first face of `source` for a generic family.
    /// Returns false if the source doesn't exist or has no face.
    pub fn set_generic(&mut self, generic: Generic, source: usize) -> bool {
        match self.sources.get(source) {
            Some(ids) if !ids.is_empty() => {
                self.generics[generic as usize] = Some(source);
                true
            }
            _ => false,
        }
    }

    /// The family name of a source's first face, preferring the English name.
    fn family(&self, source: usize) -> Option<String> {
        let id = *self.sources.get(source)?.first()?;
        let face = self.db.face(id)?;
        face.families
            .iter()
            .find(|(_, language)| *language == Language::English_UnitedStates)
            .or_else(|| face.families.first())
            .map(|(name, _)| name.clone())
    }

    pub fn finish(mut self) -> FontSet {
        let sans = self.generics[0].and_then(|s| self.family(s));
        let serif = self.generics[1].and_then(|s| self.family(s));
        let mono = self.generics[2].and_then(|s| self.family(s));
        if let Some(name) = &sans {
            self.db.set_sans_serif_family(name.clone());
            // Documents rarely mean a specific cursive or fantasy face.
            self.db.set_cursive_family(name.clone());
            self.db.set_fantasy_family(name.clone());
        }
        if let Some(name) = &serif {
            self.db.set_serif_family(name.clone());
        }
        if let Some(name) = &mono {
            self.db.set_monospace_family(name.clone());
        }
        FontSet {
            db: Arc::new(self.db),
            default_family: sans.or(serif).or(mono).unwrap_or_else(|| "sans-serif".into()),
        }
    }
}

/// Whether the face has glyphs in a format the renderers read. Apple's `hvgl`
/// outlines, as in PingFang, and the `emjc` images of the iOS emoji font aren't.
fn is_drawable(data: &[u8], index: u32) -> bool {
    let Ok(face) = ttf_parser::Face::parse(data, index) else { return false };
    let tables = face.tables();
    if let Some(sbix) = tables.sbix {
        // The outlines of such a font are often empty placeholders.
        return sbix.strikes.into_iter().any(|strike| {
            (0..face.number_of_glyphs()).any(|glyph| strike.get(ttf_parser::GlyphId(glyph)).is_some())
        });
    }
    tables.glyf.is_some()
        || tables.cff.is_some()
        || tables.cff2.is_some()
        || tables.cbdt.is_some()
        || tables.colr.is_some()
        || tables.svg.is_some()
}

/// An immutable font database. Cloning the inner `Arc` per render is cheap.
pub struct FontSet {
    pub(crate) db: Arc<Database>,
    /// Used when an element names no family.
    pub(crate) default_family: String,
}

impl FontSet {
    pub fn face_count(&self) -> usize {
        self.db.len()
    }
}

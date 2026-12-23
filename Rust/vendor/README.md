# Vendored crates

`usvg` is usvg 0.47.0 from crates.io (MIT OR Apache-2.0) with
[`usvg.patch`](usvg.patch) applied; `Rust/Cargo.toml` replaces the published
crate with it. `Scripts/check-vendored-usvg.sh` verifies that nothing else
differs. The patch changes font fallback in three files:

- `src/text/layout.rs`: glyphs from a fallback font are merged by text cluster
  instead of one by one. Before, a label with other text next to a combined
  emoji, flag or skin tone kept boxes for every missing character
  ([linebender/resvg#861](https://github.com/linebender/resvg/issues/861)).
  Based on [linebender/resvg#1087](https://github.com/linebender/resvg/pull/1087),
  with lookups that stay fast for long text.
- `src/text/mod.rs`, `src/parser/mod.rs`: the fallback selector also receives
  the requested font, as in usvg 0.51, so it can choose a matching weight.

Remove the copy once krilla-svg uses a usvg release with both changes.

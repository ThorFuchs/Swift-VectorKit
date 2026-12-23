# Test fonts

Small subsets for `Rust/src/tests.rs`, renamed so that nobody mistakes them for
the originals. They aren't part of the bridge. All are under the
[SIL Open Font License 1.1](OFL-1.1.txt).

| File | Made from | Characters |
| --- | --- | --- |
| `Latin-Regular.otf` | Noto Sans CJK JP, © 2014-2021 Adobe | `emoji ok` |
| `Japanese-{Thin,Regular,Bold}.otf` | Noto Sans CJK JP | `日本` |
| `Unreadable.otf` | Noto Sans CJK JP, without its outline table | `日本` |
| `Compressed.ttf` | `Unreadable.otf`, with dummy `emjc` images | `日本` |
| `Emoji.ttf` | Noto Color Emoji, © 2022 Google Inc. | 👩‍👩‍👧 🇯🇵 🌳 and their parts |

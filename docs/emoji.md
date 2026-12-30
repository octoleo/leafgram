# Monochrome emoji

Papergram draws emoji on the reader with the same packaged images on every
device. The four transparent PNGs in `app/assets/` have 24 columns and 20
rows of 24-pixel tiles. Studio converts them to XIC. `app/emoji.lua` draws
a source rectangle from one sheet for each symbol. Text outside the symbol
runs uses the selected reader font.

The map holds 1,870 rendered tiles and 30 sequence aliases. Skin tones and
emoji presentation selectors share the same monochrome glyph. Some newer
combinations use their component glyphs. The original UTF-8 message is
unchanged. This atlas does not include Telegram's downloadable stickers or
animated custom artwork.

## Regular builds and GitHub Actions

The four PNGs and `app/emoji_map.lua` are versioned inputs. Building the app
requires no system emoji font, downloaded artwork or rendering libraries.
From the repository root, verify the checked-in inputs with

```sh
(cd app && sha256sum --strict --check ../tools/emoji.sha256)
```

## Rebuild the atlas

This optional maintainer step uses the monochrome **Noto Emoji 2.001**
variable font from [Debian's Blender data package](https://packages.debian.org/trixie/blender-data)
and [Unicode Emoji 15.1](https://www.unicode.org/Public/emoji/15.1/emoji-test.txt)
from [Debian's Unicode data package](https://packages.debian.org/trixie/unicode-data).
The generator checks the SHA-256 digest of each source before rendering.
It does not contact any service or read Telegram credentials.

Run on Debian 13 amd64, in the repository root. For a root shell in
a Debian 13 CI container, omit `sudo`.

```sh
sudo apt-get update
sudo apt-get install --no-install-recommends \
    g++ pkg-config libfreetype-dev libharfbuzz-dev libcairo2-dev \
    imagemagick nodejs blender-data=4.3.2+dfsg-2 unicode-data=15.1.0-1

work=$(mktemp -d)
tools/emoji/regenerate "$work/sheets"
```

The output directory must be new. It contains `assets/emoji_0.png` through
`assets/emoji_3.png` and `emoji_map.lua`. The final check compares all five
files to the repository digests. A mismatch exits with an error and leaves
the new files available for inspection. No app file is overwritten.
For local copies of the same input files, set `NOTO_EMOJI_FONT` and
`UNICODE_EMOJI_TEST` to the corresponding paths.

The renderer sets the weight to 485 and uses HarfBuzz and FreeType to
select each glyph. Cairo rasterizes it at four times the target size and
the renderer thresholds 4 × 4 cell averages. ImageMagick writes the PNGs
with black ink and transparent paper. The reference environment uses
ImageMagick 7.1.1-43, Cairo 1.18.4 and libpng 1.6.48. Library changes can
affect rasterization or PNG compression. For an intentional upgrade, review
new symbols, inspect the atlas and compare tile order with the map before
updating all five files and their checksums together.

## Attribution

The Noto Emoji glyphs use the SIL Open Font License 1.1. The Unicode
sequence data uses the Unicode License v3. Preserve the [copyright and
permission notices](emoji-licenses.txt) with redistributions. The generated
Lua map also carries the font notice.

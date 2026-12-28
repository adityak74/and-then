# And Then, the typeface

A text face for writing all day, made for this app.

**The idea:** every letter comes in at the top left and leaves at the bottom right, so a word is one line being carried on.

- The first stroke starts with a small flag, cut by the pen. The last stroke stands on a flat heel and lifts a toe forward. Strokes in between stand plain.
- Counters lean back a little and joins thin out, as they would from a broad pen.
- Outer corners are eased by about six thousandths of an em, as ink would.
- The italic takes the same path faster: arches leave the stem low, `a` is one bowl, `f` goes below the line, `e` turns its eye in one movement, and the toe is round.

## Build

```
python3 -m venv fonts/.venv && fonts/.venv/bin/pip install -r fonts/requirements.txt
fonts/.venv/bin/python fonts/build.py            # writes Resources/Fonts/AndThen-*.ttf, about a second
fonts/.venv/bin/python fonts/tools/check.py Resources/Fonts
fonts/.venv/bin/python fonts/tools/proof.py      # redraws docs/samples/type-*.png with CoreText
fonts/.venv/bin/python fonts/tools/similar.py Resources/Fonts/AndThen-Regular.ttf regular
```

`build.py <folder> Regular,Italic` builds some styles somewhere else, for trying things out. The same source always gives the same bytes.

## Use

| Style | PostScript name |
|---|---|
| Regular | `AndThen-Regular` |
| Italic | `AndThen-Italic` |
| Bold | `AndThen-Bold` |
| Bold Italic | `AndThen-BoldItalic` |

- Writing: 18 pt with a line height of 27 (1.5). It works from 16 to 22. The font's own line height is 1.24.
- Large lines: line height 1.15 to 1.2.
- Do not set `.kern: 0` on text. On macOS that switches the font's kerning off; leave the attribute out.
- Figures are lining by default, a little lower than capitals. `onum` gives old-style figures, `tnum` equal widths.
- Other features: `kern`, `mark`, `mkmk`, `ccmp`, `locl` (Romanian), `frac`, `sups`, `subs`, `ordn`, `case` (dashes, brackets and quotes for all capitals). There are no f-ligatures: `f` is narrow enough not to need them.

It covers Latin for Western and Central European languages, Turkish, the Baltic languages, Romanian and Vietnamese. It has no Greek or Cyrillic, so the system font takes over for those.

## Change it

| File | What is in it |
|---|---|
| `src/style.py` | Stem, thin stroke, x-height, flag, toe and spacing for each style. Start here. |
| `src/roman.py`, `src/italic.py` | One recipe per letter, written as outlines |
| `src/extra.py` | Other letters, figures, punctuation, symbols, accents |
| `src/geom.py` | Curves, union, easing of corners |
| `src/spacing.py` | Measures the white beside each letter; sidebearings and kerning come from that |
| `src/charset.py`, `src/features.py`, `src/compile.py` | Coverage, OpenType features, the font file |

After a change, look at a paragraph at 18 pt before looking at a letter at 200.

## Licence

Every outline was drawn for this project; none was taken from another font. The typeface belongs to the owner of And Then and is not for separate distribution.

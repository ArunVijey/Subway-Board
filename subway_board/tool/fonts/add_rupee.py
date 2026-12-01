"""Gives the bundled Barlow Condensed fonts a ₹ (they have none).

Barlow Condensed has no Indian rupee sign, so Android drew every ₹ beside a
Barlow number in its own fallback font: wide, not condensed, a different
weight. This copies Inter's ₹ into each Barlow weight at 72% size, sitting on
the baseline (the type pass in 2.9, option B): the symbol reads as a unit and
the number carries the weight. Both fonts are SIL OFL 1.1 with no Reserved
Font Name, so a modified Barlow may keep its name.

Run from the project root (fontTools needed: pip install fonttools):
    python -I tool/fonts/add_rupee.py
Re-running replaces the glyph, so it is safe to run again.
"""
import os

from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

RUPEE = 0x20B9
SCALE = 0.72
INTER = 'tool/fonts-full/Inter.ttf'
# Barlow weight -> the Inter weight whose ₹ sits well beside it (as in the approved mock-up).
TARGETS = {
    'assets/fonts/BarlowCondensed-SemiBold.ttf': 600,
    'assets/fonts/BarlowCondensed-Bold.ttf': 700,
    'assets/fonts/BarlowCondensed-ExtraBold.ttf': 700,
}


def inter_rupee(weight):
    """Inter's ₹ at [weight] (text optical size), as a recording plus its advance."""
    inter = instantiateVariableFont(TTFont(INTER), {'wght': weight, 'opsz': 14})
    name = inter.getBestCmap()[RUPEE]
    pen = DecomposingRecordingPen(inter.getGlyphSet())
    inter.getGlyphSet()[name].draw(pen)
    return pen, inter['hmtx'][name][0], inter['head'].unitsPerEm


def add(path, weight):
    rec, advance, inter_upm = inter_rupee(weight)
    font = TTFont(path)
    s = SCALE * font['head'].unitsPerEm / inter_upm
    tt = TTGlyphPen(None)
    rec.replay(TransformPen(tt, (s, 0, 0, s, 0, 0)))
    glyph = tt.glyph()

    name = 'uni20B9'
    order = font.getGlyphOrder()
    if name not in order:
        font.setGlyphOrder(order + [name])
    font['glyf'][name] = glyph
    glyph.recalcBounds(font['glyf'])
    width = round(advance * s)
    font['hmtx'][name] = (width, glyph.xMin if glyph.numberOfContours else 0)
    for table in font['cmap'].tables:
        if table.isUnicode():
            table.cmap[RUPEE] = name
    font.save(path)
    print(f'{os.path.basename(path)}: ₹ from Inter {weight} at {SCALE:.0%}, advance {width}/{font["head"].unitsPerEm}')


if __name__ == '__main__':
    for p, w in TARGETS.items():
        add(p, w)

"""Trims the bundled Inter to what the app draws (2.9 type pass, step 6).

The app never sets Inter's optical-size axis, so Flutter and the widget always
draw it at the default (opsz 14), and it uses weights 400-800 only. Pinning
opsz at 14 and limiting wght to 400-800 leaves every drawn glyph the same (the
largest outline change is under 1/2048 em) and makes the file 502 KB -> 290 KB.

Run from the project root (fontTools needed: pip install fonttools):
    python -I tool/fonts/trim_inter.py
Safe to re-run: a file already trimmed is left alone.
"""
import os

from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

PATH = 'assets/fonts/Inter.ttf'

font = TTFont(PATH)
axes = {a.axisTag: (a.minValue, a.defaultValue, a.maxValue) for a in font['fvar'].axes}
if 'opsz' not in axes and axes.get('wght') == (400, 400, 800):
    print('Inter.ttf is already trimmed')
else:
    before = os.path.getsize(PATH)
    instantiateVariableFont(font, {'opsz': 14, 'wght': (400, 400, 800)}, inplace=True)
    font.save(PATH)
    print(f'Inter.ttf: {before // 1024} KB -> {os.path.getsize(PATH) // 1024} KB (opsz 14, wght 400-800)')

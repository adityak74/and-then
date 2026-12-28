#!/usr/bin/env python3
"""Draws the proof pictures in docs/samples with CoreText, exactly as macOS shows the font.
The fonts are registered for the drawing process only; nothing is installed."""
import glob
import json
import os
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, '..', '..')
OUT = os.path.join(ROOT, 'docs', 'samples')
FONTS = sorted(glob.glob(os.path.join(ROOT, 'Resources', 'Fonts', 'AndThen-*.ttf')))
R, B, I, Z = 'AndThen-Regular', 'AndThen-Bold', 'AndThen-Italic', 'AndThen-BoldItalic'
P1 = ('The night train was already moving when she found the letter. It had been folded twice, pressed flat under the seat, and somebody had written her name on it in green ink. '
      'She did not know anyone who owned green ink. “Sit down,” said the old man by the window, “you are making the lamps nervous.” So she sat, and the fields went by in the dark.')
P2 = 'Every village had one lit window. She counted eleven before she opened the page. It was shorter than she expected: a time, a street, and the word please. What kind of person asks so little?'
SCREEN = ('INT. NIGHT TRAIN – LATER\n\nThe lamps swing. MARGUERITE (70s, coat buttoned to the chin) has not turned a page since 11:45.\n\n                    MARGUERITE\n          You read it wrong. Everyone does.\n\n                    TOMAS\n          There are only nine words in it.\n\n'
          '                    MARGUERITE\n          And then?')
tmp = tempfile.mkdtemp()
tool = os.path.join(tmp, 'render')
subprocess.run(['swiftc', '-O', os.path.join(HERE, 'render.swift'), '-o', tool], check=True)


def draw(name, blocks, w, h, scale=1.0, bg='ffffff'):
    job = os.path.join(tmp, name + '.json')
    with open(job, 'w') as f:
        json.dump(dict(out=os.path.join(OUT, name + '.png'), width=float(w), height=float(h), scale=scale, bg=bg, fonts=FONTS, blocks=blocks), f)
    subprocess.run([tool, job], check=True)
    print(name, os.path.getsize(os.path.join(OUT, name + '.png')) // 1024, 'KB')


def t(font, size, text, x, y, w, line=None, **k):
    return dict(font=font, size=float(size), text=text, x=float(x), y=float(y), w=float(w), line=float(line or size * 1.5), **k)


draw('type-specimen', [
    t(R, 172, 'and then?', 56, 10, 1500, 210), t(I, 172, 'and then she', 56, 200, 1500, 210),
    t(R, 74, 'abcdefghijklmnopqrstuvwxyz', 60, 440, 1500, 96), t(R, 74, 'ABCDEFGHIJKLMNOPQRS', 60, 536, 1500, 96), t(R, 74, 'TUVWXYZ & 0123456789 ?!;', 60, 632, 1500, 96),
    t(I, 74, 'abcdefghijklmnopqrstuvwxyz', 60, 742, 1500, 96), t(B, 74, 'abcdefghijklmnopqrstuvw', 60, 838, 1500, 96), t(Z, 74, 'abcdefghijklmnopqrstuvwxyz', 60, 934, 1500, 96),
    t(R, 34, 'Où étais-tu ? Zażółć gęślą jaźń. Příliš žluťoučký kůň. İstanbul’da ığdır. Ģimene ķēve.', 60, 1060, 1450, 54), t(R, 34, 'Știți că țara însăși. Đường về nhà, những người bạn đã đợi. Þórður. Größe. «¿Qué?» £42 €50', 60, 1114, 1450, 54),
], 1500, 1200)

half = 620
blocks = [dict(rect='1c1c1e', x=float(half), y=0.0, w=float(half), h=1240.0, font='', size=1.0)]
for x, c in ((0, '1d1d1f'), (half, 'e8e6e3')):
    y = 22
    for s, txt in ((16, P1), (18, P1), (20, P2)):
        n = {16: 6, 18: 7, 20: 5}[s]
        blocks.append(t(R, s, txt, x + 32, y, half - 64, round(s * 1.5), color=c))
        y += n * round(s * 1.5) + 14
    blocks.append(t(I, 18, P2, x + 32, y, half - 64, 27, color=c)); y += 27 * 4 + 14
    blocks.append(t(B, 18, P2, x + 32, y, half - 64, 27, color=c)); y += 27 * 5 + 10
    blocks.append(t(R, 16, SCREEN, x + 32, y, half - 64, 24, color=c))
draw('type-text', blocks, half * 2, 1190, 2)
short = P1[:P1.index(' “Sit')]
b, y = [], 16
for lab, f in (('And Then', R), ('System serif', 'serif'), ('System', 'system')):
    b += [t('system', 11, lab, 24, y, 300, 16, color='8a8a8e'), t(f, 18, short, 24, y + 18, 640, 27)]
    y += 138
draw('type-compare', b, 688, y - 6, 2)

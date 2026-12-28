#!/usr/bin/env python3
"""Is it its own? Compares filled letter shapes with every installed Latin text font.

Each letter is scaled to a common height (its own width kept) and drawn as a 64-row bitmap, centred.
Score = overlap / union, best of small sideways shifts: 1.0 is the same shape. This only looks at
finished fonts; nothing measured here feeds the design.
Usage: similar.py AndThen-Regular.ttf [regular|bold|italic]
"""
import glob
import os
import sys
from multiprocessing import Pool

import logging

import numpy as np
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.ttLib import TTCollection, TTFont
from PIL import Image, ImageDraw

logging.disable(logging.WARNING)      # old fonts on the system are full of small faults
KEYS = 'aegnRSQtkfyGMbsr&'
H, W, UP = 64, 96, 4


def outline(font, ch):
    cm = font.getBestCmap() or {}
    if ord(ch) not in cm:
        return None
    gs = font.getGlyphSet()
    pen = DecomposingRecordingPen(gs)
    gs[cm[ord(ch)]].draw(pen)
    loops, cur = [], []
    for op, a in pen.value:
        if op == 'moveTo':
            cur = [a[0]]
        elif op == 'lineTo':
            cur.append(a[0])
        elif op == 'curveTo':
            p = [cur[-1]] + list(a)
            for i in range(1, 9):
                t = i / 8; m = 1 - t
                cur.append(tuple(m**3 * p[0][k] + 3 * m * m * t * p[1][k] + 3 * m * t * t * p[2][k] + t**3 * p[3][k] for k in (0, 1)))
        elif op == 'qCurveTo':
            pts = list(a)
            if pts[-1] is None:
                pts = pts[:-1]
                s = tuple((pts[-1][k] + pts[0][k]) / 2 for k in (0, 1))
                cur = [s]; pts.append(s)
            for i in range(len(pts) - 1):
                c = pts[i]
                e = pts[i + 1] if i == len(pts) - 2 else tuple((pts[i][k] + pts[i + 1][k]) / 2 for k in (0, 1))
                b = cur[-1]
                for j in range(1, 6):
                    t = j / 5; m = 1 - t
                    cur.append(tuple(m * m * b[k] + 2 * m * t * c[k] + t * t * e[k] for k in (0, 1)))
        elif op in ('closePath', 'endPath'):
            if len(cur) > 2:
                loops.append(cur)
            cur = []
    return loops or None


def area(l):
    return sum(l[i - 1][0] * l[i][1] - l[i][0] * l[i - 1][1] for i in range(len(l)))


def bitmap(loops):
    xs = [p[0] for l in loops for p in l]; ys = [p[1] for l in loops for p in l]
    h = max(ys) - min(ys)
    if h <= 0:
        return None
    k = H * UP / h
    ox = W * UP / 2 - (max(xs) + min(xs)) / 2 * k
    acc = np.zeros((H * UP, W * UP), np.int16)
    for l in loops:
        im = Image.new('1', (W * UP, H * UP))
        ImageDraw.Draw(im).polygon([(x * k + ox, (max(ys) - y) * k) for x, y in l], fill=1)
        acc += np.array(im, np.int16) * (1 if area(l) > 0 else -1)
    a = (acc != 0).astype(np.float32)
    return a.reshape(H, UP, W, UP).mean((1, 3))


def shapes(font):
    r = {}
    for ch in KEYS:
        try:
            o = outline(font, ch)
            b = bitmap(o) if o else None
        except Exception:
            b = None
        if b is not None:
            r[ch] = b
    return r


def score(a, b):
    best = 0
    for d in range(-4, 5):
        c = np.roll(b, d, 1)
        best = max(best, float(np.minimum(a, c).sum() / np.maximum(a, c).sum()))
    return best


def load(path):
    out = []
    try:
        fonts = TTCollection(path, lazy=True).fonts if path.lower().endswith(('ttc', 'otc')) else [TTFont(path, lazy=True)]
    except Exception:
        return out
    for f in fonts:
        try:
            n = f['name']
            fam, sub = n.getBestFamilyName() or '?', n.getBestSubFamilyName() or ''
            w = f['OS/2'].usWeightClass
            it = bool(f['head'].macStyle & 2) or 'talic' in sub or 'blique' in sub
            want = {'regular': 300 <= w <= 500 and not it, 'bold': w >= 600 and not it, 'italic': 300 <= w <= 500 and it}[MODE]
            if fam.startswith(('And Then', '.Last')) or not want:
                continue
            s = shapes(f)
            if len(s) > len(KEYS) - 3:
                out.append((fam, sub, {ch: score(MINE[ch], s[ch]) for ch in s}))
        except Exception:
            pass
    return out


MODE = sys.argv[2] if len(sys.argv) > 2 else 'regular'
MINE = shapes(TTFont(sys.argv[1])) if len(sys.argv) > 1 else {}

if __name__ == '__main__':
    paths = [p for d in ('/System/Library/Fonts', '/Library/Fonts', os.path.expanduser('~/Library/Fonts'), '/System/Library/AssetsV2') for p in glob.glob(d + '/**/*', recursive=True) if p.lower().endswith(('.ttf', '.otf', '.ttc', '.otc'))]
    import multiprocessing as mp
    mp.set_start_method('fork')
    with Pool(5) as pool:
        res = [r for rs in pool.imap_unordered(load, paths, chunksize=4) for r in rs]
    fam = {}
    for f, s, d in res:
        m = float(np.mean(list(d.values())))
        if f not in fam or m > fam[f][0]:
            fam[f] = (m, s, d)
    print('%d font files, %d families' % (len(paths), len(fam)))
    for f, (m, s, d) in sorted(fam.items(), key=lambda kv: -kv[1][0])[:12]:
        print('%.3f  %-26s %-12s %s' % (m, f, s, ' '.join('%s%.2f' % (k, v) for k, v in d.items())))
    print('nearest by letter:')
    for ch in KEYS:
        t = sorted(((d.get(ch, 0), f) for f, (m, s, d) in fam.items()), reverse=True)[:3]
        print('  %s  %s' % (ch, ', '.join('%s %.2f' % (f, v) for v, f in t)))

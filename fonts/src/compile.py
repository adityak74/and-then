"""From recipes to a finished TrueType file."""
import os
import unicodedata

import numpy as np
import pathops
from fontTools.agl import UV2AGL
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import newTable

import charset
import extra
import features
import geom
import italic
import roman
import spacing
from style import Style

UPM = 2000
K = UPM / 1000
SOFT = 6
VERSION = '1.000'
COPYRIGHT = 'Copyright 2026 the author of And Then. All rights reserved.'


def rnd(v):
    return int(round(v))


class Font:
    def __init__(self, st):
        self.st = st
        self.shape = {}      # name -> path in final position (upright; slanted on output)
        self.adv = {}
        self.comp = {}       # name -> [(part, dx, dy)]
        self.cmap = {}
        self.anchor = {}     # base -> {'top': (x, y), 'bottom': (x, y)}
        self.marks = {}
        self.lsb_shift = {}

    # ---- spacing
    def space(self, n, path, zone, sb, sbr=None, deep=spacing.DEEP):
        xl, L, xr, R = spacing.side_scores(path, zone[0], zone[1], deep)
        k = .92
        return xl, sb - L * k, xr, (sb if sbr is None else sbr) - R * k

    def add(self, n, path, l, r, xl, xr, code=None):
        self.lsb_shift[n] = l - xl
        self.shape[n] = geom.shift(path, l - xl)
        self.adv[n] = xr - xl + l + r
        if code:
            self.cmap[code] = n

    def compose(self, n, parts, adv, code=None):
        self.comp[n] = parts
        self.adv[n] = adv
        if code:
            self.cmap[code] = n


def uname(ch):
    return UV2AGL.get(ord(ch)) or 'uni%04X' % ord(ch)


TWEAK = {   # optical corrections to the measured sidebearings: (left, right)
    'dotlessi': (4, 2), 'l': (4, -6), 'r': (0, -2), 't': (-4, 8), 'f': (-4, 4), 'a': (0, 0), 's': (4, 4), 'e': (0, 2), 'c': (0, -4),
    'v': (4, 4), 'w': (4, 4), 'y': (4, 4), 'x': (6, 2), 'k': (0, 2), 'z': (6, 4), 'dotlessj': (4, 0), 'g': (0, 0), 'q': (0, 0),
    'A': (6, 4), 'V': (6, 6), 'W': (6, 6), 'Y': (4, 4), 'T': (4, 4), 'L': (0, -4), 'J': (4, 0), 'S': (6, 6), 'I': (6, 2), 'X': (6, 2), 'K': (0, 2), 'Q': (0, 0), 'O': (0, 0),
}


def draw_all(st):
    f = Font(st)
    letters = dict(roman.G)
    if st.italic:
        letters.update(italic.G)
    for n, rec in letters.items():
        p = geom.build(rec(st))
        up = n[0].isupper()
        zone = (0, st.cap if up else st.x)
        xl, l, xr, r = f.space(n, p, zone, st.SB if up else st.sb)
        t = TWEAK.get(n, (0, 0)) if not st.italic else italic.TWEAK.get(n, TWEAK.get(n, (0, 0)) if up else (0, 0))
        code = {'dotlessi': 0x131, 'dotlessj': 0x237}.get(n) or ord(n)
        f.add(n, p, l + t[0], r + t[1], xl, xr, code)
        if n == 'q' or n == 'p':
            pass
    exo = dict(extra.X)
    if st.italic:
        exo.update(italic.X)
        HIGH = ('quoteright', 'quotedblright', 'quoteleft', 'quotedblleft', 'quotesingle', 'quotedbl', 'asterisk', 'degree', 'trademark', 'ordfeminine', 'ordmasculine', 'minute', 'second')
    FULLCAP = {'AE', 'OE', 'Oslash', 'Dcroat', 'Eth', 'Hbar', 'Thorn', 'Lslash', 'Tbar', 'Eng', 'uni1E9E', 'uni018F', 'uni2116'}
    LOW = {'ae', 'oe', 'oslash', 'dcroat', 'hbar', 'eth', 'thorn', 'lslash', 'tbar', 'eng', 'germandbls', 'longs', 'florin', 'schwa', 'kgreenlandic'}
    LIKE = {'dcroat': 'd', 'hbar': 'h', 'Hbar': 'H', 'Dcroat': 'D', 'Eth': 'D', 'lslash': 'l', 'Lslash': 'L', 'tbar': 't', 'Tbar': 'T', 'oslash': 'o', 'Oslash': 'O', 'longs': 'f'}
    for n, rec in exo.items():
        p = geom.build(rec(st))
        code = charset.NAMES[n]
        if n in LIKE:            # keeps the width of the letter it is made from
            b = LIKE[n]
            f.shape[n] = geom.shift(p, f.lsb_shift[b])
            f.adv[n] = f.adv[b]
            f.cmap[code] = n
            if n in ('lslash',):
                f.shape[n] = geom.shift(f.shape[n], 14); f.adv[n] += 28
            if n == 'longs':
                f.adv[n] -= 10
            continue
        b = p.bounds
        if n in FULLCAP:
            zone, sb = (0, st.cap), st.SB
        elif n in LOW:
            zone, sb = (0, st.x), st.sb
        else:
            zone, sb = (b[1], b[3]), PUNCT.get(n, 56)
            if st.italic and n in HIGH:        # slanting pushes high marks to the right
                a_, b_ = sb if isinstance(sb, tuple) else (sb, sb)
                sb = (a_ - 26, b_ + 26)
            if isinstance(sb, tuple):
                f.add(n, p, sb[0], sb[1], b[0], b[2], code)
            else:
                f.add(n, p, sb, sb, b[0], b[2], code)
            continue
        xl, l, xr, r = f.space(n, p, zone, sb)
        f.add(n, p, l, r, xl, xr, code)
        if n == 'schwa':
            pass
    return f


PUNCT = {
    'period': 62, 'comma': (58, 62), 'colon': 70, 'semicolon': 70, 'ellipsis': (66, 58), 'periodcentered': 74, 'bullet': 70, 'exclam': 74, 'question': (42, 52),
    'quoteright': (44, 40), 'quoteleft': (40, 44), 'quotedblright': (44, 40), 'quotedblleft': (40, 44), 'quotesinglbase': (44, 44), 'quotedblbase': (44, 44), 'quotesingle': 58, 'quotedbl': 58,
    'hyphen': 44, 'uni2011': 44, 'uni00AD': 44, 'endash': 26, 'emdash': 26, 'horizontalbar': 26, 'underscore': 0,
    'parenleft': (60, 26), 'parenright': (26, 60), 'bracketleft': (76, 28), 'bracketright': (28, 76), 'braceleft': (44, 28), 'braceright': (28, 44), 'slash': 22, 'backslash': 22, 'fraction': -40, 'bar': 86, 'brokenbar': 86,
    'ampersand': (44, 40), 'at': 54, 'dagger': 40, 'daggerdbl': 40, 'asterisk': 34, 'guilsinglleft': (44, 40), 'guilsinglright': (40, 44), 'guillemotleft': (44, 40), 'guillemotright': (40, 44),
    'section': 60, 'paragraph': 50, 'copyright': 50, 'registered': 50, 'trademark': 40, 'ordfeminine': 40, 'ordmasculine': 40, 'degree': 40, 'minute': 40, 'second': 40,
    'arrowleft': 60, 'arrowright': 60, 'arrowup': 60, 'arrowdown': 60,
}


def add_figures(f, st):
    """Lining and old-style, each proportional and tabular, plus small ones for fractions and notes."""
    dflt = st
    tab = 0
    H = extra.FH
    sets = {}
    for i, fn in enumerate(extra.FNAME):
        lin = geom.build(extra.FIG[i](st, H))
        if i in (0, 1, 2):
            osf = geom.build(extra.FIG[i](st, st.x))
        elif i in (6, 8):
            osf = lin
        else:
            osf = geom.shift(lin, 0, -(H - st.x) - 4)
        sets[fn] = (lin, osf)
        for path, suf, zone in ((lin, '', (0, H)), (osf, '.osf', (0, st.x))):
            xl, l, xr, r = f.space(fn, path, zone, st.sb + (16 if st.bold else 9))
            b = path.bounds
            if suf and i in (4, 7, 9, 3, 5):
                xl, l, xr, r = f.space(fn, path, (-(H - st.x) + 0, st.x), st.sb + (16 if st.bold else 9))
            if i == 1:
                l += 14
            f.add(fn + suf, path, l, r, xl, xr, ord('0') + i if not suf else None)
    w = max(f.adv[n] for n in extra.FNAME)
    w = round(w * K / 2) * 2 / K
    for fn in extra.FNAME:
        for suf in ('', '.osf'):
            a = f.adv[fn + suf]
            f.compose(fn + suf + '.tf', [(fn + suf, (w - a) / 2, 0)], w)
    for i, fn in enumerate(extra.FNAME):
        p = extra.small_fig(st, i)
        b = p.bounds
        f.add(fn + '.dnom', p, 34, 34, b[0], b[2])
        a = f.adv[fn + '.dnom']
        f.compose(fn + '.numr', [(fn + '.dnom', 0, H - 378)], a)
        f.compose(fn + '.sups', [(fn + '.dnom', 0, H - 330)], a, {0: 0x2070, 1: 0xB9, 2: 0xB2, 3: 0xB3}.get(i, 0x2070 + i))
        f.compose(fn + '.subs', [(fn + '.dnom', 0, -120)], a, 0x2080 + i)
    for ch, a, b in (('½', 1, 2), ('¼', 1, 4), ('¾', 3, 4), ('⅓', 1, 3), ('⅔', 2, 3), ('⅛', 1, 8), ('⅜', 3, 8), ('⅝', 5, 8), ('⅞', 7, 8), ('⅕', 1, 5), ('⅖', 2, 5), ('⅗', 3, 5), ('⅘', 4, 5), ('⅙', 1, 6), ('⅚', 5, 6)):
        n, d = extra.FNAME[a] + '.numr', extra.FNAME[b] + '.dnom'
        x1 = f.adv[n]
        x2 = x1 + f.adv['fraction']
        f.compose(uname(ch), [(n, 0, 0), ('fraction', x1, 0), (d, x2, 0)], x2 + f.adv[d], ord(ch))


CENTER = {'c': .55, 'C': .55, 'e': .52, 'G': .54, 'E': .50, 'F': .50, 'L': .30, 'r': .56, 't': .42, 'k': .44, 'K': .47, 's': .50, 'S': .51, 'z': .50, 'Z': .50, 'T': .5, 'J': .72, 'y': .56, 'Y': .52,
          'v': .53, 'V': .52, 'w': .52, 'W': .52, 'x': .50, 'X': .50, 'A': .47, 'a': .47, 'R': .44, 'P': .46, 'B': .46, 'D': .46, 'AE': .62, 'ae': .5, 'g': .47, 'q': .47, 'f': .62}
BOTTOM = {'y': .74, 'Y': .52, 'L': .52, 't': .60, 'r': .28, 'R': .50, 'k': .48, 'a': .47, 'h': .5, 'b': .5, 'd': .5, 'f': .34, 'T': .52, 'P': .22, 'F': .22, 'g': .5, 'l': .5}


def anchors(f, st):
    for n in list(f.shape):
        if n in extra.FNAME or '.' in n:
            continue
        cap = n[0].isupper() and not n.startswith('uni')
        if not cap and not (len(n) == 1 or n in ('dotlessi', 'dotlessj', 'ae', 'oslash')):
            continue
        if n in extra.X and n not in ('AE', 'ae', 'oslash', 'Oslash'):
            continue
        p = f.shape[n]
        H = st.cap if cap else st.x
        lo, hi = spacing.profile(p, 0 if n not in ('b', 'd', 'h', 'l', 'k') else 0, H)
        ok = np.isfinite(lo)
        a, b = lo[ok].min(), hi[ok].max()
        q = len(lo)
        mid = slice(int(q * .35), int(q * .65))
        c = (np.nanmin(lo[mid]) + np.nanmax(hi[mid])) / 2
        cen = {**CENTER, **(italic.CENTER if st.italic else {})}
        bot = {**BOTTOM, **(italic.BOTTOM if st.italic else {})}
        x = a + (b - a) * cen[n] if n in cen else c
        y = H
        if n in ('b', 'd', 'h', 'l', 'k'):
            y = st.asc - 8
            if n in 'hbkl':
                x = f.lsb_shift[n] + st.s * .5 + (0 if n == 'l' else 6)
            else:
                x = b - st.toe - st.s * .5
        if n == 't':
            y = st.x + 118
        if n == 'f':
            y = st.asc
        xb = a + (b - a) * bot[n] if n in bot else c
        f.anchor[n] = {'top': (x, y - (8 if cap else 0)), 'bottom': (xb, st.desc + 6 if n in ('g', 'j', 'p', 'q', 'dotlessj') else 0)}


STACK = {'acutecomb': (98, 108), 'gravecomb': (-98, 108), 'hookcomb': (110, 92), 'tildecomb': (0, 146)}
STACKB = {'acutecomb': (6, 118), 'gravecomb': (-6, 118), 'hookcomb': (4, 108), 'tildecomb': (0, 138)}


def add_marks(f, st):
    m = dict(extra.M)
    if st.italic:
        m.update(italic.M)
    for n, rec in m.items():
        p = geom.build(rec(st))
        # marks sit over the letter's own height
        f.shape[n] = geom.shift(p, 0, st.x - 492 if p.bounds[1] > 300 and n != 'caronalt' else 0)
        f.adv[n] = 0
    for u, n in charset.COMB.items():
        if n in f.shape:
            f.cmap[u] = n
    for u, n in charset.SPACING.items():
        b = f.shape[n].bounds
        g = uname(chr(u)) + ('.sp' if n in ('cedilla', 'ogonek') else '')
        if g in f.shape or g in f.comp:
            continue
        f.compose(g, [(n, 40 - b[0], 0)], b[2] - b[0] + 80, u)


def attach(f, st, base, mark):
    """Accents that join the letter become part of its outline."""
    p = f.shape[base]
    b = p.bounds
    cap = base[0].isupper()
    if mark == 'cedilla':
        x = f.anchor[base]['bottom'][0]
        return extra.cedilla(st, x + (4 if base in 'cC' else 0), -6)
    if mark == 'ogonek':
        ys = np.array([26.])
        lo, hi = spacing.edges(p, ys)
        x = float(hi[0])
        if base in ('e', 'o', 'O'):
            x = b[0] + (b[2] - b[0]) * (.66 if base != 'e' else .72)
        elif base in ('U',):
            x = b[0] + (b[2] - b[0]) * .64
        else:
            x -= 44 if base != 'E' else 60
        return extra.ogonek(st, x, 0)
    if mark == 'horn':
        H = st.cap if cap else st.x
        if base in 'oO':
            W = b[2] - b[0]
            return extra.horn(st, b[0] + W * (.86 if cap else .88), H - (84 if cap else 62))
        ys = np.array([H - 30.])
        lo, hi = spacing.edges(p, ys)
        return extra.horn(st, float(hi[0]) + 4, H - 24)


def add_composed(f, st):
    dotted = {'i': 'dotlessi', 'j': 'dotlessj'}
    for ch, b in dotted.items():
        a = f.anchor[b]['top']
        f.compose(ch, [(b, 0, 0), ('dotaccentcomb', a[0], 0)], f.adv[b], ord(ch))
    f.anchor['i'] = f.anchor['dotlessi']
    f.anchor['j'] = f.anchor['dotlessj']
    for ch, (base, *marks) in sorted(charset.composed().items(), key=lambda kv: (len(kv[1]), kv[0])):
        n = uname(ch)
        b0 = base
        g = dotted.get(base, base) if any(m not in charset.BELOW and m not in ('ogonek', 'cedilla') for m in marks) else base
        if base not in f.anchor:
            continue
        anc = f.anchor[base]
        cap = base.isupper()
        join = [m for m in marks if m in ('cedilla', 'ogonek', 'horn')]
        if join:
            jn = uname(unicodedata.normalize('NFC', base + {'cedilla': '\u0327', 'ogonek': '\u0328', 'horn': '\u031b'}[join[0]]))
            if jn not in f.shape:
                src = dotted.get(base, base)
                c = attach(f, st, src, join[0])
                pth = geom.build([f.shape[src], c])
                if base == 'i':     # keep its dot
                    pth = geom.build([pth, geom.shift(f.shape['dotaccentcomb'], anc['top'][0])])
                f.shape[jn] = pth
                f.adv[jn] = f.adv[src] + (16 if join[0] == 'horn' and base in 'oO' else 8 if join[0] == 'horn' else 0)
                f.anchor[jn] = anc
            g = jn
            marks = [m for m in marks if m not in ('cedilla', 'ogonek', 'horn')]
            if not marks:
                f.cmap[ord(ch)] = jn
                continue
        parts = [(g, 0, 0)]
        ups = [m for m in marks if m not in charset.BELOW]
        downs = [m for m in marks if m in charset.BELOW]
        if ups == ['caronalt']:
            r = f.shape[base].bounds[2] - (st.toe + 6 if base in 'dl' else 0)
            gap = {'d': 46, 'l': 46, 't': 40, 'L': 6}[base]
            q = f.shape['caronalt'].bounds
            x = (f.lsb_shift[base] + st.s if base == 'l' else r if base == 'd' else f.lsb_shift[base] + st.s if base == 't' else f.lsb_shift[base] + st.c + 60) + gap - q[0]
            dy = 40 if base == 't' else (st.cap - st.asc if base == 'L' else 0)
            parts.append(('caronalt', x, dy))
            adv = f.adv[base] + {'d': 58, 'l': 62, 't': 22, 'L': 0}[base] + (30 if st.italic and base != 'L' else 0)
            f.compose(n, parts, adv, ord(ch))
            continue
        y = anc['top'][1] - st.x
        if ups:
            parts.append((ups[0], anc['top'][0], y))
        if len(ups) > 1:
            t = (STACKB if ups[0] in ('brevecomb',) else STACK).get(ups[1], (0, 138)) if ups[0] in ('circumflexcomb', 'brevecomb') else (0, 118)
            if ups[0] in ('dieresiscomb', 'dotaccentcomb', 'macroncomb'):
                t = (0, 112)
            if ups[0] == 'ringcomb':
                t = (10, 168)
            if st.bold and ups[1] != 'tildecomb':
                t = (t[0] * 1.12, t[1] + 14)
            parts.append((ups[1], anc['top'][0] + t[0], y + t[1]))
        if downs:
            parts.append((downs[0], anc['bottom'][0], anc['bottom'][1]))
        f.compose(n, parts, f.adv[g], ord(ch))
    # letters made of two letters
    for n, code, a, b in (('ij', 0x133, 'i', 'j'), ('IJ', 0x132, 'I', 'J')):
        f.compose(n, [(a, 0, 0), (b, f.adv[a], 0)], f.adv[a] + f.adv[b], code)
    q = f.adv['periodcentered']
    f.compose('ldot', [('l', 0, 0), ('periodcentered', f.adv['l'] - 40, 0)], f.adv['l'] + q - 60, 0x140)
    f.compose('Ldot', [('L', 0, 0), ('periodcentered', f.adv['L'] * .52, 60)], f.adv['L'], 0x13F)
    f.compose('napostrophe', [('quoteright', 0, 0), ('n', f.adv['quoteright'] - 34, 0)], f.adv['quoteright'] + f.adv['n'] - 34, 0x149)


CASE = {'hyphen': 86, 'uni2011': 86, 'endash': 86, 'emdash': 86, 'guilsinglleft': 90, 'guilsinglright': 90, 'guillemotleft': 90, 'guillemotright': 90, 'parenleft': 34, 'parenright': 34, 'bracketleft': 34, 'bracketright': 34,
        'braceleft': 34, 'braceright': 34, 'at': 76, 'bullet': 90, 'periodcentered': 90, 'exclamdown': 186, 'questiondown': 186}


def add_flipped(f, st):
    for n, src, code in (('exclamdown', 'exclam', 0xA1), ('questiondown', 'question', 0xBF)):
        p = f.shape[src]
        f.shape[n] = geom.transform(p, (-1, 0, 0, -1, f.adv[src], st.x))
        f.adv[n] = f.adv[src]
        f.cmap[code] = n


def make(st, out):
    f = draw_all(st)
    add_flipped(f, st)
    add_figures(f, st)
    add_marks(f, st)
    anchors(f, st)
    add_composed(f, st)
    for n, dy in CASE.items():
        f.compose(n + '.case', [(n, 0, dy)], f.adv[n])

    kern = spacing.kerning(f, st)

    # ---- outlines
    slant = np.tan(np.radians(st.slant))
    glyphs, metrics = {}, {}
    order = ['.notdef', 'space', 'uni00A0', 'uni2009', 'uni200A', 'uni202F', 'uni2002', 'uni2003', 'uni200B', 'uni200D', 'uni200C'] + sorted(f.shape, key=lambda n: (n not in f.cmap.values(), n)) + sorted(f.comp)
    blank = pathops.Path()
    wid = {'space': st.space, 'uni00A0': st.space, 'uni2009': 160, 'uni200A': 80, 'uni202F': 160, 'uni2002': 500, 'uni2003': 1000, 'uni200B': 0, 'uni200C': 0, 'uni200D': 0}
    nd = geom.build([[(60, 0), (440, 0), (440, 672), (60, 672)], geom.cut([(100, 40), (400, 40), (400, 632), (100, 632)])])
    fine = {}
    pivot = st.x * .5 * slant        # keep slanted letters centred on their widths
    for n, p in f.shape.items():
        q = geom.transform(p, (1, 0, slant, 1, -pivot, 0)) if slant else p
        fine[n] = geom.finish(q, SOFT if n not in ('period',) else 0)

    def quad(path):
        pen = TTGlyphPen(None)
        geom.transform(path, (K, 0, 0, K, 0, 0)).draw(Cu2QuPen(pen, max_err=.8))
        return pen.glyph(dropImpliedOnCurves=True)

    for n in order:
        if n == '.notdef':
            glyphs[n], metrics[n] = quad(nd), 500
        elif n in wid:
            glyphs[n], metrics[n] = quad(blank), wid[n]
        elif n in f.shape:
            glyphs[n], metrics[n] = quad(fine[n]), f.adv[n]
        else:
            pen = TTGlyphPen({k: None for k in order})
            for part, dx, dy in flat(f, n):
                pen.addComponent(part, (1, 0, 0, 1, rnd((dx + dy * slant) * K), rnd(dy * K)))
            glyphs[n], metrics[n] = pen.glyph(), f.adv[n]
    for u, n in ((32, 'space'), (0xA0, 'uni00A0'), (0x2009, 'uni2009'), (0x200A, 'uni200A'), (0x202F, 'uni202F'), (0x2002, 'uni2002'), (0x2003, 'uni2003'), (0x200B, 'uni200B'), (0x200C, 'uni200C'), (0x200D, 'uni200D')):
        f.cmap[u] = n
    f.cmap[0x2BC] = 'quoteright'

    fb = FontBuilder(UPM, isTTF=True)
    fb.setupGlyphOrder(order)
    fb.setupCharacterMap(f.cmap)
    fb.setupGlyf(glyphs)
    gs = fb.font['glyf']
    for n in order:
        gs[n].recalcBounds(gs)
    fb.setupHorizontalMetrics({n: (max(0, rnd(metrics[n] * K)), getattr(gs[n], 'xMin', 0) or 0) for n in order})
    asc, desc = 1960, -520
    ymax = max(getattr(gs[n], 'yMax', 0) or 0 for n in order)
    ymin = min(getattr(gs[n], 'yMin', 0) or 0 for n in order)
    fb.setupHorizontalHeader(ascent=asc, descent=desc, lineGap=0, caretSlopeRise=1000 if slant else 1, caretSlopeRun=rnd(slant * 1000))
    sel = (0x20 if st.bold else 0) | (1 if st.italic else 0) | (0x40 if not st.bold and not st.italic else 0) | 0x80
    fb.setupOS2(version=4, sTypoAscender=asc, sTypoDescender=desc, sTypoLineGap=0, usWinAscent=max(asc, ymax), usWinDescent=max(-desc, -ymin), fsSelection=sel,
                usWeightClass=700 if st.bold else 400, usWidthClass=5, sxHeight=rnd(st.x * K), sCapHeight=rnd(st.cap * K), fsType=4, achVendID='ANDT',
                xAvgCharWidth=rnd(np.mean([metrics[n] for n in order if metrics[n] > 0]) * K), yStrikeoutPosition=rnd(st.x * .52 * K), yStrikeoutSize=rnd(st.t * K),
                ySubscriptXSize=1240, ySubscriptYSize=1240, ySubscriptXOffset=0, ySubscriptYOffset=240, ySuperscriptXSize=1240, ySuperscriptYSize=1240, ySuperscriptXOffset=0, ySuperscriptYOffset=600)
    full = 'And Then' if st.name == 'Regular' else 'And Then ' + st.name
    ps = 'AndThen-' + st.name.replace(' ', '')
    fb.setupNameTable(dict(copyright=COPYRIGHT, familyName='And Then', styleName=st.name, uniqueFontIdentifier=VERSION + ';ANDT;' + ps, fullName=full, version='Version ' + VERSION, psName=ps,
                           description='The typeface of And Then, a writing app. Every letter comes in at the top left and leaves at the bottom right.', licenseDescription='Belongs to the owner of And Then. Not for separate distribution.'), mac=False)
    fb.setupPost(italicAngle=-st.slant, underlinePosition=-220, underlineThickness=rnd(st.t * .9 * K), keepGlyphNames=True)
    font = fb.font
    font['head'].fontRevision = 1.0
    font['head'].macStyle = (1 if st.bold else 0) | (2 if st.italic else 0)
    font['head'].created = font['head'].modified = 3881952000       # fixed, so a rebuild gives the same file
    font['head'].flags |= 0b11
    font.recalcTimestamp = False
    gasp = newTable('gasp')
    gasp.version, gasp.gaspRange = 1, {0xFFFF: 0b1111}
    font['gasp'] = gasp
    addOpenTypeFeaturesFromString(font, features.text(f, st, kern, K, slant, pivot))
    path = os.path.join(out, ps + '.ttf')
    font.save(path)
    return '%s  %d glyphs, %d characters, %d kerning pairs' % (path, len(order), len(f.cmap), len(kern))


def flat(f, n, dx=0, dy=0):
    """Composites of composites are written out, so every renderer agrees on them."""
    out = []
    for part, x, y in f.comp[n]:
        if part in f.comp:
            out += flat(f, part, dx + x, dy + y)
        else:
            out.append((part, dx + x, dy + y))
    return out

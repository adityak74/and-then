#!/usr/bin/env python3
"""Checks built fonts: check.py folder. Prints problems; exits 1 if there are any."""
import glob
import os
import sys
import unicodedata

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'src'))
import pathops
import uharfbuzz as hb
from fontTools.pens.areaPen import AreaPen
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.ttLib import TTFont

import charset

PROSE = {
    'French': 'Où étais-tu ? « Là-bas, près du cœur », dit-elle. ÇÉÈÊËÎÏÔÙÛÜŸ œuvre æ', 'German': 'Größe, „Übermut“ und ‚Öl‘ STRAẞE', 'Spanish': '¿Qué? ¡Mañana! ÁÉÍÓÚÑÜ', 'Portuguese': 'Não, avó; coração ÀÃÕ',
    'Italian': 'Perché è così? L’ho già.', 'Polish': 'Zażółć gęślą jaźń ZAŻÓŁĆ GĘŚLĄ JAŹŃ', 'Czech': 'Příliš žluťoučký kůň úpěl ďábelské ódy ĚŠČŘŽÝÁÍÉŮŇŤĎ', 'Slovak': 'Ľalia, vŕba, ĺ ô ä', 'Hungarian': 'Árvíztűrő tükörfúrógép ŐŰ',
    'Romanian': 'Știți că țara însăși ĂÂÎȘȚ', 'Croatian': 'Đak džep ljubav njuška ČĆŽŠĐ', 'Turkish': 'İstanbul’da ılık ığdır ŞĞÇÖÜ', 'Latvian': 'Ģimene ķēve ļoti ņem ŗ ĀĒĪŪČŠŽ', 'Lithuanian': 'Ąžuolas ęėįųū', 'Estonian': 'Jäääär õhtu šž',
    'Icelandic': 'Þórður ætíð ýmis ÐÞÆÖ', 'Danish': 'Blåbærgrød Ø Å', 'Maltese': 'Ħġieġ ċavetta żgħir', 'Welsh': 'ŵ ŷ Ŵ Ŷ', 'Catalan': 'col·lecció ŀl', 'Esperanto': 'Ĉu ĝi ĥoro ĵaŭdo ŝi ŭ', 'Sami': 'Ŋŋ Ŧŧ',
    'Vietnamese': 'Đường về nhà, những người bạn đã đợi từ trước. Ấy thế mà ẰẲẴẶ ẾỀỂỄỆ ỐỒỔỖỘ ỚỜỞỠỢ ỨỪỬỮỰ ỲỴỶỸ ệ ộ ự',
    'Signs': '“‘’”„‚«»‹›–—…·•†‡§¶©®™°%‰&@#€$£¥₹₺₽₫₩¢¤ƒ½¼¾¹²³ªº×÷±−≠≤≥≈∞←→↑↓′″⁂№',
}
bad = []


def check(path):
    say = lambda *a: bad.append((os.path.basename(path),) + a)
    f = TTFont(path)
    for t in ('GDEF', 'GPOS', 'GSUB', 'OS/2', 'cmap', 'gasp', 'glyf', 'head', 'hhea', 'hmtx', 'loca', 'maxp', 'name', 'post'):
        if t not in f:
            say('no table', t)
    n = {i: f['name'].getDebugName(i) for i in (0, 1, 2, 4, 6)}
    if n[1] != 'And Then' or not n[6].startswith('AndThen-'):
        say('names', n)
    if '@' in ' '.join(filter(None, (r.toUnicode() for r in f['name'].names))):
        say('an address in the names')
    gs, glyf = f.getGlyphSet(), f['glyf']
    head = f['head']
    pts = 0
    for g in f.getGlyphOrder():
        G = glyf[g]
        if G.numberOfContours > 0:
            pts += len(G.coordinates)
            loops = []
            pen = DecomposingRecordingPen(gs)
            gs[g].draw(pen)
            cur = []
            for op, a in pen.value:
                cur.append((op, a))
                if op == 'closePath':
                    loops.append(cur); cur = []
            tot = 0
            for l in loops:
                a = AreaPen()
                for op, x in l:
                    getattr(a, op)(*x)
                tot += a.value
            if tot >= 0:
                say(g, 'outer contour runs the wrong way')
            p = pathops.Path()
            gs[g].draw(p.getPen(glyphSet=gs))
            q = pathops.Path(p)
            q.simplify(fix_winding=True)
            A = abs(tot)
            B = AreaPen(); q.draw(B)
            if abs(A - abs(B.value)) > max(60, A * .002) or len(list(q.contours)) != len(loops):
                say(g, 'overlaps itself', A, abs(B.value), len(loops), len(list(q.contours)))
            # points at the extremes
            b, c = p.bounds, p.controlPointBounds
            if max(abs(x - y) for x, y in zip(b, c)) > 9:
                say(g, 'curve reaches past its points', [round(x - y) for x, y in zip(b, c)])
        if G.numberOfContours:
            if G.xMin < head.xMin or G.yMax > f['OS/2'].usWinAscent or -G.yMin > f['OS/2'].usWinDescent:
                say(g, 'outside the bounds')
    face = hb.Face(open(path, 'rb').read()); font = hb.Font(face)
    def shape(t, **k):
        b = hb.Buffer(); b.add_str(t); b.guess_segment_properties(); hb.shape(font, b, k)
        return b
    for lang, t in PROSE.items():
        for form in ('NFC', 'NFD'):
            b = shape(unicodedata.normalize(form, t))
            if any(i.codepoint == 0 for i in b.glyph_infos):
                say(lang, form, 'missing glyph', [t[i.cluster:i.cluster + 1] for i in b.glyph_infos if i.codepoint == 0])
    for ch in f.getBestCmap():
        if any(i.codepoint == 0 for i in shape(chr(ch)).glyph_infos):
            say('U+%04X' % ch)
    # decomposed text must look the same as composed text
    w = lambda t: sum(p.x_advance for p in shape(t).glyph_positions)
    for ch in charset.composed():
        d = unicodedata.normalize('NFD', ch)
        if ord(ch) in f.getBestCmap() and w(ch) != w(d) and ch not in 'ďľťĽ':
            say('NFD width', ch, w(ch), w(d))
    a = shape('AVATAR To'); 
    if w('AV') >= w('A') + w('V'):
        say('no kerning')
    print('%-24s %d glyphs, %d characters, %d points, %d KB' % (os.path.basename(path), len(f.getGlyphOrder()), len(f.getBestCmap()), pts, os.path.getsize(path) // 1024))


for p in sorted(glob.glob(os.path.join(sys.argv[1], 'AndThen-*.ttf'))):
    check(p)
for b in bad[:60]:
    print('PROBLEM', *b)
print(len(bad), 'problems')
sys.exit(bool(bad))

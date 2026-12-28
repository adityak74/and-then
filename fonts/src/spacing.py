"""Optical spacing: every side of every letter is measured, not guessed.

For a side, look inward from its outermost point along many heights and average how deep the white
goes (never counting more than DEEP). A straight stem scores about 0, a round about 30, a diagonal 60.
Sidebearing = the style's stem sidebearing minus that score. Kerning uses the same measure on pairs.
"""
import numpy as np

STEP = 12
DEEP = 112


def flatten(path, n=14):
    polys, cur = [], []
    ts = np.linspace(0, 1, n + 1)[1:]
    for op, pts in path.segments:
        if op == 'moveTo':
            cur = [pts[0]]
        elif op == 'lineTo':
            cur.append(pts[0])
        elif op == 'curveTo':
            p0 = cur[-1]
            p1, p2, p3 = pts
            for t in ts:
                m = 1 - t
                cur.append((m**3 * p0[0] + 3 * m * m * t * p1[0] + 3 * m * t * t * p2[0] + t**3 * p3[0],
                            m**3 * p0[1] + 3 * m * m * t * p1[1] + 3 * m * t * t * p2[1] + t**3 * p3[1]))
        elif op == 'qCurveTo':
            p0 = cur[-1]
            p1, p2 = pts
            for t in ts:
                m = 1 - t
                cur.append((m * m * p0[0] + 2 * m * t * p1[0] + t * t * p2[0], m * m * p0[1] + 2 * m * t * p1[1] + t * t * p2[1]))
        else:
            if len(cur) > 2:
                polys.append(np.array(cur))
            cur = []
    return polys


def edges(path, ys):
    """Leftmost and rightmost ink at each height (nan where there is none)."""
    lo = np.full(len(ys), np.inf)
    hi = np.full(len(ys), -np.inf)
    for P in flatten(path):
        Q = np.roll(P, -1, axis=0)
        for (x0, y0), (x1, y1) in zip(P, Q):
            if y0 == y1:
                continue
            a, b = min(y0, y1), max(y0, y1)
            i = np.where((ys >= a) & (ys < b))[0]
            if len(i):
                x = x0 + (ys[i] - y0) * (x1 - x0) / (y1 - y0)
                lo[i] = np.minimum(lo[i], x)
                hi[i] = np.maximum(hi[i], x)
    return lo, hi


def profile(path, y0, y1):
    ys = np.arange(y0 + STEP / 2, y1, STEP)
    return edges(path, ys)


def side_scores(path, y0, y1, deep=DEEP):
    """(xmin, left score, xmax, right score) inside a height zone."""
    lo, hi = profile(path, y0, y1)
    ok = np.isfinite(lo)
    if not ok.any():
        return None
    xl, xr = lo[ok].min(), hi[ok].max()
    L = np.where(ok, np.minimum(lo - xl, deep), deep)
    R = np.where(ok, np.minimum(xr - hi, deep), deep)
    # the eye averages, but dents near the closest point matter less than wide openings
    return xl, float(L.mean()), xr, float(R.mean())


# ---- kerning -----------------------------------------------------------------------------------

SLOPE = .85      # how fast an overhang stops mattering above or below it
ROOM = 230

FIRST = {   # groups by the shape of the right side
    'A': 'A', 'B': 'B', 'C': 'C', 'D': 'D O Q Dcroat Eth Oslash', 'E': 'E AE OE', 'F': 'F', 'G': 'G', 'H': 'H I M N', 'J': 'J U', 'K': 'K', 'L': 'L Lslash', 'P': 'P', 'R': 'R', 'S': 'S', 'T': 'T', 'V': 'V', 'W': 'W', 'X': 'X', 'Y': 'Y', 'Z': 'Z',
    'n': 'a h m n u i dotlessi d l q hbar dcroat', 'o': 'b o p oslash', 'c': 'c', 'e': 'e ae oe', 'f': 'f', 'g': 'g', 'k': 'k', 'r': 'r', 's': 's', 't': 't', 'v': 'v', 'w': 'w', 'x': 'x', 'y': 'y', 'z': 'z',
    'period': 'period comma ellipsis quotesinglbase quotedblbase', 'hyphen': 'hyphen endash emdash uni2011', 'quoteright': 'quoteright quotedblright', 'quoteleft': 'quoteleft quotedblleft', 'quotesingle': 'quotesingle quotedbl',
    'guilsinglleft': 'guilsinglleft guillemotleft', 'guilsinglright': 'guilsinglright guillemotright', 'parenleft': 'parenleft bracketleft',
}
SECOND = {  # groups by the shape of the left side
    'A': 'A AE', 'B': 'B D E F H I K L N P R', 'C': 'C G O Q OE Oslash', 'J': 'J', 'M': 'M', 'S': 'S', 'T': 'T', 'U': 'U', 'V': 'V', 'W': 'W', 'X': 'X', 'Y': 'Y', 'Z': 'Z',
    'a': 'a ae', 'n': 'm n p r i dotlessi', 'b': 'b h k l', 'o': 'c d e o q oe oslash', 'f': 'f', 'g': 'g', 's': 's', 't': 't', 'u': 'u', 'v': 'v', 'w': 'w', 'x': 'x', 'y': 'y', 'z': 'z', 'j': 'j dotlessj',
    'period': 'period comma ellipsis quotesinglbase quotedblbase', 'hyphen': 'hyphen endash emdash uni2011', 'quoteright': 'quoteright quotedblright', 'quoteleft': 'quoteleft quotedblleft', 'quotesingle': 'quotesingle quotedbl',
    'guilsinglleft': 'guilsinglleft guillemotleft', 'guilsinglright': 'guilsinglright guillemotright', 'parenright': 'parenright bracketright', 'colon': 'colon semicolon', 'question': 'question', 'exclam': 'exclam',
}


def _reach(v, sign):
    """Let every row feel the ink of its neighbours, fading with distance."""
    out = v.copy()
    n = len(v)
    idx = np.arange(n)
    for i in range(n):
        d = np.abs(idx - i) * STEP * SLOPE
        out[i] = np.max(v - d) if sign > 0 else np.min(v + d)
    return out


def kerning(f, st):
    y0, y1 = -30, st.asc
    ys = np.arange(y0 + STEP / 2, y1, STEP)

    def paths(n):
        if n in f.shape:
            return [(f.shape[n], 0, 0)]
        r = []
        for part, dx, dy in f.comp[n]:
            r += [(p, dx + a, dy + b) for p, a, b in paths(part)]
        return r

    right, left, top, bot = {}, {}, {}, {}
    for n in set(FIRST) | set(SECOND):
        import geom
        lo = np.full(len(ys), np.inf)
        hi = np.full(len(ys), -np.inf)
        T, B = -1e9, 1e9
        for p, dx, dy in paths(n):
            q = geom.shift(p, dx, dy)
            a, b = edges(q, ys)
            lo, hi = np.minimum(lo, a), np.maximum(hi, b)
            T, B = max(T, q.bounds[3]), min(B, q.bounds[1])
        right[n], left[n], top[n], bot[n] = _reach(hi, 1), _reach(lo, -1), T, B

    def white(a, b, k=0):
        t = min(max(top[a], top[b]), st.cap if max(top[a], top[b]) <= st.cap + 30 else st.asc)
        s = max(min(bot[a], bot[b]), 0)
        if a.islower() and b.islower() and len(a) == len(b) == 1:
            t = st.x          # ascenders and tails do not set the rhythm
        z = (ys >= s) & (ys <= t)
        g = f.adv[a] - right[a][z] + left[b][z] + k
        return np.minimum(np.maximum(g, -40), ROOM).mean(), g.min()

    ref = {True: white('H', 'B')[0], False: white('n', 'n')[0]}
    kern = {}
    for a in FIRST:
        for b in SECOND:
            pa, pb = len(a) > 1, len(b) > 1
            if pa and pb:
                continue
            ca, cb = (b if pa else a).isupper(), (a if pb else b).isupper()
            if not ca and cb and not pa and not pb:
                continue                      # a small letter before a capital: leave it
            want = (ref[ca] + ref[cb]) / 2
            if a == 'hyphen' or b == 'hyphen':
                want -= 8
            now, near = white(a, b)
            lim = -118 if not (a in 'TVWYFPL' or b in 'TVWY') else -135
            k = 0.0
            for _ in range(22):
                w, m = white(a, b, k)
                k += (want - w) * .8
                k = max(lim, min(36, k))
            floor = 66 if not (pa or pb) else 46
            if k < 0 and near + k < floor:
                k = min(0, floor - near)
            strength = .80 if (ca or cb or pa or pb) else .62
            k *= strength
            if not ca and not cb and not pa and not pb:
                k = max(-34, min(14, k))
                if a == 'n' or b in ('n', 'b'):
                    k = 6 if a == 'r' else 0
            if (pa or pb) and k < 0:          # signs stay a step apart from the word they follow
                let, sign = (b, a) if pa else (a, b)
                if 'quote' in sign:
                    k *= .55 if let in 'LA' else .30
                    k = min(0, max(k, (58 if let in 'LA' else 74) - near))
                elif let.isupper():
                    k *= .72
                elif let in 'rfvwy':
                    k *= .55
                else:
                    k = max(k * .4, -14)
            if (pa or pb) and k > 0:
                k = min(k, 22)
            if k > 0 and (ca and cb):
                k = min(k, 14)
            least = (34 if st.bold else 42) - (0 if pa or pb else 0)
            if near + k < least and not pa and not pb:
                k = least - near
            if abs(k) >= 6:
                kern[(a, b)] = int(round(k))
    man = MANUAL_ITALIC if st.italic else MANUAL
    for (a, b), v in man.items():
        kern[(a, b)] = v
    return kern


MANUAL = {('quoteright', 's'): -14, ('f', 'quoteright'): 40, ('f', 'quotesingle'): 40, ('f', 'parenright'): 30, ('f', 'question'): 26, ('f', 'exclam'): 26}
MANUAL_ITALIC = {('f', 'quoteright'): 60, ('f', 'quotesingle'): 60, ('f', 'parenright'): 50, ('f', 'question'): 44, ('f', 'exclam'): 44}

"""Upright lowercase and capitals.

The idea: every letter comes in at the top left and leaves at the bottom right. The first stroke
starts with a small flag cut by the pen; the last stroke stands on a flat heel and lifts a toe
forward. Strokes in between stand plain. So a word is one line being carried on.
"""
import math
from geom import stroke, cut, u

G = {}


def g(*names):
    def deco(f):
        for n in names:
            G[n] = f
        return f
    return deco


# ---- parts -------------------------------------------------------------------------------------

def toe_pts(p, x, y, a=-90, e=None, rise=116):
    """Right side of a foot: down an edge that would land at (x, y) going in direction a, then out."""
    e = p.toe if e is None else e
    ux, uy = u(a)
    d = p.tt + rise
    return [(x - ux * d / -uy, y + d, a), .5 if rise < 130 else .44, (x + e, y + p.tt + 9), (x + e + 4, y + 12), (x - 14, y, 180, None)]


def dflag(p, x, y, x2, y2):
    """Flag at the head of a diagonal whose left edge runs from (x, y) down to (x2, y2)."""
    a = math.degrees(math.atan2(y2 - y, x2 - x))
    k = (x2 - x) / (y2 - y)
    d = 138
    f = p.flag * .9
    return [(x + 30, y), (x - f, y), (x - f, y - p.ft), .5, (x - k * d, y - d, a, None), (x - k * d + 26, y - d + 20)]


def dtoe(p, x, y, x2, y2, e=None):
    """Toe at the foot of a diagonal whose right edge runs from (x, y) down to (x2, y2)."""
    a = math.degrees(math.atan2(y2 - y, x2 - x))
    t = toe_pts(p, x2, y2, a, e, 158)
    return [(t[0][0], t[0][1], None, a)] + t[1:] + [(x2 - 50, y2), (t[0][0] - 40, t[0][1])]


def stem(p, x, y0, y1, head='flag', foot='plain', w=None, toe=None, flag=None):
    """A vertical stroke whose left edge is at x."""
    w = w or p.s
    e = p.toe if toe is None else toe
    fg = p.flag if flag is None else flag
    fl = p.fl
    k = math.tan(math.radians(p.pen))
    L, R = [], []           # left side going up, right side going down
    if foot == 'plain':
        L += [(x - fl, y0), (x, y0 + 110, 90)]
        R += [(x + w, y0 + 110, -90), (x + w + fl, y0)]
    elif foot == 'toe':
        L += [(x - fl, y0), (x, y0 + 110, 90)]
        R += toe_pts(p, x + w, y0, -90, e) + [(x + w * .5, y0)]
    else:
        L += [(x, y0)]
        R += [(x + w, y0)]
    if head == 'flag':
        d = k * (w + fg)
        L += [(x, y1 - d - 128, 90), .47, (x - fg, y1 - d - 9), (x - fg, y1 - d)]
        R = [(x + w, y1)] + R
    elif head == 'cap':
        L += [(x, y1 - 142, 90), .5, (x - fg, y1 - p.ft), (x - fg, y1)]
        R = [(x + w, y1)] + R
    elif head == 'flat':
        L += [(x, y1 - 110, 90), (x - fl, y1)]
        R = [(x + w + fl, y1), (x + w, y1 - 110, -90)] + R
    else:
        L += [(x, y1)]
        R = [(x + w, y1)] + R
    return L + R


def ring(p, x0, x1, y0, y1, sl=None, sr=None, tt=None, tb=None, tilt=None, full=.575):
    """A bowl closed on itself, heavier at lower left and upper right like a pen held at an angle."""
    sl = sl or p.s * 1.05
    sr = sr or sl
    tt = tt or p.t
    tb = tb or p.t
    h = p.tilt if tilt is None else tilt
    xm, ym = (x0 + x1) / 2, (y0 + y1) / 2
    q = h * .35
    return [
        [(x0, ym - q, 90), full, (xm + q, y1, 0), full, (x1, ym + q, -90), full, (xm - q, y0, 180), full],
        cut([(x0 + sl, ym + h, 90), full, (xm - h, y1 - tt, 0), full, (x1 - sr, ym - h, -90), full,
             (xm + h, y0 + tb, 180), full]),
    ]


def arch(p, x, x2, y, w=None, low=0, foot='plain', t=None, depth=None):
    """From a stem whose right edge is x, over to a stem whose left edge is x2, down to y=low."""
    w = w or p.s
    t = t or p.t
    top = p.x + p.ov
    c = x2 - x
    d = y - depth if depth else y - p.j * 1.25
    st = stem(p, x2, low, top - 172, head='none', foot=foot, w=w)
    return [
        [(x - 26, y - 34), .56, (x + c * .60 + w * .30, top, 0), .60, (x2 + w, top - 178, -90), (x2, top - 178, None, 90),
         .60, (x + c * .53, top - t, 180), .56, (x - 1, d - 26), (x - 26, d - 60)],
        st,
    ]


def bowl_left(p, x0, xs, y0, y1, jt=None, jb=None, s=None, tt=None, tb=None):
    """A bowl opening to the right into a stem whose left edge is xs (d, q, g)."""
    s = s or p.s * 1.04
    tt = tt or p.t
    tb = tb or p.t
    h = p.tilt
    m = 24
    ym = (y0 + y1) / 2
    w = xs - x0
    jt = y1 - 62 if jt is None else jt
    jb = y0 + 86 if jb is None else jb
    return [[(xs + m, jt - 14), .56, (x0 + w * .58, y1, 180), (x0, ym - h * .4, -90), (x0 + w * .52, y0, 0), .56,
             (xs + m, jb + 26), (xs + m, jb + 26 + p.j * 1.5), (xs, jb + p.j * 1.2), .56,
             (x0 + w * .60, y0 + tb, 180), (x0 + s, ym + h * .9, 90), (x0 + w * .60, y1 - tt, 0), .56,
             (xs, jt - p.j * .98), (xs + m, jt - p.j * 1.5)]]


def bowl_right(p, xs, x1, y0, y1, jt=None, jb=None, s=None, tt=None, tb=None):
    """A bowl opening to the left into a stem whose right edge is xs (b, p)."""
    s = s or p.s * 1.04
    tt = tt or p.t
    tb = tb or p.t
    h = p.tilt
    m = 24
    ym = (y0 + y1) / 2
    w = x1 - xs
    jt = y1 - 86 if jt is None else jt
    jb = y0 + 62 if jb is None else jb
    return [[(xs - m, jt - 26), .56, (x1 - w * .52, y1, 0), (x1, ym + h * .4, -90), (x1 - w * .58, y0, 180), .56,
             (xs - m, jb + 14), (xs - m, jb + p.j * 1.5), (xs, jb + p.j * .98), .56,
             (x1 - w * .60, y0 + tb, 0), (x1 - s, ym - h * .9, 90), (x1 - w * .60, y1 - tt, 180), .56,
             (xs, jt - p.j * 1.2), (xs - m, jt - 26 - p.j * 1.5)]]


def wedge(p, xi, xe, y, side, h, t, lean=8):
    """Arm with a wedge at its end: from xi to xe along the edge y. side=-1 hangs down, +1 stands up."""
    d = 1 if xe > xi else -1
    r = max(h * 1.2, 60)
    return [(xi, y), (xe - d * lean * .4, y), (xe + d * lean, y + side * h), (xe + d * (lean - 20), y + side * (h + 5)),
            (xe - d * r, y + side * t, 180 if d > 0 else 0, None), (xi, y + side * t)]


# ---- lowercase ---------------------------------------------------------------------------------

def NC(p):
    return 226 + p.w


@g('n')
def _(p):
    s, c = p.s, NC(p)
    return [stem(p, 0, 0, p.x + 6)] + arch(p, s, s + c, p.x - 74, foot='toe')


@g('h')
def _(p):
    s, c = p.s, NC(p)
    return [stem(p, 0, 0, p.asc)] + arch(p, s, s + c, p.x - 74, foot='toe')


@g('m')
def _(p):
    s, c = p.s, NC(p) - 22
    a = s + c
    return ([stem(p, 0, 0, p.x + 6)] + arch(p, s, a, p.x - 74) + arch(p, a + s, a + s + c, p.x - 74, foot='toe'))


@g('u')
def _(p):
    s, c = p.s, NC(p) - 2
    x2 = s + c
    b = -p.ov
    y = 70
    return [stem(p, 0, 170, p.x + 4, foot='none'), stem(p, x2, 0, p.x + 4, foot='toe'),
            [(0, 176, -90), .60, (c * .42 + s * .66, b, 0), .56, (x2 + 26, y + 34), (x2 + 26, y + 34 + p.j),
             (x2 + 1, y + p.j * 1.25 + 26), .56, (s + c * .48, b + p.t, 180), .60, (s, 176, 90, None)]]


@g('dotlessi')
def _(p):
    return [stem(p, 0, 0, p.x + 6, foot='toe')]


def dot(p, x, y, r):
    return [(x - r, y, 90), (x, y + r, 0), (x + r, y, -90), (x, y - r, 180)]


@g('dotlessj')
def _(p):
    s = p.s
    return [stem(p, 0, -60, p.x + 6, foot='none'),
            [(s, -50), (s, -72, None, -90), .58, (-70, p.desc - 4, 203, None), (-84, p.desc + p.t - 8, None, 23), .58, (0, -66, 90, None), (0, -50)]]


@g('l')
def _(p):
    s = p.s
    return [stem(p, 0, 118, p.asc, foot='none'),
            [(0, 160), (0, 122, None, -90), .6, (s * .92, -p.ov + 2, 0), (s + p.toe + 26, 18), (s + p.toe + 18, 18 + p.tt + 4),
             .56, (s * 1.22 + 10, -p.ov + p.t, 180), .6, (s, 118, 90, None), (s, 160)]]


@g('r')
def _(p):
    s = p.s
    top = p.x + p.ov
    X = s + 142 + p.w + (s - 82) * .35
    y = p.x - 74
    return [stem(p, 0, 0, p.x + 6),
            [(s - 26, y - 34), .56, (X - 42, top, 0), .5, (X + 8, top - 9), (X - 10, top - 8 - s * .80), .5,
             (X - 40, top - 4 - s * .80, 180), .56, (s - 1, y - p.j * 1.25 - 34), (s - 26, y - p.j * 1.25 - 70)]]


@g('o')
def _(p):
    return ring(p, 0, 268 + 2 * p.s + p.w, -p.ov, p.x + p.ov)


@g('d')
def _(p):
    xs = 236 + p.s + p.w
    return bowl_left(p, 0, xs, -p.ov, p.x + p.ov) + [stem(p, xs, 0, p.asc, foot='toe')]


@g('q')
def _(p):
    xs = 236 + p.s + p.w
    return bowl_left(p, 0, xs, -p.ov, p.x + p.ov) + [
        stem(p, xs, p.desc, p.x + 4, head='none', foot='toe', toe=p.toe * .8)]


@g('b')
def _(p):
    s = p.s
    w = 236 + p.w + s
    x1 = s + w
    top, h, m = p.x + p.ov, p.tilt, p.x / 2
    jt = top - 86
    return [stem(p, 0, 60, p.asc, foot='none'),
            [(s - 24, jt - 26), .56, (x1 - w * .52, top, 0), (x1, m + h * .4, -90), (x1 - w * .60, -p.ov, 180), .5,
             (0, 14), (0, 90), (s, 90), (s, 14 + p.j * 1.5), .5,
             (x1 - w * .60, -p.ov + p.t, 0), (x1 - s * 1.04, m - h * .9, 90), (x1 - w * .60, top - p.t, 180), .56,
             (s, jt - p.j * 1.2), (s - 24, jt - 26 - p.j * 1.5)]]


@g('p')
def _(p):
    s = p.s
    return [stem(p, 0, p.desc, p.x + 6)] + bowl_right(p, s, s * 2 + 236 + p.w, -p.ov, p.x + p.ov)


def lower_toe(p, W, y=66, t=None):
    """Where c, e and t leave: point on the outer edge and the cut."""
    return W, y


@g('c')
def _(p):
    s, t = p.s * 1.05, p.t
    W = 366 + (p.s - 82) * 1.2 + p.w
    top, b, ym, h = p.x + p.ov, -p.ov, p.x / 2, p.tilt
    return [[(W - 16, top - 40), .56, (W * .60, top, 180), (0, ym - h * .4, -90), (W * .57, b, 0), .56,
             (W + 6, 62), (W - 13, 62 + p.tt), .56,
             (W * .63, b + t + 4, 180), (s, ym + h, 90), (W * .60, top - t, 0), .56,
             (W - 36, top - 42 - p.s * .68)]]


@g('e')
def _(p):
    s, t = p.s * 1.05, p.t
    W = 402 + (p.s - 82) * 1.3 + p.w
    top, b, ym, h = p.x + p.ov, -p.ov, p.x / 2, p.tilt
    yb = p.x * .495
    bt = t * .84
    return [[(W - 1, yb), (W, yb + 14, 90), .575, (W * .525, top, 180), (0, ym - h * .4, -90), (W * .55, b, 0), .56,
             (W + 1, 72), (W - 17, 72 + p.tt), .56,
             (W * .61, b + t + 5, 180), (s, ym - h * .2, 90), (s + 1, yb)],
            cut([(s + 2, yb + bt, None, 90), .575, (W * .505, top - t * .94, 0), .575, (W - s * .99, yb + bt, -90, None)])]


@g('a')
def _(p):
    s, t = p.s, p.t
    xs = 288 + p.w + (s - 82) * .8
    top = p.x + p.ov
    b = -p.ov
    bh = p.x * .585
    return [
        [(38, top - 44 - s * .66), .56, (xs * .56, top - t, 0), .6, (xs, top - 172, -90),
         (xs + s, top - 172, None, 90), .6, (xs * .66, top, 180), .56, (20, top - 44)],
        stem(p, xs, 0, top - 168, head='none', foot='toe'),
        [(xs + 20, bh + 6), (0, 132, -90), .58, (xs * .40, b, 0), .56, (xs + 20, 92), (xs + 20, 92 + p.j * 1.5),
         (xs, 68 + p.j * 1.2), .56, (xs * .49, b + t + 2, 180), .58, (s * 1.02, 140, 90), (xs, bh - p.j * .98), (xs + 20, bh - p.j)],
    ]


@g('s')
def _(p):
    s, t, H = p.s, p.t, p.x
    W = 318 + (p.s - 82) * 1.1 + p.w
    top, b = H + p.ov, -p.ov
    return [[(W - 22, top - 38), .56, (W * .51, top, 180), (0, H * .735, -90), .60, (W - s * 1.0, H * .250, -90), (W * .47, b + t, 180), .56,
             (17, b + 48 + s * .66), (0, b + 48), .56, (W * .48, b, 0), (W, H * .272, 90), .60, (s * .98, H * .752, 90), (W * .52, top - t, 0), .56,
             (W - 38, top - 38 - s * .66)]]


@g('t')
def _(p):
    s, t = p.s, p.t
    top = p.x
    W = s + 146 + p.w
    return [[(0, 132, -90), .6, (s * 1.12 + 8, -p.ov, 0), .56, (W, 28), (W - 10, 28 + p.tt), .56, (s * 1.42 + 16, -p.ov + t, 180), .6, (s, 136, 90, None), (s, top + 128), (s - 12, top + 128),
             .5, (-62, top - 12, 186, None), (-62, top - t + 2), (0, top - t + 2)],
            [(s - 6, top - t + 2), (W - 14, top - t + 2), (W - 2, top), (s - 6, top)]]


@g('f')
def _(p):
    s, t = p.s, p.t
    top = p.asc + 8
    W = s + 146 + p.w
    return [stem(p, 0, 0, top - 176, head='none'),
            [(0, top - 178, 90), .6, (W - 40, top, 0), .5, (W + 8, top - 10), (W - 12, top - 8 - s * .76), .5,
             (W - 46, top - t - 4, 180), .6, (s, top - 186, -90, None)],
            [(-58, p.x - t + 2), (W - 32, p.x - t + 2), (W - 20, p.x), (-58, p.x)]]


@g('g')
def _(p):
    s, t = p.s, p.t
    xs = 236 + s + p.w
    d = p.desc
    return bowl_left(p, 0, xs, 16, p.x + p.ov, jb=96) + [
        stem(p, xs, -40, p.x + 4, head='none', foot='none'),
        [(xs + s, -34, -90), .60, (xs * .46, d, 180), .56, (4, d + 46), (24, d + 46 + s * .66), .56,
         (xs * .50, d + t, 0), .60, (xs, -34, 90, None)]]


@g('k')
def _(p):
    s, t = p.s, p.t
    y = p.x * .43
    X = s + 262 + (s - 82) * .5 + p.w
    a = s + 58
    w = s * 1.08
    return [stem(p, 0, 0, p.asc),
            [(s - 10, y - t * .35), (s - 10, y + t * .62), (X - 84, p.x), (X - 8, p.x), (a + 22, y + 12)],
            [(a, y + 44), (a + 50, y + 106), (X, 0), (X - w, 0)], dtoe(p, a + 50, y + 106, X, 0)]


def diag(xa, ya, xb, yb, w, wb=None):
    """Straight stroke between two heights; w is measured along the horizontal."""
    wb = wb or w
    return [(xa, ya), (xa + w, ya), (xb + wb, yb), (xb, yb)]


@g('v')
def _(p):
    s = p.s
    w1, w2 = s * 1.09, p.t * 1.16
    H, W = p.x, 424 + (s - 82) * 1.35 + p.w
    m = W * .545
    v = w1 * .46
    return [[(0, H), (w1, H), (m + 6, 104), (W - w2, H), (W, H), (m + v * .62, 0), (m - v * .72, 0)], dflag(p, 0, H, m - v * .72, 0)]


@g('w')
def _(p):
    s = p.s
    w1, w2 = s * 1.04, p.t * 1.14
    H, W = p.x, 660 + (s - 82) * 2.3 + p.w * 2
    a, c, b = W * .325, W * .535, W * .755
    v = w1 * .46
    return [[(0, H), (w1, H), (a + 4, 112), (c - w2 * .5, H - 6), (c + w1 * .62, H - 6), (b + 4, 112), (W - w2, H), (W, H), (b + v * .6, 0), (b - v * .74, 0),
             (c, 372), (a + v * .6, 0), (a - v * .74, 0)], dflag(p, 0, H, a - v * .74, 0)]


@g('x')
def _(p):
    s = p.s
    w1, w2 = s * 1.12, p.t * 1.22
    H, W = p.x, 404 + (s - 82) * 1.35 + p.w
    return [[(4, H), (4 + w1, H), (W, 0), (W - w1, 0)], [(0, 0), (w2 + 4, 0), (W - 8, H), (W - w2 - 12, H)],
            dflag(p, 4, H, W - w1, 0), dtoe(p, 4 + w1, H, W, 0)]


@g('y')
def _(p):
    s = p.s
    w1, w2 = s * 1.09, p.t * 1.18
    H, W = p.x, 424 + (s - 82) * 1.35 + p.w
    m = W * .545
    d = p.desc
    # right edge of the thin stroke, carried down into the tail
    a = math.degrees(math.atan2(H + 60, W - (m - 2)))
    r = lambda y: W - (H - y) / math.tan(math.radians(a))
    return [[(0, H), (w1, H), (r(66) - 6, 66), (r(2) - w2, 2)],
            [(r(80) - w2, 80), (W - w2, H), (W, H), (r(-60), -60, a + 180), .58, (m - 148, d - 4), (m - 160, d + p.t + 4), .58, (r(-46) - w2, -46, a, None)],
            dflag(p, 0, H, r(2) - w2, 2)]


@g('z')
def _(p):
    s, t = p.s, p.t * .96
    H, W = p.x, 376 + (s - 82) * 1.0 + p.w
    d = s * 1.18
    return [wedge(p, W - 100, 8, H, -1, 92, t, 6), wedge(p, 100, W, 0, 1, 92, t),
            [(W - 104, H), (W - 6, H), (W - 6, H - t * .8), (d, t), (104, t), (104, 0), (0, 0), (0, t * .8), (W - 6 - d, H - t), (W - 104, H - t)]]


# ---- capitals ----------------------------------------------------------------------------------

def cstem(p, x, y0=0, y1=None, head='cap', foot='plain', w=None, **k):
    return stem(p, x, y0, p.cap if y1 is None else y1, head, foot, w or p.c, **k)


def arm(x0, x1, y0, y1, slope=10, up=True):
    """Horizontal arm, y0 under y1, cut by the pen at its right end."""
    return [(x0, y0), (x1 - (slope if up else 0), y0), (x1 + (0 if up else -slope), y1), (x0, y1)]


@g('I')
def _(p):
    return [cstem(p, 0, foot='toe', toe=p.toe * .85)]


@g('H')
def _(p):
    c, W = p.c, 366 + p.w
    y = p.cap * .505
    return [cstem(p, 0), cstem(p, c + W, head='flat', foot='toe'), [(c - 9, y), (c + W + 9, y), (c + W + 9, y + p.ct), (c - 9, y + p.ct)]]


@g('L')
def _(p):
    c, W = p.c, 424 + (p.c - 90) * .7
    return [cstem(p, 0, foot='none'), wedge(p, 0, W, 0, 1, 130, p.ct)]


@g('E')
def _(p):
    c, W, H = p.c, 430 + (p.c - 90) * .8, p.cap
    y = H * .515
    return [cstem(p, 0, foot='none'), wedge(p, 0, W, 0, 1, 124, p.ct), wedge(p, 0, W - 18, H, -1, 112, p.ct, 5), arm(c - 9, W - 62, y, y + p.ct, 9)]


@g('F')
def _(p):
    c, W, H = p.c, 414 + (p.c - 90) * .8, p.cap
    y = H * .475
    return [cstem(p, 0), wedge(p, 0, W, H, -1, 118, p.ct, 5), arm(c - 9, W - 66, y, y + p.ct, 9)]


@g('T')
def _(p):
    c, W, H = p.c, 556 + (p.c - 90) * .8, p.cap
    x = (W - c) / 2
    return [cstem(p, x, y1=H - 10, head='none', foot='toe'), wedge(p, W / 2, 0, H, -1, 112, p.ct, 4), wedge(p, W / 2, W, H, -1, 104, p.ct, 4)]


@g('O')
def _(p):
    c = p.c * 1.05
    W = 500 + 2 * c * .98
    return ring(p, 0, W, -p.ov - 1, p.cap + p.ov + 1, c, c, p.ct, p.ct, tilt=p.tilt * 1.7, full=.565)


@g('Q')
def _(p):
    c = p.c * 1.05
    W = 500 + 2 * c * .98
    return G['O'](p) + [stroke((W * .47, 64, -50, c * .42), .55, (W * .76, -78, -24, c * .74), .55, (W + 52, -104, 6, p.ct * .70, 78))]


@g('C')
def _(p):
    c, t = p.c * 1.05, p.ct
    W = 552 + (p.c - 90) * 1.0
    top, b, ym, h = p.cap + p.ov, -p.ov, p.cap / 2, p.tilt * 1.6
    return [[(W - 8, top - 60), .56, (W * .59, top, 180), (0, ym - h * .4, -90), (W * .57, b, 0), .56,
             (W + 14, 88), (W - 8, 88 + p.tt + 4), .56,
             (W * .62, b + t + 4, 180), (c, ym + h, 90), (W * .59, top - t, 0), .56, (W - 30, top - 62 - p.c * .76)]]


@g('G')
def _(p):
    c, t = p.c * 1.05, p.ct
    W = 590 + (p.c - 90) * 1.0
    top, b, ym, h = p.cap + p.ov, -p.ov, p.cap / 2, p.tilt * 1.6
    xs = W - p.c * .94
    y = p.cap * .46
    return [[(W - 28, top - 60), .56, (W * .565, top, 180), (0, ym - h * .4, -90), (W * .55, b, 0), .60,
             (W, 84), (W, y - 40), (xs, y - 40), (xs, 104), .56,
             (W * .59, b + t, 180), (c, ym + h, 90), (W * .565, top - t, 0), .56, (W - 50, top - 62 - p.c * .76)],
            [(xs - 96, y), (xs - 88, y - t), (W, y - t), (W, y)]]


@g('D')
def _(p):
    c, t = p.c, p.ct
    W = 600 + (p.c - 90) * 1.1
    H = p.cap
    h = p.tilt * 1.4
    return [cstem(p, 0, foot='none'),
            [(0, 0), (W * .40, 0, None, 0), .575, (W, H / 2 + h * .3, 90), .575, (W * .40, H, 180, None), (0, H)],
            cut([(c, t), (W * .40, t, None, 0), .575, (W - c * 1.05, H / 2 - h * .7, 90), .575, (W * .38, H - t, 180, None), (c, H - t)])]


@g('B')
def _(p):
    c, t = p.c, p.ct
    W = 474 + (p.c - 90) * 1.15
    H = p.cap
    y = H * .515
    w1 = W - 36
    return [cstem(p, 0, foot='none'),
            [(0, y - 12), (W * .44, y - 12, None, 0), .575, (w1, y + (H - y) * .52, 90), .575, (W * .44, H, 180, None), (0, H)],
            [(0, 0), (W * .46, 0, None, 0), .575, (W, y * .50, 90), .575, (W * .46, y + t * .5, 180, None), (0, y + t * .5)],
            cut([(c, y + t * .5), (W * .44, y + t * .5, None, 0), .575, (w1 - c * .99, y + (H - y) * .5, 90), .575, (W * .42, H - t, 180, None), (c, H - t)]),
            cut([(c, t), (W * .46, t, None, 0), .575, (W - c * 1.04, y * .48, 90), .575, (W * .44, y - t * .42, 180, None), (c, y - t * .42)])]


@g('P')
def _(p):
    c, t = p.c, p.ct
    W = 462 + (p.c - 90) * 1.15
    H = p.cap
    y = H * .40
    return [cstem(p, 0),
            [(c - 20, y), (W * .46, y, None, 0), .575, (W, y + (H - y) * .51, 90), .575, (W * .46, H, 180, None), (c - 20, H)],
            cut([(c, y + t), (W * .46, y + t, None, 0), .575, (W - c * 1.03, y + (H - y) * .49, 90), .575, (W * .44, H - t, 180, None), (c, H - t)])]


@g('R')
def _(p):
    c, t = p.c, p.ct
    W = 456 + (p.c - 90) * 1.15
    H = p.cap
    y = H * .425
    X = W + 34
    return [cstem(p, 0),
            [(c - 20, y), (W * .46, y, None, 0), .575, (W, y + (H - y) * .51, 90), .575, (W * .46, H, 180, None), (c - 20, H)],
            cut([(c, y + t), (W * .46, y + t, None, 0), .575, (W - c * 1.03, y + (H - y) * .49, 90), .575, (W * .44, H - t, 180, None), (c, H - t)]),
            [(W * .38, y + 20), (W * .38 + c * 1.12, y + 30), (X, 0), (X - c * 1.16, 0)], dtoe(p, W * .38 + c * 1.12, y + 30, X, 0)]


@g('K')
def _(p):
    c, t = p.c, p.ct
    H = p.cap
    X = 530 + (p.c - 90) * 1.0
    y = H * .40
    a = c + 72
    return [cstem(p, 0),
            [(c - 10, y - t * .35), (c - 10, y + t * .8), (X - 112, H), (X - 18, H), (a + 24, y + 12)],
            [(a, y + 54), (a + 62, y + 132), (X, 0), (X - c * 1.18, 0)], dtoe(p, a + 62, y + 132, X, 0)]


@g('A')
def _(p):
    c, H = p.c, p.cap
    W = 600 + (c - 90) * 1.3
    w1, w2 = c * 1.09, p.ct * 1.16
    m = W * .47
    yb = H * .275
    ap = w1 * .42
    return [[(0, 0), (w2, 0), (m + 2, H - 128), (W - w1, 0), (W, 0), (m + ap, H), (m - ap * .75, H)],
            [(w2 * .5 + 90, yb), (W - w1 - 50, yb), (W - w1 - 70, yb + p.ct * .92), (w2 * .5 + 110, yb + p.ct * .92)],
            dtoe(p, m + ap, H, W, 0)]


@g('V')
def _(p):
    c, H = p.c, p.cap
    W = 586 + (c - 90) * 1.3
    w1, w2 = c * 1.09, p.ct * 1.16
    m = W * .535
    ap = w1 * .36
    return [[(0, H), (w1, H), (m + 4, 132), (W - w2, H), (W, H), (m + ap * .8, 0), (m - ap, 0)], dflag(p, 0, H, m - ap, 0)]


@g('W')
def _(p):
    c, H = p.c, p.cap
    W = 868 + (c - 90) * 2.2
    w1, w2 = c * 1.04, p.ct * 1.14
    a, k, b = W * .305, W * .53, W * .755
    ap = w1 * .36
    return [[(0, H), (w1, H), (a + 4, 142), (k - w2 * .5, H - 6), (k + w1 * .60, H - 6), (b + 4, 142), (W - w2, H), (W, H), (b + ap * .8, 0), (b - ap, 0),
             (k, 505), (a + ap * .8, 0), (a - ap, 0)], dflag(p, 0, H, a - ap, 0)]


@g('X')
def _(p):
    c, H = p.c, p.cap
    W = 552 + (c - 90) * 1.3
    w1, w2 = c * 1.13, p.ct * 1.22
    return [[(8, H), (8 + w1, H), (W, 0), (W - w1, 0)], dtoe(p, 8 + w1, H, W, 0), dflag(p, 8, H, W - w1, 0), [(0, 0), (w2 + 2, 0), (W - 14, H), (W - 16 - w2, H)]]


@g('Y')
def _(p):
    c, H = p.c, p.cap
    W = 560 + (c - 90) * 1.3
    w1, w2 = c * 1.10, p.ct * 1.18
    x = W * .51 - c / 2
    y = H * .44
    return [cstem(p, x, y1=y - 10, head='none', foot='toe', toe=p.toe * .85),
            [(0, H), (w1, H), (x + c * .62, y + 34), (W - w2, H), (W, H), (x + c, y - 14), (x + c, y - 60), (x, y - 60), (x, y - 14)], dflag(p, 0, H, x, y - 14)]


@g('Z')
def _(p):
    c, t, H = p.c, p.ct, p.cap
    W = 520 + (c - 90) * .9
    d = c * 1.22
    return [wedge(p, W - 120, 18, H, -1, 112, t, 5), wedge(p, 120, W, 0, 1, 124, t),
            [(W - 124, H), (W - 8, H), (W - 8, H - t * .8), (d, t), (124, t), (124, 0), (0, 0), (0, t * .8), (W - 8 - d, H - t), (W - 124, H - t)]]


@g('N')
def _(p):
    c, H = p.c, p.cap
    n = p.ct * 1.18
    W = 590 + (c - 90) * 1.1
    return [stem(p, 0, 0, H - 20, 'none', 'plain', n),
            [(0, H), (c * .86, H), (W - n * .4, 120), (W, 120), (W, 0), (W - c * .84, 0), (10, H - 100)],
            stem(p, W - n, 0, H, 'flat', 'none', n), [(0, H), (-p.flag, H), (-p.flag, H - p.ft), .5, (0, H - 142, -90, None), (40, H - 142), (40, H)]]


@g('M')
def _(p):
    c, H = p.c, p.cap
    n = p.ct * 1.16
    W = 730 + (c - 90) * 1.9
    k = W * .475
    return [[(20, 0), (20 + n, 0), (48 + n, H - 60), (60, H), (30, H - 40)],
            [(34, H), (34 + c * .86, H), (k + 9, 158), (W - 34 - c * .72, H), (W - 34, H), (W - 50, H - 180), (k + c * .26, 34), (k - c * .30, 34), (44, H - 100)],
            [(W - 34 - c * .72, H), (W - 34, H), (W, 0), (W - c * .92, 0)], dtoe(p, W - 34, H, W, 0), dflag(p, 34, H, 20, 0)]


@g('U')
def _(p):
    c, H, t = p.c, p.cap, p.ct
    W = 548 + (c - 90) * 1.3
    n = c * .80
    return [stem(p, 0, 230, H, 'cap', 'none', c), stem(p, W - n, 230, H, 'flat', 'none', n),
            [(0, 232, -90), .60, (W * .5, -p.ov, 0), .60, (W, 232, 90, None), (W - n, 232, None, -90), .60, (W * .52, -p.ov + t, 180), .60, (c, 232, 90, None)]]


@g('J')
def _(p):
    c, H, t = p.c, p.cap, p.ct
    return [cstem(p, 96, y0=40, foot='none'), [(96 + c, 60), (96 + c, 28, None, -90), .58, (-28, -152, 201, None), (-44, -152 + t * .92, None, 21), .58, (96, 36, 90, None), (96, 60)]]


@g('S')
def _(p):
    s, t, H = p.c, p.ct, p.cap
    W = 436 + (p.c - 90) * 1.1
    top, b = H + p.ov, -p.ov
    return [[(W - 26, top - 54), .56, (W * .51, top, 180), (0, H * .735, -90), .60, (W - s * 1.0, H * .250, -90), (W * .47, b + t, 180), .56,
             (22, b + 64 + s * .66), (0, b + 64), .56, (W * .48, b, 0), (W, H * .272, 90), .60, (s * .98, H * .752, 90), (W * .52, top - t, 0), .56,
             (W - 46, top - 54 - s * .66)]]

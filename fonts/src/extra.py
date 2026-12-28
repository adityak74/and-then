"""Letters beyond a-z: ligated and barred letters, figures, punctuation, symbols, accents."""
import math
from geom import stroke, cut, build, transform, shift
import roman
from roman import G as L, stem, cstem, ring, wedge, arm, arch, bowl_left, bowl_right, dtoe, dflag, NC

X = {}      # name -> recipe
M = {}      # accents, drawn over x = 0


def g(*names):
    def deco(f):
        for n in names:
            X[n] = f
        return f
    return deco


def m(*names):
    def deco(f):
        for n in names:
            M[n] = f
        return f
    return deco


def bar(x0, x1, y, t, lean=8):
    return [(x0, y), (x1 - lean, y), (x1, y + t), (x0 + lean, y + t)]


# ---- letters -----------------------------------------------------------------------------------

@g('ae')
def _(p):
    s, t = p.s, p.t
    d = 262 + p.w * .5 + (s - 82) * .7
    e = [transform(build([c for c in L['e'](p)]), (1, 0, 0, 1, d, 0))]
    top, b, xs = p.x + p.ov, -p.ov, d + 4
    bh = p.x * .585
    q = p.but(w=p.w)
    return [
        [(38, top - 44 - s * .66), .56, (xs * .54, top - t, 0), .6, (xs, top - 172, -90), (xs, 150), (xs + s, 150), (xs + s, top - 130, None, 90), .6, (xs * .62, top, 180), .56, (20, top - 44)],
        [(xs + 26, bh - 6), (0, 132, -90), .58, (xs * .42, b, 0), .56, (xs + 40, 92), (xs + 40, 150), (xs, 84 + p.j * 1.2), .56, (xs * .49, b + t + 2, 180), .58, (s * 1.02, 140, 90),
         (xs, bh - 12 - p.j * .98), (xs + 26, bh - 12 - p.j)],
    ] + e


@g('oe')
def _(p):
    d = 268 + 2 * p.s + p.w - p.s * 1.02
    return [build(L['o'](p)), shift(build(L['e'](p)), d)]


@g('AE')
def _(p):
    c, H = p.c, p.cap
    d = 330 + (c - 87) * .5
    W = 380 + (c - 87) * .7
    y = H * .515
    w2 = p.ct * 1.16
    yb = H * .275
    return [stem(p, d, 0, H, 'none', 'none', c), wedge(p, d, d + W, 0, 1, 124, p.ct), wedge(p, d - 60, d + W - 18, H, -1, 112, p.ct, 5),
            arm(d + c - 9, d + W - 60, y, y + p.ct, 9),
            [(0, 0), (w2, 0), (d + 8, H - 86), (d + 8, H), (d - w2 * .6, H)], [(w2 * .5 + 76, yb), (d + 9, yb), (d + 9, yb + p.ct * .92), (w2 * .5 + 100, yb + p.ct * .92)]]


@g('OE')
def _(p):
    c, H = p.c, p.cap
    d = 470 + (c - 87) * .6
    W = 366 + (c - 87) * .7
    y = H * .515
    t = p.ct
    h = p.tilt * 1.4
    return [[(d + 40, 0), (d * .74, 0, None, 180), (0, H / 2, 90), (d * .74, H, 0, None), (d + 40, H)],
            cut([(d, t), (d * .76, t, None, 180), (c * 1.05, H / 2 + h * .5, 90), (d * .74, H - t, 0, None), (d, H - t)]),
            stem(p, d, 0, H, 'none', 'none', c), wedge(p, d, d + W, 0, 1, 124, t), wedge(p, d, d + W - 18, H, -1, 112, t, 5), arm(d + c - 9, d + W - 60, y, y + t, 9)]


def slashed(p, base, x0, x1, y0, y1, w):
    a = math.atan2(y1 - y0, x1 - x0)
    k = w / math.sin(a) / 2
    return [build(base), [(x0 - k, y0), (x0 + k, y0), (x1 + k, y1), (x1 - k, y1)]]


@g('oslash')
def _(p):
    W = 268 + 2 * p.s + p.w
    return slashed(p, L['o'](p), 22, W - 22, -62, p.x + 62, p.t * .82)


@g('Oslash')
def _(p):
    W = 500 + 2 * p.c * 1.03
    return slashed(p, L['O'](p), 70, W - 70, -58, p.cap + 58, p.ct * .84)


@g('dcroat')
def _(p):
    xs = 236 + p.s + p.w
    y = p.asc - 142
    return L['d'](p) + [bar(xs - 118, xs + p.s + 62, y, p.t * .86)]


@g('hbar')
def _(p):
    y = p.asc - 142
    return L['h'](p) + [bar(-62, p.s + 122, y, p.t * .86)]


@g('Hbar')
def _(p):
    W = p.c * 2 + 366 + p.w
    y = p.cap * .72
    return L['H'](p) + [bar(-62, W + 62, y, p.ct * .84)]


@g('Eth', 'Dcroat')
def _(p):
    return L['D'](p) + [bar(-66, p.c + 150, p.cap * .475, p.ct * .9)]


@g('eth')
def _(p):
    s, t = p.s, p.t
    W = 268 + 2 * s + p.w
    y = p.x * .93
    q = p.but(x=y)
    return ring(p, 0, W, -p.ov, y, s * 1.05) + [
        [(W, y * .5, 90), .6, (W * .30, p.asc + 8), (W * .22, p.asc - s * .55), .6, (W - s * 1.05, y * .52, -90, None)],
        [(W * .30, p.asc - 152), (W * .86, p.asc - 52), (W * .84, p.asc - 52 + t * .8), (W * .28, p.asc - 152 + t * .8)]]


@g('thorn')
def _(p):
    s = p.s
    return [stem(p, 0, p.desc, p.asc)] + bowl_right(p, s, s * 2 + 236 + p.w, -p.ov, p.x + p.ov)


@g('Thorn')
def _(p):
    c, t, H = p.c, p.ct, p.cap
    W = 466 + (c - 90) * 1.15
    y0, y1 = H * .19, H * .80
    return [cstem(p, 0),
            [(c - 20, y0), (W * .46, y0, None, 0), (W, (y0 + y1) / 2 + 4, 90), (W * .46, y1, 180, None), (c - 20, y1)],
            cut([(c, y0 + t), (W * .46, y0 + t, None, 0), (W - c * 1.03, (y0 + y1) / 2 - 6, 90), (W * .44, y1 - t, 180, None), (c, y1 - t)])]


@g('lslash')
def _(p):
    s = p.s
    y = p.x * .74
    return L['l'](p) + [[(-74, y - 58), (s + 76, y + 34), (s + 72, y + 34 + p.t), (-78, y - 58 + p.t)]]


@g('Lslash')
def _(p):
    c = p.c
    y = p.cap * .50
    return L['L'](p) + [[(-74, y - 76), (c + 158, y + 60), (c + 152, y + 60 + p.ct), (-80, y - 76 + p.ct)]]


@g('tbar')
def _(p):
    return L['t'](p) + [bar(-58, p.s + 116, p.x * .50, p.t * .84)]


@g('Tbar')
def _(p):
    W = 556 + (p.c - 90) * .8
    return L['T'](p) + [bar(W / 2 - 150, W / 2 + 150, p.cap * .43, p.ct * .9)]


@g('eng')
def _(p):
    s, c = p.s, NC(p)
    x2 = s + c
    return [stem(p, 0, 0, p.x + 6)] + arch(p, s, x2, p.x - 74, foot='none') + [
        [(x2, 4), (x2, -30, None, -90), (x2 - 92, p.desc + p.t - 6), (x2 - 78, p.desc), (x2 + s, -30, 90, None), (x2 + s, 4)]]


@g('Eng')
def _(p):
    c, W = p.c, 590 + (p.c - 90) * 1.1
    n = p.ct * 1.18
    return L['N'](p) + [[(W - n, 20), (W - n, -20, None, -90), (W - 150, -156 + p.ct), (W - 134, -156), (W, -10, 90, None), (W, 20)]]


@g('germandbls')
def _(p):
    s, t = p.s, p.t
    top = p.asc + 8
    W = s + 296 + p.w + (s - 82) * .8
    return [stem(p, 0, 0, top - 210, head='none'),
            [(0, top - 214, 90), .6, (W * .54, top, 0), (W - 44, top - 150, -90), .58, (W * .64, p.x * .80, -90), .58, (W, p.x * .27, -90), (W * .67, -p.ov, 180), .56, (s + 74, 40),
             (s + 88, 40 + s * .66), .56, (W * .66, -p.ov + t, 0), (W - s, p.x * .25, 90), .58, (W * .64 - s * .94, p.x * .78, 90), .58, (W - 44 - s * .94, top - 152, 90), (W * .53, top - t, 180), .6, (s, top - 216, -90, None)]]


@g('uni1E9E')
def _(p):
    c, t = p.c, p.ct
    H = p.cap
    W = 520 + (c - 90)
    y = H * .54
    return [stem(p, 0, 0, H - 200, 'none', 'plain', c),
            [(0, H - 204, 90), .6, (W * .46, H + p.ov, 0), .5, (W - 40, H - 14), (W - 40, H - t * .9), (W * .60, y - 6), (W * .40, y - 10), (W - 160, H - t - 4), .5, (W * .45, H + p.ov - t, 180), .6, (c, H - 206, -90, None)],
            [(W * .40, y - 10), (W * .46, y + 30), (W * .60, y + 14, None, 0), (W, y * .50, -90), (W * .60, -p.ov, 180), .56, (c + 66, 40), (c + 82, 40 + c * .66), .56, (W * .59, -p.ov + t, 0),
             (W - c * 1.04, y * .49, 90), (W * .54, y - t * .75, 180, None), (W * .46, y - t * .75)]]


@g('longs')
def _(p):
    s = p.s
    return L['f'](p)[:2] + [[(-58, p.x - p.t + 2), (s - 5, p.x - p.t + 2), (s - 5, p.x), (-58, p.x)]]


@g('florin')
def _(p):
    s, t = p.s, p.t
    top = p.asc + 8
    W = s + 150
    return [[(0, top - 178, 90), .6, (W - 36, top, 0), .5, (W + 14, top - 10), (W - 6, top - 8 - s * .76), .5, (W - 42, top - t - 4, 180), .6, (s, top - 186, -90, None),
             (s, -50, None, -90), .56, (-88, p.desc), (-102, p.desc + t), (0, -50, 90, None)], bar(-58, W - 24, p.x - t + 2, t - 2)]


@g('schwa')
def _(p):
    s = build(L['e'](p))
    W = 402 + (p.s - 82) * 1.3 + p.w
    return [transform(s, (-1, 0, 0, -1, W, p.x))]


@g('uni018F')
def _(p):
    c, t, H = p.c * 1.05, p.ct, p.cap
    W = 480 + 2 * c
    y = H * .50
    return [[(1, y), (0, y - 14, -90), (W * .5, -p.ov, 0), (W, H * .51, 90), (W * .48, H + p.ov, 180), .56, (26, H - 84), (46, H - 84 - c * .7), .56, (W * .48, H + p.ov - t, 0), (W - c, H * .5, -90), (W - c, y)],
            cut([(W - c - 1, y - t, None, -90), (W * .5, -p.ov + t, 180), (c, y - t, 90, None)])]


@g('kgreenlandic')
def _(p):
    q = p.but(asc=p.x + 6)
    return L['k'](q)


# ---- figures -----------------------------------------------------------------------------------
# Drawn for a height h, so the same recipe makes lining, old-style and small figures.

def f0(p, h):
    W = 306 + 1.45 * p.s + (h < 560) * 16
    return ring(p, 0, W, -p.ov, h + p.ov, p.s * 1.02, tilt=p.tilt * 1.1)


def f1(p, h):
    s = p.s
    return [stem(p, 0, 0, h, head='none', foot='toe'), [(6, h), (s, h), (s, h - 60), (0, h - 74), .5, (-112, h - 134), (-122, h - 134 + p.t * .9)]]


def f2(p, h):
    s, t = p.s, p.t
    W = 396 + (s - 82) * .8
    R = W - 24
    top = h + p.ov
    d = s * 1.22
    return [[(8, h - 66), .56, (W * .47, top, 0), (R, h * .715, -90), .56, (d, t), (104, t), (104, 0), (0, 0), (0, t * .78), .56, (R - s * 1.05, h * .70, 90),
             (W * .455, top - t, 180), .56, (28, h - 68 - s * .66)], wedge(p, 100, W, 0, 1, 92, t)]


def f3(p, h):
    s, t = p.s, p.t
    W = 392 + (s - 82) * .8
    y = h * .515
    top = h + p.ov
    b = -p.ov
    return [[(14, h - 54), .56, (W * .47, top, 0), (W - 28, h * .765, -90), (W * .46, y, 180, None), (W * .33, y), (W * .33, y + t * .9), (W * .42, y + t * .9, None, 0),
             (W - 28 - s, h * .76, 90), (W * .455, top - t, 180), .56, (32, h - 56 - s * .66)],
            [(W * .33, y + t * .9), (W * .46, y + t * .9, None, 0), (W, h * .28, -90), (W * .45, b, 180), .56, (0, b + 58), (16, b + 58 + s * .66), .56, (W * .46, b + t, 0),
             (W - s * 1.05, h * .27, 90), (W * .43, y, 180, None), (W * .33, y)]]


def f4(p, h):
    s, t = p.s, p.t
    W = 432 + (s - 82) * .8
    xs = W - 88 - s
    y = h * .235
    return [stem(p, xs, 0, h * .5, head='none', foot='toe'), [(0, y), (W - 8, y), (W, y + t), (W - 90, y + t), (W - 90, h * .4), (xs + s, h * .4), (xs + s, h), (xs - 14, h), (0, y + t * .82)],
            cut([(t * 1.5, y + t), (xs, y + t), (xs, h - s * 1.7)]), cut([(xs + s, y + t), (W + 30, y + t), (W + 30, h), (xs + s, h)])]


def f5(p, h):
    s, t = p.s, p.t
    W = 392 + (s - 82) * .8
    b = -p.ov
    y = h * .61
    n = t * 1.12
    return [[(36, h * .455), (54, h), (54 + n, h), (36 + n * .9, h * .52)], wedge(p, 56, W - 12, h, -1, 88, t * 1.05, 5),
            [(36, h * .455), (60, h * .53), .56, (W * .50, y, 0), (W, h * .305, -90), (W * .43, b, 180), .56, (0, b + 56), (16, b + 56 + s * .66), .56, (W * .44, b + t, 0),
             (W - s * 1.06, h * .295, 90), (W * .46, y - t, 180), .56, (78, h * .455 + 6)]]


def f6(p, h):
    s = p.s
    W = 300 + s * 1.5
    y = h * .615
    return ring(p, 0, W, -p.ov, y, s * 1.04) + [[(0, y * .5, 90), .6, (W - 66, h + 12), (W - 42, h + 12 - s * .56), .62, (s * 1.04, y * .52, -90, None)]]


def f7(p, h):
    s, t = p.s, p.t
    W = 392 + (s - 82) * .8
    x = W * .27
    return [wedge(p, W - 100, 0, h, -1, 92, t, 4), [(W - 104, h), (W - 2, h), (W - 2, h - t * .85), .58, (x + s * 1.06, 0, -92, None), (x, 0, None, 86), .58, (W - s * 1.0, h - t), (W - 104, h - t)]]


def f8(p, h):
    s, t = p.s, p.t
    W = 306 + 1.4 * s
    y = h * .53
    a = ring(p, 26, W - 26, y - t * .5, h + p.ov, s * .94, tt=t, tb=t * .9, tilt=-p.tilt * .7)
    b = ring(p, 0, W, -p.ov, y + t * .5, s * 1.03, tt=t * .9, tb=t, tilt=-p.tilt * .7)
    return [a[0], b[0], a[1], b[1]]


def f9(p, h):
    s = p.s
    W = 300 + s * 1.5
    q = transform(build(f6(p, h)), (-1, 0, 0, -1, W, h))
    return [q]


FIG = [f0, f1, f2, f3, f4, f5, f6, f7, f8, f9]
FNAME = 'zero one two three four five six seven eight nine'.split()
FH = 632


def small(p):
    k = .60
    return p.but(s=p.s * (.76 if not p.bold else .66), t=p.t * .80, tt=p.tt * .8, toe=p.toe * .6, flag=p.flag * .7, ov=6, tilt=8, j=p.j * .8)


def small_fig(p, i):
    """Figure for superscripts and fractions, sitting on the baseline, 380 high."""
    k = .62
    q = p.but(s=p.s * .80 / k * (1 if not p.bold else .88), t=p.t * .84 / k, tt=p.tt * .84 / k, ov=8)
    return transform(build(FIG[i](q, 610)), (k, 0, 0, k, 0, 0))


# ---- punctuation -------------------------------------------------------------------------------

def pdot(x, y, r):
    e = r * .10
    return [(x - r, y - e, 90), .6, (x + e, y + r, 0), .6, (x + r, y + e, -90), .6, (x - e, y - r, 180), .6]


def comma(x, y, r):
    return [(x - r, y + r * .02, 90), .6, (x + r * .02, y + r, 0), .6, (x + r, y - r * .12, -90), .54, (x - r * .62, y - r * 2.75), (x - r * .92, y - r * 2.38), .5, (x + r * .02, y - r * .96), .62]


def R(p):
    return p.s * .5 + 13


def QT(p):
    return p.s * .44 + 12


@g('period')
def _(p):
    r = R(p)
    return [pdot(0, r - 6, r)]


@g('comma')
def _(p):
    r = R(p)
    return [comma(0, r - 6, r)]


@g('ellipsis')
def _(p):
    r = R(p)
    d = r * 2 + 124
    return [pdot(d * i, r - 6, r) for i in range(3)]


@g('colon')
def _(p):
    r = R(p)
    return [pdot(0, r - 6, r), pdot(0, p.x - r - 26, r)]


@g('semicolon')
def _(p):
    r = R(p)
    return [comma(0, r - 6, r), pdot(0, p.x - r - 26, r)]


@g('periodcentered')
def _(p):
    return [pdot(0, p.x * .52, R(p))]


@g('bullet')
def _(p):
    return [pdot(0, p.x * .52, R(p) * 1.75)]


@g('exclam')
def _(p):
    r, s = R(p), p.s
    H = p.cap + 14
    return [pdot(0, r - 6, r), [(-s * .56, H - 8), (s * .60, H + 6), (s * .60, H - 60, None, -90), .5, (s * .24, 186), (-s * .22, 186), .5, (-s * .56, H - 70, 90, None)]]


@g('question')
def _(p):
    r, s, t = R(p), p.s, p.t
    H = p.cap + 14
    W = 316 + (s - 82) * .7
    x = W * .40
    return [pdot(x + s * .40, r - 6, r),
            [(0, H - 66), .56, (W * .46, H, 0), (W, H * .735, -90), .82, (x + s * .82, 262, -90), (x + s * .74, 186), (x + s * .08, 186), (x, 262, None, 90), .82,
             (W - s * 1.04, H * .72, 90), (W * .45, H - t, 180), .56, (20, H - 68 - s * .66)]]


@g('quoteright')
def _(p):
    r = QT(p)
    return [comma(0, p.asc - r - 6, r)]


@g('quoteleft')
def _(p):
    r = QT(p)
    return [transform(build([comma(0, 0, r)]), (-1, 0, 0, -1, 0, p.asc - 6 - r * 2.75))]


@g('quotedblright')
def _(p):
    r = QT(p)
    d = r * 2 + 66
    return [comma(0, p.asc - r - 6, r), comma(d, p.asc - r - 6, r)]


@g('quotedblleft')
def _(p):
    r = QT(p)
    d = r * 2 + 66
    q = transform(build([comma(0, 0, r)]), (-1, 0, 0, -1, 0, p.asc - 6 - r * 2.75))
    return [q, shift(q, d)]


@g('quotesinglbase')
def _(p):
    r = QT(p)
    return [comma(0, r - 6, r)]


@g('quotedblbase')
def _(p):
    r = QT(p)
    return [comma(0, r - 6, r), comma(r * 2 + 66, r - 6, r)]


def tick(p, x, h=228, a=.52, b=.30):
    s, H = p.s, p.asc - 4
    return [(x - s * a, H), (x + s * a, H), (x + s * b, H - h), (x - s * b, H - h)]


@g('quotesingle')
def _(p):
    return [tick(p, 0)]


@g('quotedbl')
def _(p):
    return [tick(p, 0), tick(p, p.s + 70)]


def prime(p, x):
    s, H = p.s, p.asc - 4
    return [(x + 10, H), (x + 10 + s, H - 14), (x - 34, H - 236), (x - 70, H - 226)]


@g('minute')
def _(p):
    return [prime(p, 0)]


@g('second')
def _(p):
    return [prime(p, 0), prime(p, p.s + 62)]


def chev(p, x, d=1, W=None, H=300, y=None):
    y = p.x * .48 if y is None else y
    k = p.t * 1.34
    W = W or k + 62
    c = [(0, y + H / 2), (k, y + H / 2), (W, y + H * .03), (W, y - H * .03), (k, y - H / 2), (0, y - H / 2), (W - k - 4, y)]
    return [(x + (px if d > 0 else W - px), py) for px, py in c]


@g('guilsinglright')
def _(p):
    return [chev(p, 0)]


@g('guilsinglleft')
def _(p):
    return [chev(p, 0, -1)]


@g('guillemotright')
def _(p):
    return [chev(p, 0), chev(p, 88 + p.t)]


@g('guillemotleft')
def _(p):
    return [chev(p, 0, -1), chev(p, 88 + p.t, -1)]


def dash(p, w, y=None, t=None):
    t = t or p.t * 1.08
    y = p.x * .455 if y is None else y
    return [bar(0, w, y, t, 10)]


@g('hyphen', 'uni2011', 'uni00AD')
def _(p):
    return dash(p, 224, t=p.t * 1.16)


@g('endash')
def _(p):
    return dash(p, 456)


@g('emdash')
def _(p):
    return dash(p, 836)


@g('horizontalbar')
def _(p):
    return dash(p, 836)


@g('underscore')
def _(p):
    return [[(0, -126), (500, -126), (500, -126 + p.t), (0, -126 + p.t)]]


@g('parenleft')
def _(p):
    t, b = p.asc + 8, -142
    s = p.s * .96
    y = (t + b) / 2
    W = 172
    return [[(W, t), .62, (0, y, -90), .62, (W, b), (W + 26, b + 26), .62, (s, y, 90), .62, (W + 26, t - 26)]]


@g('parenright')
def _(p):
    return [transform(build(X['parenleft'](p)), (-1, 0, 0, 1, 0, 0))]


@g('bracketleft')
def _(p):
    t, b, s, k = p.asc + 4, -138, p.s * .84, p.t * .94
    return [[(0, b), (176, b), (184, b + k), (s, b + k), (s, t - k), (184, t - k), (176, t), (0, t)]]


@g('bracketright')
def _(p):
    return [transform(build(X['bracketleft'](p)), (-1, 0, 0, 1, 0, 0))]


@g('braceleft')
def _(p):
    t, b, s, k = p.asc + 4, -138, p.s * .84, p.t * .94
    y = (t + b) / 2
    x = 74
    return [[(x + 142, t, None, 180), .62, (x, t - 130, -90), (x, y + 116), .62, (0, y + k * .42, 200, None), (0, y - k * .42), .62, (x, y - 116, -90), (x, b + 130), .62, (x + 142, b, 0, None), (x + 148, b + k, None, 180), .62,
             (x + s, b + 128, 90), (x + s, y - 100), .62, (x - 6, y, 160, 20), .62, (x + s, y + 100, 90), (x + s, t - 128), .62, (x + 148, t - k, 0, None)]]


@g('braceright')
def _(p):
    return [transform(build(X['braceleft'](p)), (-1, 0, 0, 1, 0, 0))]


@g('slash')
def _(p):
    k = p.t * 1.2
    return [[(0, -120), (k, -120), (270 + k, p.asc), (270, p.asc)]]


@g('backslash')
def _(p):
    k = p.t * 1.2
    return [[(270, -120), (270 + k, -120), (k, p.asc), (0, p.asc)]]


@g('fraction')
def _(p):
    k = p.t * .96
    return [[(0, 0), (k, 0), (330 + k, FH), (330, FH)]]


@g('bar')
def _(p):
    k = p.t * 1.1
    return [[(0, -190), (k, -190), (k, p.asc + 40), (0, p.asc + 40)]]


@g('brokenbar')
def _(p):
    k = p.t * 1.1
    return [[(0, -190), (k, -190), (k, 210), (0, 210)], [(0, 330), (k, 330), (k, p.asc + 40), (0, p.asc + 40)]]


@g('ampersand')
def _(p):
    c, t = p.c, p.ct
    H = p.cap
    q = (c - 87)
    W = 600 + q * 1.2
    x = 62 + q * .5            # left of the upper loop
    r = 360 + q * 1.5          # its right
    B = 408 + q * .3
    a = math.degrees(math.atan2(-(H - 322), W - c * 1.26 - (x + 66)))
    k = 1 / math.tan(math.radians(a))
    xm = x + 134
    return [
        # upper loop, down through the crossing, lower bowl, up into the arm that reaches forward
        [(x, H - 160, 90), (x + (r - x) * .5, H + p.ov, 0), (r, H - 148, -90), (xm + 18, 326, 211), (c * 1.06, 180, -90), (W * .39, -p.ov + t, 0), .60, (W - 112, B - 26, 85, None),
         (W - 146, B - 14), (W - 152, B + t * .62), (W + 26, B + t * .62), (W + 22, B - 30), (W - 48, B - 36, None, -96), .60, (W * .37, -p.ov, 180), (0, 172, 90), (xm - 12, 376, 31),
         (r - c * .86, H - 150, 90), (x + (r - x) * .49, H + p.ov - t * .92, 180), (x + c * .90, H - 156, -90, None), (x, H - 156)],
        # the long stroke
        [(x, H - 150), (x, H - 164, None, -90), (x + 66, H - 322, a), (W - c * 1.26, 0), (W - 4, 0), (W - 4 + (H - 300) * k, H - 300, a + 180), (x + c * .90, H - 162, 90, None), (x + c * .90, H - 150)],
        dtoe(p, W - 4 + (H - 300) * k, H - 300, W - 4, 0)]


@g('at')
def _(p):
    s, t = p.s * .78, p.t * .86
    W, y0, y1 = 800, -166, 640
    ym = (y0 + y1) / 2
    xs = 520
    return [[(W - 126, y0 + 62), .56, (W * .5, y0, 180), (0, ym, 90), (W * .52, y1, 0), (W, ym + 60, -90), .58, (W - 150, 66, 180), .56, (xs + 4, 150), (xs + 4 + s * .4, 200), .5, (W - 146, 66 + t, 0), .58, (W - t * 1.2, ym + 58, 90), (W * .52, y1 - t, 180),
             (t * 1.25, ym, -90), (W * .5, y0 + t, 0), .56, (W - 138, y0 + 62 + t)],
            [(xs + 6, 430), .5, (384, 474, 180), (212, 262, -90), (350, 60, 0), .56, (xs, 170), (xs + 10, 240), .56, (366, 60 + t, 180), (212 + s * 1.05, 266, 90), (392, 474 - t, 0), .5, (xs, 380)],
            [(xs - 12, 120), (xs + 26, 462), (xs + 26 + s * .98, 462), (xs - 14 + s, 120)]]


@g('section')
def _(p):
    q = p.but(cap=566, c=p.s * .92, ct=p.t * .94)
    a = transform(build(L['S'](q)), (.84, 0, 0, 1, 0, 0))
    W = a.bounds[2]
    lo = build([a, cut(rect(W * .80, 440, W + 40, 600))])       # the inner ends join instead of stopping
    hi = build([a, cut(rect(-40, -40, W * .20, 126))])
    return [shift(lo, 0, -98), shift(hi, 0, p.asc - 570)]


@g('dagger')
def _(p):
    s, H = p.s, p.asc
    k = s * .5
    y = H - 205
    return [[(-k, H, None, None), (k, H), (k * .84, y), (k * .42, -110), (-k * .42, -110), (-k * .84, y)], bar(-150, 150, y - 30, p.t * 1.25, 8)]


@g('daggerdbl')
def _(p):
    s, H = p.s, p.asc
    k = s * .5
    y = H - 195
    return [[(-k, H), (k, H), (k * .8, y), (k * .8, 72), (k, -110), (-k, -110), (-k * .8, 72), (-k * .8, y)], bar(-150, 150, y - 30, p.t * 1.2, 8), bar(-150, 150, 78, p.t * 1.2, 8)]


@g('paragraph')
def _(p):
    H, s = p.cap, p.t * 1.2
    return [[(250, H), (210, H, None, 180), (0, H * .70, -90), (210, H * .40, 0, None), (250, H * .40)], [(210, H), (480, H), (480, H - p.t), (210, H - p.t)],
            [(236, H), (236 + s, H), (236 + s, -110), (236, -110)], [(390, H), (390 + s, H), (390 + s, -110), (390, -110)]]


@g('asterisk')
def _(p):
    o = []
    cx, cy, r = 0, p.asc - 150, 146
    for i in range(5):
        a = math.radians(90 + 72 * i)
        n = (math.cos(a + math.pi / 2), math.sin(a + math.pi / 2))
        w0, w1 = p.t * .26, p.t * .60
        d = (math.cos(a), math.sin(a))
        o.append([(cx + n[0] * w0, cy + n[1] * w0), (cx - n[0] * w0, cy - n[1] * w0), (cx + d[0] * r - n[0] * w1, cy + d[1] * r - n[1] * w1), (cx + d[0] * r + n[0] * w1, cy + d[1] * r + n[1] * w1)])
    return o


@g('uni2042')
def _(p):
    a = shift(build(X['asterisk'](p)), 0, -p.asc + 150)
    return [shift(a, 0, 470), shift(a, -190, 150), shift(a, 190, 150)]


@g('numbersign')
def _(p):
    k = p.t * .96
    H = FH
    return [[(96, 0), (96 + k, 0), (176 + k, H), (176, H)], [(306, 0), (306 + k, 0), (386 + k, H), (386, H)], bar(6, 500, H * .30, k, 6), bar(28, 522, H * .62, k, 6)]


def pring(p, x, y0, h):
    q = p.but(tilt=6)
    W = h * .76
    return ring(q, x, x + W, y0, y0 + h, p.s * .74, tt=p.t * .80, tb=p.t * .80)


@g('percent')
def _(p):
    H = FH
    h = 330
    W = h * .76
    k = p.t * .92
    return [build(pring(p, 0, H - h + 6, h)), build(pring(p, W + 146, -6, h)), [(W * .5 + 40, 0), (W * .5 + 40 + k, 0), (W * 1.5 + 106, H), (W * 1.5 + 106 - k, H)]]


@g('perthousand')
def _(p):
    h = 330
    W = h * .76
    return X['percent'](p) + [build(pring(p, 2 * W + 206, -6, h))]


@g('degree')
def _(p):
    q = p.but(tilt=4)
    return ring(q, 0, 236, p.asc - 246, p.asc - 6, p.t * 1.0, tt=p.t * .88, tb=p.t * .88)


# ---- arithmetic and arrows ---------------------------------------------------------------------

def rect(x0, y0, x1, y1):
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


MY, MW = 296, 440          # height of the axis, width of the operators


@g('plus')
def _(p):
    k = p.t * .54
    return [rect(0, MY - k, MW, MY + k), rect(MW / 2 - k, MY - 220, MW / 2 + k, MY + 220)]


@g('minus')
def _(p):
    k = p.t * .54
    return [rect(0, MY - k, MW, MY + k)]


@g('equal')
def _(p):
    k = p.t * 1.05
    return [rect(0, MY + 48, MW, MY + 48 + k), rect(0, MY - 48 - k, MW, MY - 48)]


@g('notequal')
def _(p):
    k = p.t * .9
    return X['equal'](p) + [[(110, MY - 230), (110 + k, MY - 230), (330, MY + 230), (330 - k, MY + 230)]]


@g('multiply')
def _(p):
    k = p.t * .76
    a = 170
    c = MW / 2
    return [[(c - a, MY - a + k), (c - a + k, MY - a), (c + a, MY + a - k), (c + a - k, MY + a)], [(c - a, MY + a - k), (c - a + k, MY + a), (c + a, MY - a + k), (c + a - k, MY - a)]]


@g('divide')
def _(p):
    r = R(p) * .92
    return X['minus'](p) + [pdot(MW / 2, MY + 156, r), pdot(MW / 2, MY - 156, r)]


@g('plusminus')
def _(p):
    k = p.t * .54
    y = MY + 60
    return [rect(0, y - k, MW, y + k), rect(MW / 2 - k, y - 196, MW / 2 + k, y + 196), rect(0, 0, MW, 2 * k)]


@g('less')
def _(p):
    k = p.t * 1.12
    return [[(0, MY - k * .42), (0, MY + k * .42), (MW, MY + 220), (MW, MY + 220 - k), (k * 1.6, MY), (MW, MY - 220 + k), (MW, MY - 220)]]


@g('greater')
def _(p):
    return [transform(build(X['less'](p)), (-1, 0, 0, 1, 0, 0))]


@g('lessequal')
def _(p):
    k = p.t * 1.05
    return [shift(build(X['less'](p)), 0, 66), rect(0, 0, MW, k)]


@g('greaterequal')
def _(p):
    return [transform(build(X['lessequal'](p)), (-1, 0, 0, 1, 0, 0))]


def wave(p, x, y, w, t):
    return stroke((x, y - 34, 76, t * .8), .6, (x + w * .27, y + 34, 0, t), .6, (x + w * .73, y - 34, 0, t), .6, (x + w, y + 34, 76, t * .8))


@g('asciitilde')
def _(p):
    return [wave(p, 0, MY, MW, p.t * 1.08)]


@g('approxequal')
def _(p):
    return [wave(p, 0, MY + 86, MW, p.t), wave(p, 0, MY - 86, MW, p.t)]


@g('logicalnot')
def _(p):
    k = p.t * 1.05
    return [rect(0, MY + 40, MW, MY + 40 + k), rect(MW - k, MY - 120, MW, MY + 60)]


@g('asciicircum')
def _(p):
    k = p.t * 1.1
    return [[(0, 360), (k, 360), (190, 610), (380 - k, 360), (380, 360), (190 + k * .5, 690), (190 - k * .5, 690)]]


@g('infinity')
def _(p):
    t = p.t
    a = ring(p, 0, 330, MY - 145, MY + 145, t * 1.1, tilt=-8)
    b = ring(p, 330 - t * 1.05, 660 - t * 1.05, MY - 145, MY + 145, t * 1.1, tilt=8)
    return [a[0], b[0], a[1], b[1]]


def arrow(p):
    k = p.t * .54
    a, W = 150, 640
    return [rect(0, MY - k, W - 40, MY + k), [(W, MY - k * .3), (W, MY + k * .3), (W - a - k, MY + a + k), (W - a - k * 2.2, MY + a - k * .2), (W - k * 2.6, MY), (W - a - k * 2.2, MY - a + k * .2), (W - a - k, MY - a - k)]]


@g('arrowright')
def _(p):
    return arrow(p)


@g('arrowleft')
def _(p):
    return [transform(build(arrow(p)), (-1, 0, 0, 1, 0, 0))]


@g('arrowup')
def _(p):
    return [transform(build(arrow(p)), (0, 1, -1, 0, 0, 0))]


@g('arrowdown')
def _(p):
    return [transform(build(arrow(p)), (0, -1, 1, 0, 0, FH))]


# ---- money -------------------------------------------------------------------------------------

@g('dollar')
def _(p):
    q = p.but(cap=FH, c=p.s, ct=p.t)
    W = 436 + (p.s - 90) * 1.1
    k = p.t * .90
    x = W * .5 - k / 2
    return [build(L['S'](q)), rect(x, FH - 30, x + k, FH + 88), rect(x, -88, x + k, 30)]


@g('cent')
def _(p):
    W = 366 + (p.s - 82) * 1.2 + p.w
    k = p.t * .90
    x = W * .58 - k / 2
    return [build(L['c'](p)), rect(x, p.x - 30, x + k, p.x + 92), rect(x, -92, x + k, 30)]


@g('Euro')
def _(p):
    q = p.but(cap=FH, c=p.s, ct=p.t)
    k = p.t * .82
    c = build(L['C'](q))
    c = transform(c, (.86, 0, 0, 1, 0, 0))
    return [c, bar(-62, 316, FH * .5 + 24, k, 8), bar(-62, 292, FH * .5 - 24 - k, k, 8)]


@g('sterling')
def _(p):
    s, t = p.s, p.t
    H = FH
    W = 440 + (s - 82) * .8
    x = 96
    return [[(x, H * .68, 90), (W * .60, H + p.ov, 0), .56, (W - 24, H - 66), (W - 44, H - 68 - s * .62), .56, (W * .59, H + p.ov - t, 180), (x + s, H * .68, -90), .5, (x + s + 6, 190), .5, (x + 10, 0, 220, None), (x - 60, 20), .5, (x + 6, 200, 90)],
            wedge(p, 0, W, 0, 1, 96, t), bar(20, W - 100, H * .42, t * .9, 8)]


@g('yen')
def _(p):
    q = p.but(cap=FH, c=p.s, ct=p.t)
    W = 560 + (p.s - 90) * 1.3
    k = p.t * .84
    y = [transform(build(L['Y'](q)), (.88, 0, 0, 1, 0, 0))]
    c = W * .44
    return y + [bar(c - 160, c + 160, 238, k, 6), bar(c - 160, c + 160, 124, k, 6)]


@g('uni20B9')
def _(p):
    s, t = p.s, p.t
    H = FH
    k = t * .94
    return [bar(0, 420, H - k, k, 8), bar(0, 420, H - 150 - k, k, 8),
            [(60, H - k), (150, H - k, None, 0), (318, H * .70, -90), (120, H * .40, 180, None), (20, H * .40), (20, H * .40 - k * .2), (20 + s * .2, H * .40 - k), (130, H * .40 - k, None, 0), (318 + s, H * .70, 90), (190, H, 180, None), (60, H)],
            [(20, H * .40), (20, H * .40 - k * .8), (290, 0), (290 + s * 1.2, 0), (20 + s * 1.4, H * .40)]]


@g('uni20BA')
def _(p):
    s, t = p.s, p.t
    H = FH
    x = 110
    return [stem(p, x, 0, H, 'flag', 'none'), [(x, 0), (x + 60, 0, None, 0), .6, (x + 350, 270, 84, None), (x + 350 - s * .9, 262, None, -96), .6, (x + 80, t, 180, None), (x, t)],
            [(0, 262), (280, 376), (280, 376 + t * .9), (0, 262 + t * .9)], [(0, 372), (280, 486), (280, 486 + t * .9), (0, 372 + t * .9)]]


@g('uni20BD')
def _(p):
    q = p.but(cap=FH, c=p.s, ct=p.t)
    k = p.t * .86
    return L['P'](q) + [rect(-66, FH * .40, 40, FH * .40 + p.t), bar(-66, 270, 128, k, 6)]


@g('uni20AB')
def _(p):
    xs = 236 + p.s + p.w
    a = shift(transform(build(X['dcroat'](p)), (.86, 0, 0, .80, 0, 0)), 0, 90)
    return [a, bar(20, xs * .86 + 60, -10, p.t * .9, 4)]


@g('uni20A9')
def _(p):
    q = p.but(cap=FH, c=p.s * .94, ct=p.t)
    W = (868 + (q.c - 90) * 2.2) * .84
    k = p.t * .8
    return [transform(build(L['W'](q)), (.84, 0, 0, 1, 0, 0)), bar(-20, W + 20, FH * .40, k, 6)]


@g('currency')
def _(p):
    k = p.t * .8
    o = ring(p, 60, 400, MY - 170, MY + 170, p.t * 1.1)
    r = []
    for sx in (-1, 1):
        for sy in (-1, 1):
            cx, cy = 230 + sx * 112, MY + sy * 112
            r.append([(cx - k * .7 * sx, cy + k * .7 * sy * 0), (cx, cy - k * .7 * sy), (cx + sx * 118, cy + sy * 118 - k * .7 * sy), (cx + sx * 118 - k * .7 * sx, cy + sy * 118)])
    return [build(o)] + r


# ---- marks of ownership and small letters ------------------------------------------------------

def scaled(p, name, k, sk=1.0):
    """A letter redrawn small, with its strokes thickened so it keeps the colour of the text."""
    f = L.get(name) or X[name]
    q = p.but(s=p.s * sk / k, c=p.c * sk / k, t=p.t * sk / k, ct=p.ct * sk / k, tt=p.tt * sk / k, ft=p.ft * sk / k, j=p.j * sk / k)
    return transform(build(f(q)), (k, 0, 0, k, 0, 0))


def circled(p, name, k):
    t = p.t * .84
    W = 740
    y = 320
    o = build(ring(p, 0, W, y - W / 2, y + W / 2, t * 1.1, tt=t, tb=t, tilt=5, full=.56))
    a = scaled(p, name, k, .80)
    b = a.bounds
    return [o, shift(a, W / 2 - (b[0] + b[2]) / 2, y - (b[1] + b[3]) / 2)]


@g('copyright')
def _(p):
    return circled(p, 'C', .58)


@g('registered')
def _(p):
    return circled(p, 'R', .56)


@g('trademark')
def _(p):
    q = p.but(flag=10, toe=8)
    a, b = scaled(q, 'T', .46, .74), scaled(q, 'M', .46, .74)
    y = p.cap * .54 + 4
    return [shift(a, 0, y), shift(b, 296, y)]


@g('ordfeminine')
def _(p):
    a = scaled(p, 'a', .62, .82)
    return [shift(a, 0, 420), rect(0, 316, 238, 316 + p.t * .8)]


@g('ordmasculine')
def _(p):
    a = scaled(p, 'o', .60, .82)
    return [shift(a, 0, 420), rect(6, 316, 256, 316 + p.t * .8)]


@g('uni2116')
def _(p):
    W = 590 + (p.c - 90) * 1.1
    a = scaled(p, 'o', .66, .84)
    return L['N'](p) + [shift(a, W + 60, 250), rect(W + 60, 140, W + 60 + a.bounds[2], 140 + p.t * .86)]


@g('uni2713')
def _(p):
    s = p.s
    return [[(0, 250), (s * .9, 292), .4, (170, 120), .4, (480, 640), (520, 616), .4, (190, 0), (140, 0)]]


# ---- accents -----------------------------------------------------------------------------------
# Drawn centred on x = 0 for lowercase, their feet near y = MB.

MB = 566


def Mk(p):
    return p.s * .5 + 38


@m('gravecomb')
def _(p):
    k = p.s
    return [[(-78 - (k - 79) * .3, MB + 142), (-78 + k * .92, MB + 150), (46, MB + 6), (10, MB)]]


@m('acutecomb')
def _(p):
    k = p.s
    return [[(78 + (k - 79) * .3, MB + 142), (78 - k * .92, MB + 150), (-46, MB + 6), (-10, MB)]]


@m('circumflexcomb')
def _(p):
    k = p.t * .92
    w = 104 + (p.s - 79) * .3
    return [[(-w, MB), (-w + k, MB), (0, MB + 142 - k * 1.34), (w - k, MB), (w, MB), (k * .62, MB + 142), (-k * .62, MB + 142)]]


@m('caroncomb')
def _(p):
    k = p.t * .92
    w = 104 + (p.s - 79) * .3
    return [[(-w, MB + 142), (-w + k, MB + 142), (0, MB + k * 1.34), (w - k, MB + 142), (w, MB + 142), (k * .62, MB), (-k * .62, MB)]]


@m('tildecomb')
def _(p):
    t = p.t * 1.02
    return [stroke((-110, MB + 34, 72, t * .74), .6, (-52, MB + 88, 0, t), .6, (52, MB + 50, 0, t), .6, (110, MB + 104, 72, t * .74))]


@m('macroncomb')
def _(p):
    return [bar(-112, 112, MB + 44, p.t * .94, 6)]


@m('brevecomb')
def _(p):
    t = p.t
    return [[(-104, MB + 138), (-104 + t * .86, MB + 138, None, -84), .6, (0, MB + t * 1.12, 0), .6, (104 - t * .86, MB + 138, 84, None), (104, MB + 138, None, -96), .6, (0, MB, 180), .6, (-104, MB + 138, 96, None)]]


@m('dotaccentcomb')
def _(p):
    return [pdot(0, MB + 66, R(p) + 1)]


@m('dieresiscomb')
def _(p):
    r = R(p) * .93
    d = r + 34
    return [pdot(-d, MB + 66, r), pdot(d, MB + 66, r)]


@m('ringcomb')
def _(p):
    q = p.but(tilt=4)
    h = 176
    return ring(q, -h / 2, h / 2, MB - 8, MB - 8 + h, p.t * .92, tt=p.t * .84, tb=p.t * .84)


@m('hungarumlautcomb')
def _(p):
    k = p.s * .84
    a = [(66, MB + 142), (66 - k, MB + 150), (-40, MB + 6), (-6, MB)]
    d = k * .5 + 34
    return [[(x - d - 6, y) for x, y in a], [(x + d + 6, y) for x, y in a]]


@m('hookcomb')
def _(p):
    t, s = p.t, p.s * .66
    return [[(-62, MB + 132), .56, (0, MB + 166, 0), (64, MB + 112, -90), .56, (20, MB + 38), (18, MB), (-26, MB), (-26, MB + 44, None, 90), .56, (64 - s, MB + 108, 90), (-4, MB + 166 - t * .84, 180), .56, (-54, MB + 100)]]


@m('dotbelowcomb')
def _(p):
    return [pdot(0, -124, R(p) * .96)]


@m('commabelowcomb')
def _(p):
    return [comma(4, -118, R(p) * .86)]


@m('macronbelowcomb')
def _(p):
    return [bar(-112, 112, -130, p.t * .94, 6)]


@m('caronalt')         # the caron of d, l, L and t: a raised comma
def _(p):
    r = QT(p) * .92
    return [comma(0, p.asc - r - 2, r)]


@m('commaabove')       # over g
def _(p):
    r = QT(p) * .9
    return [transform(build([comma(0, 0, r)]), (-1, 0, 0, -1, 0, MB + r + 8))]


def cedilla(p, x, y=0):
    t = p.t
    return [(x - 14, y + 20), (x + 26, y + 20), (x + 16, y - 34), .56, (x + 82, y - 104, -90), (x - 10, y - 206, 180), .56, (x - 82, y - 188), (x - 72, y - 188 + t * .84), .56, (x - 14, y - 206 + t * .84, 0),
            (x + 82 - p.s * .78, y - 108, 90), .56, (x - 34, y - 58)]


@m('cedilla')
def _(p):
    return [cedilla(p, 0, -6)]


@m('ogonek')
def _(p):
    return [ogonek(p, 40, 0)]


@m('horn')
def _(p):
    return [horn(p, 130, p.x - 62)]


def ogonek(p, x, y=0):
    """Leaves the lower right of a letter at (x, y) and turns forward."""
    t = p.t
    return [(x - 4, y + 14), .5, (x - 92, y - 112, -90), .58, (x - 14, y - 200, 0), .56, (x + 52, y - 178), (x + 42, y - 178 + t * .80), .56, (x - 4, y - 200 + t * .92, 180), .58, (x - 92 + p.s * .80, y - 104, 90), .5, (x + 46, y + 14)]


def horn(p, x, y, q=1):
    """Grows from the upper right of o and u: (x, y) is where it touches."""
    s = p.s * .62
    return [(x - 40, y - s * .30), .5, (x + 40, y + 74), (x + 18, y + 122), (x + 18 + s, y + 142), (x + 54 + s, y + 96, None, -88), .56, (x - 36, y - s * 1.2)]

"""Italic lowercase, written rather than leaned.

The recipes are upright; the finished outline is slanted. Arches leave the stem low, a is one bowl,
f goes below the line, e turns its eye in one movement, and the last stroke leaves on a round toe
instead of a heel: the same path as the upright (in at the top left, out at the bottom right), quicker.
Capitals and figures come from the upright recipes.
"""
import math
from geom import stroke, cut
import roman
from roman import stem as rstem, dflag, dtoe, wedge

G = {}
X = {}
M = {}
TWEAK = {'f': (10, 22), 'r': (0, 0), 'v': (0, -2), 'w': (0, -2), 't': (-4, 0), 'dotlessj': (-10, 0), 'l': (2, -4), 'c': (0, -6), 'e': (0, -4), 'x': (4, 2), 'z': (6, 4), 's': (4, 4), 'k': (0, 0)}
CENTER = {'a': .46, 'e': .52, 'f': .60, 'g': .46, 'q': .46, 'k': .5, 'v': .52, 'w': .52, 'y': .46}
BOTTOM = {'y': .42, 'f': .45, 'v': .46, 'w': .48}


def g(*names):
    def deco(f):
        for n in names:
            G[n] = f
        return f
    return deco


def NC(p):
    return 196 + p.w


def tail(p, x, e=None):
    """The round toe."""
    s, t, b = p.s, p.t, -p.ov
    e = p.toe + 44 if e is None else e
    return [(x, 170), (x, 112, None, -90), .6, (x + s * .82, b + 1, 0), .56, (x + s + e, 34), (x + s + e - 13, 34 + p.tt), .56, (x + s * 1.22 + 16, b + t + 2, 180), .6, (x + s, 96, 90, None), (x + s, 170)]


def head(p, x, y1, w=None):
    return rstem(p, x, 150, y1, head='flag', foot='none')


def down(p, x, y0, y1, foot='plain'):
    return rstem(p, x, y0, y1, head='flag', foot=foot)


def arch(p, x, x2):
    """Leaves the stem (right edge x) low, comes over late and close to the next stem (left edge x2)."""
    s, t, top = p.s, p.t, p.x + p.ov
    c = x2 - x
    y = p.x * .50
    return [(x - 26, y - 30), .60, (x + c * .70 + s * .30, top, 0), .58, (x2 + s, top - 138, -90), (x2 + s, 150), (x2, 150), (x2, top - 148, None, 90), .56,
            (x + c * .66, top - t * 1.06, 180), .58, (x - 1, y - p.j * 2.2 - 16), (x - 26, y - p.j * 2.2 - 60)]


@g('n')
def _(p):
    s, c = p.s, NC(p)
    return [down(p, 0, 0, p.x + 6), arch(p, s, s + c), tail(p, s + c)]


@g('h')
def _(p):
    s, c = p.s, NC(p)
    return [down(p, 0, 0, p.asc), arch(p, s, s + c), tail(p, s + c)]


@g('m')
def _(p):
    s, c = p.s, NC(p) - 14
    a = s + c
    return [down(p, 0, 0, p.x + 6), arch(p, s, a), rstem(p, a, 0, 180, 'none', 'plain'), arch(p, a + s, a + s + c), tail(p, a + s + c)]


def ubody(p, c):
    """Left stroke and the turn that climbs into the right-hand stem."""
    s, t, b = p.s, p.t, -p.ov
    x2 = s + c
    y = p.x * .50
    return [head(p, 0, p.x + 4), [(0, 170), (0, 140, None, -90), .58, (c * .36 + s * .62, b, 0), .60, (x2 + 26, y + 26), (x2 + 26, y + p.j * 2.2 + 50), (x2 + 1, y + p.j * 2.2 + 4), .58,
            (s + c * .36, b + t * 1.06, 180), .56, (s, 146, 90, None), (s, 170)]]


@g('u')
def _(p):
    s, c = p.s, NC(p)
    return ubody(p, c) + [head(p, s + c, p.x + 4), tail(p, s + c)]


@g('y')
def _(p):
    s, c, t, d = p.s, NC(p), p.t, p.desc
    xs = s + c
    return ubody(p, c) + [rstem(p, xs, -40, p.x + 4, 'flag', 'none')] + [jtail(p, xs)]


def jtail(p, xs, x0=None):
    s, t, d = p.s, p.t, p.desc
    x0 = 2 if x0 is None else x0
    w = xs - x0
    return [(xs + s, -20), (xs + s, -40, None, -90), .60, (x0 + w * .42, d, 180), .56, (x0 - 6, d + 40), (x0 + 12, d + 40 + s * .66), .56, (x0 + w * .46, d + t, 0), .60, (xs, -40, 90, None), (xs, -20)]


@g('dotlessi')
def _(p):
    return [head(p, 0, p.x + 6), tail(p, 0)]


@g('l')
def _(p):
    return [head(p, 0, p.asc), tail(p, 0)]


@g('dotlessj')
def _(p):
    s, t, d = p.s, p.t, p.desc
    return [rstem(p, 0, -40, p.x + 6, 'flag', 'none'), [(s, -20), (s, -50, None, -90), .58, (-88, d - 2, 196, None), (-98, d + t - 4, None, 16), .58, (0, -50, 90, None), (0, -20)]]


def bowl(p, xs, y0=None, up=None):
    """One-bowl a, d, g, q: from the stem's head, round the left, and back up into the stem."""
    s, t = p.s * 1.03, p.t
    b = -p.ov if y0 is None else y0
    top = p.x + p.ov
    h = top - b
    y = b + h * .53
    return [[(xs + 26, p.x + 3), .56, (xs * .66, top, 180), .58, (0, b + h * .42, -90), .575, (xs * .42, b, 0), .60, (xs + 26, y + 24), (xs + 26, y + p.j * 2.2 + 50),
             (xs + 1, y + p.j * 2.2 + 2), .58, (xs * .47, b + t * 1.06, 180), .56, (s, b + h * .44, 90), .58, (xs * .70, top - t, 0), .56, (xs + 26, top - 12 - t * .9)]]


def XS(p):
    return 206 + p.s + p.w


@g('a')
def _(p):
    xs = XS(p)
    return bowl(p, xs) + [rstem(p, xs, 150, p.x + 4, 'none', 'none'), tail(p, xs)]


@g('d')
def _(p):
    xs = XS(p)
    return bowl(p, xs) + [head(p, xs, p.asc), tail(p, xs)]


@g('g')
def _(p):
    xs = XS(p)
    return bowl(p, xs, 8) + [rstem(p, xs, -40, p.x + 4, 'none', 'none'), jtail(p, xs)]


@g('q')
def _(p):
    xs = XS(p)
    return bowl(p, xs) + [rstem(p, xs, p.desc, p.x + 4, 'none', 'toe', toe=p.toe * .8)]


def bowlr(p, xs, x1):
    s, t = p.s * 1.03, p.t
    top, b = p.x + p.ov, -p.ov
    h = top - b
    w = x1 - xs
    y = b + h * .50
    return [(xs - 26, y - 24), .60, (x1 - w * .42, top, 0), .575, (x1, b + h * .58, -90), .58]


@g('b')
def _(p):
    s, t = p.s, p.t
    w = 206 + p.w + s
    x1 = s + w
    top, b = p.x + p.ov, -p.ov
    h = top - b
    y = b + h * .50
    return [rstem(p, 0, 110, p.asc, 'flag', 'none'), bowlr(p, s, x1) + [(x1 - w * .64, b, 180), .58, (0, 112, 90, None), (0, 130), (s, 130), (s, 118, None, -90), .58,
            (x1 - w * .60, b + t, 0), .58, (x1 - s * 1.03, b + h * .56, 90), .56, (x1 - w * .47, top - t * 1.06, 180), .58, (s - 1, y - p.j * 2.2 - 8), (s - 26, y - p.j * 2.2 - 50)]]


@g('p')
def _(p):
    s, t = p.s, p.t
    w = 206 + p.w + s
    x1 = s + w
    top, b = p.x + p.ov, -p.ov
    h = top - b
    y = b + h * .50
    return [down(p, 0, p.desc, p.x + 6), bowlr(p, s, x1) + [(x1 - w * .60, b, 180), .56, (s - 24, 30), (s - 24, 30 + p.j * 1.6), (s, 24 + p.j * 1.1), .56,
            (x1 - w * .60, b + t, 0), .58, (x1 - s * 1.03, b + h * .56, 90), .56, (x1 - w * .47, top - t * 1.06, 180), .58, (s - 1, y - p.j * 2.2 - 8), (s - 26, y - p.j * 2.2 - 50)]]


@g('o')
def _(p):
    return roman.ring(p, 0, 236 + 2 * p.s + p.w, -p.ov, p.x + p.ov, tilt=p.tilt * .8)


@g('c')
def _(p):
    return roman.G['c'](p.but(w=p.w - 36))


@g('e')
def _(p):
    s, t = p.s * 1.03, p.t
    W = 356 + (p.s - 76) * 1.3 + p.w
    top, b = p.x + p.ov, -p.ov
    y = p.x * .40
    return [[(W * .56, top, 180), (0, p.x * .42, -90), (W * .50, b, 0), .56, (W + 2, 84), (W - 16, 84 + p.tt), .56, (W * .57, b + t + 4, 180), (s, p.x * .44, 90), (W * .56, top - t, 0, None)],
            [(W * .54, top), (W * .56, top, None, 0), .575, (W - 8, p.x * .755, -90), .56, (W * .40, y - 4, 188), .5, (s * .5, y - 14), (s * .5, y - 14 + t * .84), .5, (W * .40, y + t * .86, 8), .56,
             (W - 8 - s * .94, p.x * .76, 90), .56, (W * .55, top - t, 180, None), (W * .54, top - t)]]


@g('r')
def _(p):
    s, t, top = p.s, p.t, p.x + p.ov
    X = s + 152 + p.w + (s - 76) * .3
    y = p.x * .52
    return [down(p, 0, 0, p.x + 6), [(s - 26, y - 30), .60, (X - 38, top, 0), .5, (X + 8, top - 10), (X - 12, top - 10 - s * .84), .5, (X - 40, top - 6 - s * .82, 180), .60, (s - 1, y - p.j * 2.2 - 20), (s - 26, y - p.j * 2.2 - 60)]]


@g('s')
def _(p):
    return roman.G['s'](p.but(w=p.w - 34))


@g('t')
def _(p):
    s, t, top = p.s, p.t, p.x
    W = s + 116 + p.w
    return [tail(p, 0, p.toe + 52), [(0, 160), (s, 160), (s, top + 118), (s - 12, top + 118), .5, (-54, top - 12, 186, None), (-54, top - t + 2), (0, top - t + 2)],
            [(s - 6, top - t + 2), (W - 14, top - t + 2), (W - 2, top), (s - 6, top)]]


@g('f')
def _(p):
    s, t = p.s, p.t
    top, d = p.asc + 8, p.desc
    W = s + 144 + p.w
    return [[(-8, top - 230, 88), .6, (W - 30, top, 0), .5, (W + 16, top - 11), (W - 6, top - 9 - s * .76), .5, (W - 36, top - t - 4, 180), .6, (s - 4, top - 240, -92), (s - 14, 40, -93), .6,
             (-104, d, 180), .5, (-150, d + 11), (-128, d + 11 + s * .74), .5, (-98, d + t + 4, 0), .6, (-18, 40, 87)],
            [(-66, p.x - t + 2), (W - 40, p.x - t + 2), (W - 28, p.x), (-66, p.x)]]


@g('k')
def _(p):
    s, t = p.s, p.t
    top = p.x + p.ov
    X = s + 218 + p.w + (s - 76) * .4
    y = p.x * .44
    a = s + 74
    return [down(p, 0, 0, p.asc),
            # the arm goes up, over, and comes back to the stem
            [(s - 26, y + 4), .58, (X - 86, top, 0), .56, (X - 6, p.x * .765, -90), .58, (a + 20, y - 34), (s - 10, y - 46), (s - 10, y - 46 + t * .9), (a - 6, y + 16), .56,
             (X - 6 - s * .92, p.x * .755, 90), .56, (X - 96, top - t, 180), .58, (s - 2, y - 26), (s - 26, y - 40)],
            # the leg leaves
            stroke((a + 6, y + 4, -70, s * .92), .60, (X - 4, b_(p) + t * .56, 0, t * 1.12), .56, (X + p.toe + 22, 52, 46, p.tt + 2))]


def b_(p):
    return -p.ov


@g('v')
def _(p):
    s, t, H = p.s, p.t, p.x
    W = 372 + p.w + (s - 76) * 1.2
    m = W * .45
    w1 = s * 1.08
    return [[(4, H), (4 + w1, H), (m + 10, 98), .5, (W - t * 1.12, H * .60, 82), .5, (W - 86, H - 30), (W - 58, H + 10), .58, (W + 4, H * .66, -92), .56, (m + s * .34, 0), (m - s * .40, 0)],
            dflag(p, 4, H, m - s * .40, 0)]


@g('w')
def _(p):
    s, t, H = p.s, p.t, p.x
    W = 570 + p.w * 1.6 + (s - 76) * 2.2
    a, b = W * .29, W * .655
    k = W * .485
    w1 = s * 1.04
    return [[(4, H), (4 + w1, H), (a + 9, 100), (k - t * .3, H - 20), (k + w1 * .72, H - 20), (b + 9, 100), .5, (W - t * 1.12, H * .60, 82), .5, (W - 86, H - 30), (W - 58, H + 10), .58, (W + 4, H * .66, -92), .56,
             (b + s * .34, 0), (b - s * .40, 0), (k + 4, 340), (a + s * .34, 0), (a - s * .40, 0)], dflag(p, 4, H, a - s * .40, 0)]


@g('x')
def _(p):
    return roman.G['x'](p.but(w=p.w - 44))


@g('z')
def _(p):
    return roman.G['z'](p.but(w=p.w - 40))

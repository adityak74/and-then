"""Drawing primitives. 1000 units per em, y up, angles in degrees (0 = right, 90 = up).

A contour is a list of points in the order the pen would travel:
    (x, y)            corner
    (x, y, a)         smooth point, travelling in direction a
    (x, y, a, b)      corner with a direction coming in (a) and going out (b); either may be None
A bare number between two points sets how full the curve between them is
(0.55 is a circle, 0.62 is squarish, 0.45 is lean).
"""
import math
import pathops

FULL = 0.575
AIM = 0.62


def u(a):
    a = math.radians(a)
    return math.cos(a), math.sin(a)


def _seg(A, B, t):
    """Curve from A to B as (c1, c2), or None for a line."""
    x0, y0, x1, y1 = A[0], A[1], B[0], B[1]
    a = A[3] if len(A) > 3 else (A[2] if len(A) > 2 else None)
    b = B[2] if len(B) > 2 else None
    if a is None and b is None:
        return None
    dx, dy = x1 - x0, y1 - y0
    L = math.hypot(dx, dy)
    if L < 1e-6:
        return None
    if a is None or b is None:
        # one end free: aim it at a point some way along the other end's direction
        if b is None:
            ux, uy = u(a)
            h = max(dx * ux + dy * uy, L * .3) * AIM
            ix, iy = x0 + ux * h, y0 + uy * h
        else:
            ux, uy = u(b)
            h = max(dx * ux + dy * uy, L * .3) * AIM
            ix, iy = x1 - ux * h, y1 - uy * h
        k = t * 1.12
        return (x0 + (ix - x0) * k, y0 + (iy - y0) * k), (x1 + (ix - x1) * k, y1 + (iy - y1) * k)
    (ax, ay), (bx, by) = u(a), u(b)
    # straight?
    if abs(ax * by - ay * bx) < 1e-4 and abs(ax * dy - ay * dx) < 1e-3 * L:
        return None
    den = ax * by - ay * bx
    if abs(den) > 1e-4:
        s = (dx * by - dy * bx) / den
        v = (ax * dy - ay * dx) / -den * -1
        # p0 + s a = p1 - v b
        v = (dx * ay - dy * ax) / -den
        if 0 < s < 4 * L and 0 < v < 4 * L:
            return (x0 + ax * s * t, y0 + ay * s * t), (x1 - bx * v * t, y1 - by * v * t)
    h = L * .42 * t / FULL
    return (x0 + ax * h, y0 + ay * h), (x1 - bx * h, y1 - by * h)


def draw(contour, pen):
    pts, tens = [], []
    for c in contour:
        if isinstance(c, (int, float)):
            tens[-1] = c
        else:
            pts.append(c)
            tens.append(FULL)
    pen.moveTo(pts[0][:2])
    n = len(pts)
    for i in range(n):
        A, B = pts[i], pts[(i + 1) % n]
        s = _seg(A, B, tens[i])
        if s is None:
            if i < n - 1:
                pen.lineTo(B[:2])
        else:
            pen.curveTo(s[0], s[1], B[:2])
    pen.closePath()


def stroke(*nodes):
    """Outline of a stroke. Node: (x, y, angle, width[, cut]) on the centre line, or a tension number.
    cut is the direction of the line across the stroke at that node (default: square to it)."""
    left, right, tl = [], [], []
    ns, ts = [], []
    for n in nodes:
        if isinstance(n, (int, float)):
            ts[-1] = n
        else:
            ns.append(n)
            ts.append(None)
    for n in ns:
        x, y, a, w = n[:4]
        cut = n[4] if len(n) > 4 and n[4] is not None else a + 90
        k = w / 2 / math.sin(math.radians(cut - a))
        cx, cy = u(cut)
        left.append((x + cx * k, y + cy * k, a))
        right.append((x - cx * k, y - cy * k, a + 180))
    out = []
    m = len(ns)
    for i in range(m):
        p = left[i]
        if i == 0:
            p = (p[0], p[1], None, p[2])
        if i == m - 1:
            p = (p[0], p[1], p[2], None)
        out.append(p)
        if i < m - 1 and ts[i]:
            out.append(ts[i])
    for i in range(m - 1, -1, -1):
        p = right[i]
        if i == m - 1:
            p = (p[0], p[1], None, p[2])
        if i == 0:
            p = (p[0], p[1], p[2], None)
        out.append(p)
        if i > 0 and ts[i - 1]:
            out.append(ts[i - 1])
    return out


def cut(c):
    """Mark a contour as taken away from what is drawn before it."""
    return ('-', c)


def _path(contour):
    p = pathops.Path()
    draw(contour, p.getPen(glyphSet=None))
    p.simplify(fix_winding=True, keep_starting_points=False)
    return p


def build(ops):
    """Add and take away a list of contours, in order, into one clean path."""
    acc = pathops.Path()
    for o in ops:
        how = pathops.PathOp.UNION
        if isinstance(o, tuple) and o and o[0] == '-':
            how, o = pathops.PathOp.DIFFERENCE, o[1]
        q = o if isinstance(o, pathops.Path) else _path(o)
        acc = pathops.op(acc, q, how, fix_winding=True)
    acc.simplify(fix_winding=True, keep_starting_points=False, clockwise=True)
    return acc


def transform(path, m):
    """m = (a, b, c, d, e, f) as in PostScript."""
    a, b, c, d, e, f = m
    q = pathops.Path()
    pen = q.getPen(glyphSet=None)
    fn = lambda pt: (a * pt[0] + c * pt[1] + e, b * pt[0] + d * pt[1] + f)
    for op, pts in path.segments:
        getattr(pen, op)(*[fn(z) for z in pts])
    if m[0] * m[3] - m[1] * m[2] < 0:
        q.simplify(fix_winding=True, clockwise=True)
    return q


def shift(path, dx, dy=0):
    return transform(path, (1, 0, 0, 1, dx, dy))


# ---- finishing ---------------------------------------------------------------------------------

def _loops(path):
    """[[(p0, p1), (p0, c1, c2, p3), ...], ...]"""
    out, cur, start, last = [], [], None, None
    for op, pts in path.segments:
        if op == 'moveTo':
            cur, start, last = [], pts[0], pts[0]
        elif op == 'lineTo':
            if math.dist(last, pts[0]) > .01:
                cur.append((last, pts[0]))
            last = pts[0]
        elif op == 'curveTo':
            cur.append((last,) + tuple(pts))
            last = pts[-1]
        elif op == 'qCurveTo':
            a, b = pts
            cur.append((last, tuple(last[i] + 2 / 3 * (a[i] - last[i]) for i in (0, 1)), tuple(b[i] + 2 / 3 * (a[i] - b[i]) for i in (0, 1)), b))
            last = b
        else:
            if math.dist(last, start) > .01:
                cur.append((last, start))
            if len(cur) > 1:
                out.append(cur)
    return out


def _tan(s, end):
    pts = s if not end else s[::-1]
    for q in pts[1:]:
        d = math.dist(pts[0], q)
        if d > .05:
            v = ((q[0] - pts[0][0]) / d, (q[1] - pts[0][1]) / d)
            return v if not end else (-v[0], -v[1])
    return 1, 0


def _len(s):
    return math.dist(s[0], s[-1])


def _split(s, t):
    if len(s) == 2:
        m = tuple(s[0][i] + (s[1][i] - s[0][i]) * t for i in (0, 1))
        return (s[0], m), (m, s[1])
    L = lambda a, b: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
    a, b, c = L(s[0], s[1]), L(s[1], s[2]), L(s[2], s[3])
    d, e = L(a, b), L(b, c)
    f = L(d, e)
    return (s[0], a, d, f), (f, e, c, s[3])


def _extrema(s):
    if len(s) == 2:
        return [s]
    ts = set()
    for i in (0, 1):
        a = -s[0][i] + 3 * s[1][i] - 3 * s[2][i] + s[3][i]
        b = 2 * (s[0][i] - 2 * s[1][i] + s[2][i])
        c = s[1][i] - s[0][i]
        if abs(a) < 1e-6:
            r = [-c / b] if abs(b) > 1e-6 else []
        else:
            q = b * b - 4 * a * c
            r = [(-b + z * math.sqrt(q)) / (2 * a) for z in (1, -1)] if q > 0 else []
        ts.update(x for x in r if .06 < x < .94)
    out, last = [], 0
    for t in sorted(ts):
        if t - last < .05:
            continue
        a, s = _split(s, (t - last) / (1 - last))
        out.append(a)
        last = t
    return out + [s]


def finish(path, soft=0):
    """Points at the extremes, no crumbs, and convex corners eased by `soft` units, as ink would."""
    q = pathops.Path()
    pen = q.getPen(glyphSet=None)
    for loop in _loops(path):
        area = sum(s[0][0] * s[-1][1] - s[-1][0] * s[0][1] for s in loop)
        # drop crumbs left by the union
        segs = [s for s in loop if _len(s) > 1.2 or len(s) == 4 and _len(s) > .8]
        if len(segs) < 2 or (abs(area) < 60):
            continue
        fixed = []
        for i, s in enumerate(segs):
            prev = segs[i - 1][-1]
            if math.dist(prev, s[0]) > .001:
                s = (prev,) + tuple(s[1:])
            fixed.append(s)
        # join straight runs
        segs = []
        for s in fixed:
            if segs and len(s) == 2 and len(segs[-1]) == 2:
                a, b = _tan(segs[-1], True), _tan(s, False)
                if abs(a[0] * b[1] - a[1] * b[0]) < .004 and a[0] * b[0] + a[1] * b[1] > 0:
                    segs[-1] = (segs[-1][0], s[1])
                    continue
            segs.append(s)
        segs = [x for s in segs for x in _extrema(s)]
        n = len(segs)
        if soft:
            cutb, cute = [0] * n, [0] * n
            for i in range(n):
                A, B = segs[i - 1], segs[i]
                a, b = _tan(A, True), _tan(B, False)
                cr, dt = a[0] * b[1] - a[1] * b[0], a[0] * b[0] + a[1] * b[1]
                turn = math.degrees(math.atan2(cr, dt))
                if turn < -24:            # convex, since outer contours run clockwise
                    r = min(soft * min(1.25, max(.75, abs(turn) / 90)), _len(A) * .3, _len(B) * .3)
                    if r > 1:
                        cute[i - 1], cutb[i] = r, r
            new = []
            for i, s in enumerate(segs):
                L = _len(s)
                if cutb[i]:
                    k = cutb[i] / L if len(s) == 2 else cutb[i] / max(3 * math.dist(s[0], s[1]), L)
                    s = _split(s, min(k, .4))[1]
                if cute[i]:
                    k = cute[i] / L if len(s) == 2 else cute[i] / max(3 * math.dist(s[2], s[3]), L)
                    s = _split(s, 1 - min(k, .4))[0]
                new.append((s, segs[i][-1] if cute[i] else None))
            pen.moveTo(new[0][0][0])
            for i, (s, corner) in enumerate(new):
                pen.lineTo(s[1]) if len(s) == 2 else pen.curveTo(*s[1:])
                if corner:
                    e, f = s[-1], new[(i + 1) % n][0][0]
                    m = lambda z: (z[0] + (corner[0] - z[0]) * .62, z[1] + (corner[1] - z[1]) * .62)
                    pen.curveTo(m(e), m(f), f)
        else:
            pen.moveTo(segs[0][0])
            for s in segs:
                pen.lineTo(s[1]) if len(s) == 2 else pen.curveTo(*s[1:])
        pen.closePath()
    return q

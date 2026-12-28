"""OpenType features, written out as Adobe feature code."""
import charset
import extra
import spacing
import unicodedata


def text(f, st, kern, K, slant, pivot):
    o = ['languagesystem DFLT dflt;', 'languagesystem latn dflt;'] + ['languagesystem latn %s;' % l for l in ('TRK', 'AZE', 'CRT', 'KAZ', 'TAT', 'ROM', 'MOL', 'CAT', 'VIT')]
    N = extra.FNAME
    have = set(f.shape) | set(f.comp)
    q = lambda v: int(round(v * K))
    at = lambda x, y: '<anchor %d %d>' % (q(x + y * slant - pivot), q(y))
    mat = lambda x, y: '<anchor %d %d>' % (q(x + y * slant - pivot), q(y))

    o.append('@DIG=[%s];' % ' '.join(N))
    for s in ('osf', 'tf', 'osf.tf', 'numr', 'dnom', 'sups', 'subs'):
        o.append('@%s=[%s];' % (s.replace('.', '_').upper(), ' '.join('%s.%s' % (n, s) for n in N)))
    case = sorted(n for n in have if n.endswith('.case'))
    # accents over i and j replace the dot
    JOIN = ('cedilla', 'ogonek', 'horn')
    ups = [n for n in charset.COMB.values() if n in f.shape and n not in charset.BELOW and n not in JOIN]
    comp = charset.composed()
    fuse = ['sub %s %s by %s;' % (d[0], d[1], nm(ch)) for ch, d in sorted(comp.items()) if len(d) == 2 and d[1] in JOIN and nm(ch) in have]
    o.append('@UP=[%s];' % ' '.join(ups))
    o.append("feature ccmp { lookup FUSE { %s } FUSE; lookup DOT { sub i' @UP by dotlessi; sub j' @UP by dotlessj; } DOT; } ccmp;" % ' '.join(fuse))
    o.append('feature locl { script latn; language ROM exclude_dflt; lookup RO { sub uni015E by uni0218; sub uni015F by uni0219; sub uni0162 by uni021A; sub uni0163 by uni021B; } RO; language MOL exclude_dflt; lookup RO; } locl;'
             .replace('uni015E', nm('Ş')).replace('uni015F', nm('ş')).replace('uni0162', nm('Ţ')).replace('uni0163', nm('ţ')).replace('uni0218', nm('Ș')).replace('uni0219', nm('ș')).replace('uni021A', nm('Ț')).replace('uni021B', nm('ț')))
    o.append("feature frac { lookup FR1 { sub slash by fraction; } FR1; lookup FR2 { sub @DIG by @NUMR; } FR2; lookup FR3 { sub [fraction @DNOM] @NUMR' by @DNOM; } FR3; } frac;")
    o.append('feature numr { sub @DIG by @NUMR; } numr; feature dnom { sub @DIG by @DNOM; } dnom;')
    o.append('feature sups { sub @DIG by @SUPS; } sups; feature subs { sub @DIG by @SUBS; } subs; feature sinf { sub @DIG by @SUBS; } sinf;')
    o.append('feature onum { sub @DIG by @OSF; sub @TF by @OSF_TF; } onum;')
    o.append('feature lnum { sub @OSF by @DIG; sub @OSF_TF by @TF; } lnum;')
    o.append('feature tnum { sub @DIG by @TF; sub @OSF by @OSF_TF; } tnum;')
    o.append('feature pnum { sub @TF by @DIG; sub @OSF_TF by @OSF; } pnum;')
    o.append("feature ordn { sub @DIG [a A]' by ordfeminine; sub @DIG [o O]' by ordmasculine; } ordn;")
    o.append('feature case { sub [%s] by [%s]; } case;' % (' '.join(n[:-5] for n in case), ' '.join(case)))

    # kerning
    inherit = {}
    for ch in f.cmap:
        d = unicodedata.normalize('NFD', chr(ch))
        if len(d) > 1 and ch > 0xBF:
            inherit.setdefault(d[0], []).append(f.cmap[ch])
    done1, done2 = {}, {}
    def cls(tbl, seen):
        r = {}
        for k, v in tbl.items():
            m = []
            for n in v.split():
                for x in [n] + sorted(set(inherit.get(n, []))):
                    if x in have and x not in seen:
                        seen[x] = 1
                        m.append(x)
                        if x + '.case' in have:
                            m.append(x + '.case')
            r[k] = m
        return r
    c1, c2 = cls(spacing.FIRST, done1), cls(spacing.SECOND, done2)
    # letters with a raised comma or a tall accent keep their distance on the right
    apart = [nm(c) for c in 'ďľť'] + [nm('Ľ')]
    for m in c1.values():
        m[:] = [n for n in m if n not in apart]
    wide = [nm(c) for c in 'ĭīĩïîǐ' if nm(c) in have]
    used1 = sorted({a for a, _ in kern})
    used2 = sorted({b for _, b in kern})
    for a in used1:
        o.append('@L_%s=[%s];' % (a, ' '.join(c1[a])))
    for b in used2:
        o.append('@R_%s=[%s];' % (b, ' '.join(c2[b])))
    o.append('feature kern {')
    acc = ' '.join(n for n in wide)
    if acc:
        for a in 'TVWYF':
            o.append(' enum pos @L_%s [%s] %d;' % (a, acc, q(-6)))
        o.append(' enum pos @L_f [%s] %d;' % (acc, q(34)))
    r_after = [nm(c) for c in 'ďľ']
    o.append(' enum pos [%s] [b h k l quoteright quotedblright exclam question parenright] %d;' % (' '.join(r_after), q(30)))
    for (a, b), v in sorted(kern.items()):
        o.append(' pos @L_%s @R_%s %d;' % (a, b, q(v)))
    o.append('} kern;')

    # accents typed as separate characters
    up = [n for n in ups if n not in ('horn', 'cedilla', 'ogonek')]
    dn = [n for n in sorted(charset.BELOW) if n in f.shape] + ['cedilla', 'ogonek']
    for n in up:
        o.append('markClass %s %s @TOP;' % (n, mat(0, st.x)))
    for n in dn:
        o.append('markClass %s %s @BOT;' % (n, mat(0, 0)))
    o.append('feature mark {')
    o.append(' lookup M1 {')
    bases = [n for n in f.anchor if n in have]
    for n in sorted(bases):
        a = f.anchor[n]
        o.append('  pos base %s %s mark @TOP %s mark @BOT;' % (n, at(*a['top']), at(*a['bottom'])))
    for ch in sorted(charset.composed()):
        d = charset.composed()[ch]
        n = nm(ch)
        if n in have and n not in bases and d[0] in f.anchor and len(d) == 2 and d[1] != 'caronalt':
            a = f.anchor[d[0]]
            lift = 0 if d[1] in charset.BELOW else {'circumflexcomb': 132, 'brevecomb': 108, 'ringcomb': 168}.get(d[1], 120)
            o.append('  pos base %s %s mark @TOP %s mark @BOT;' % (n, at(a['top'][0], a['top'][1] + lift), at(a['bottom'][0], a['bottom'][1] - (0 if d[1] not in charset.BELOW else 110))))
    o.append(' } M1;')
    o.append('} mark;')
    o.append('feature mkmk {')
    for n in up:
        o.append(' pos mark %s %s mark @TOP;' % (n, mat(0, st.x + {'circumflexcomb': 132, 'brevecomb': 108, 'ringcomb': 168}.get(n, 120))))
    o.append('} mkmk;')
    allm = up + dn + ['horn']
    o.append('table GDEF { GlyphClassDef , , [%s], ; } GDEF;' % ' '.join(allm))
    return '\n'.join(o)


def nm(ch):
    from compile import uname
    return uname(ch)

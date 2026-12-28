"""What the font covers, and how accented letters are put together."""
import unicodedata

NAMES = {
    'ae': 0xE6, 'oe': 0x153, 'AE': 0xC6, 'OE': 0x152, 'oslash': 0xF8, 'Oslash': 0xD8, 'dcroat': 0x111, 'Dcroat': 0x110, 'hbar': 0x127, 'Hbar': 0x126,
    'Eth': 0xD0, 'eth': 0xF0, 'thorn': 0xFE, 'Thorn': 0xDE, 'lslash': 0x142, 'Lslash': 0x141, 'tbar': 0x167, 'Tbar': 0x166, 'eng': 0x14B, 'Eng': 0x14A,
    'germandbls': 0xDF, 'uni1E9E': 0x1E9E, 'longs': 0x17F, 'florin': 0x192, 'schwa': 0x259, 'uni018F': 0x18F, 'kgreenlandic': 0x138, 'dotlessi': 0x131, 'dotlessj': 0x237,
    'period': 46, 'comma': 44, 'ellipsis': 0x2026, 'colon': 58, 'semicolon': 59, 'periodcentered': 0xB7, 'bullet': 0x2022, 'exclam': 33, 'question': 63,
    'quoteright': 0x2019, 'quoteleft': 0x2018, 'quotedblright': 0x201D, 'quotedblleft': 0x201C, 'quotesinglbase': 0x201A, 'quotedblbase': 0x201E,
    'quotesingle': 39, 'quotedbl': 34, 'minute': 0x2032, 'second': 0x2033, 'guilsinglright': 0x203A, 'guilsinglleft': 0x2039, 'guillemotright': 0xBB, 'guillemotleft': 0xAB,
    'hyphen': 45, 'uni2011': 0x2011, 'uni00AD': 0xAD, 'endash': 0x2013, 'emdash': 0x2014, 'horizontalbar': 0x2015, 'underscore': 95,
    'parenleft': 40, 'parenright': 41, 'bracketleft': 91, 'bracketright': 93, 'braceleft': 123, 'braceright': 125, 'slash': 47, 'backslash': 92, 'fraction': 0x2044, 'bar': 124, 'brokenbar': 0xA6,
    'ampersand': 38, 'at': 64, 'section': 0xA7, 'dagger': 0x2020, 'daggerdbl': 0x2021, 'paragraph': 0xB6, 'asterisk': 42, 'uni2042': 0x2042, 'numbersign': 35, 'percent': 37, 'perthousand': 0x2030, 'degree': 0xB0,
    'plus': 43, 'minus': 0x2212, 'equal': 61, 'notequal': 0x2260, 'multiply': 0xD7, 'divide': 0xF7, 'plusminus': 0xB1, 'less': 60, 'greater': 62, 'lessequal': 0x2264, 'greaterequal': 0x2265,
    'asciitilde': 126, 'approxequal': 0x2248, 'logicalnot': 0xAC, 'asciicircum': 94, 'infinity': 0x221E, 'arrowright': 0x2192, 'arrowleft': 0x2190, 'arrowup': 0x2191, 'arrowdown': 0x2193,
    'dollar': 36, 'cent': 0xA2, 'Euro': 0x20AC, 'sterling': 0xA3, 'yen': 0xA5, 'uni20B9': 0x20B9, 'uni20BA': 0x20BA, 'uni20BD': 0x20BD, 'uni20AB': 0x20AB, 'uni20A9': 0x20A9, 'currency': 0xA4,
    'copyright': 0xA9, 'registered': 0xAE, 'trademark': 0x2122, 'ordfeminine': 0xAA, 'ordmasculine': 0xBA, 'uni2116': 0x2116, 'uni2713': 0x2713,
}

COMB = {0x300: 'gravecomb', 0x301: 'acutecomb', 0x302: 'circumflexcomb', 0x303: 'tildecomb', 0x304: 'macroncomb', 0x306: 'brevecomb', 0x307: 'dotaccentcomb', 0x308: 'dieresiscomb',
        0x309: 'hookcomb', 0x30A: 'ringcomb', 0x30B: 'hungarumlautcomb', 0x30C: 'caroncomb', 0x323: 'dotbelowcomb', 0x326: 'commabelowcomb', 0x331: 'macronbelowcomb',
        0x327: 'cedilla', 0x328: 'ogonek', 0x31B: 'horn'}
BELOW = {'dotbelowcomb', 'commabelowcomb', 'macronbelowcomb'}

# spacing accents
SPACING = {0x60: 'gravecomb', 0xB4: 'acutecomb', 0x2C6: 'circumflexcomb', 0x2DC: 'tildecomb', 0xAF: 'macroncomb', 0x2D8: 'brevecomb', 0x2D9: 'dotaccentcomb', 0xA8: 'dieresiscomb', 0x2DA: 'ringcomb', 0x2DD: 'hungarumlautcomb', 0x2C7: 'caroncomb', 0xB8: 'cedilla', 0x2DB: 'ogonek'}

EXTRA = 'ƠơƯưȘșȚțǍǎǏǐǑǒǓǔǗǘǙǚǛǜǕǖǢǣǦǧǨǩǪǫǰǴǵǸǹǺǻǼǽǾǿȀȁȂȃȦȧȲȳḂḃḊḋḌḍḞḟḠḡḢḣḤḥḪḫḰḱḲḳḶḷḺḻṀṁṂṃṄṅṆṇṈṉṖṗṘṙṚṛṞṟṠṡṢṣṪṫṬṭṮṯẀẁẂẃẄẅẈẉẎẏẐẑẒẓẔẕẖẗẘẙ'


def composed():
    """char -> [base, mark, mark...] for every accented letter we make."""
    chars = [chr(c) for c in list(range(0xC0, 0x180)) + list(range(0x1EA0, 0x1EFA))] + list(EXTRA)
    out = {}
    for ch in chars:
        d = unicodedata.normalize('NFD', ch)
        if len(d) < 2:
            continue
        marks = [ord(c) for c in d[1:]]
        if any(m not in COMB for m in marks):
            continue
        out[ch] = [d[0]] + [COMB[m] for m in marks]
    # Baltic letters are encoded with a cedilla but written with a comma
    for ch in 'ĢģĶķĻļŅņŖŗ':
        out[ch] = [out[ch][0], 'commabelowcomb' if ch != 'ģ' else 'commaabove']
    for ch in 'ďľťĽ':
        out[ch] = [out[ch][0], 'caronalt']
    return out

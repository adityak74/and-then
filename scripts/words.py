#!/usr/bin/env python3
"""Builds Resources/Words/words.sqlite from the Open English WordNet JSON release.
Usage: python3 -I scripts/words.py <folder with entries-*.json> Resources/Words/words.sqlite
Source: https://github.com/globalwordnet/english-wordnet/releases (2026-edition, english-wordnet-2026-json.zip)"""
import glob, json, os, sqlite3, sys
src, out = sys.argv[1], sys.argv[2]
files = glob.glob(src + '/**/*.json', recursive=True)
load = lambda f: json.load(open(f, encoding='utf-8'))
entries, syn = {}, {}
for f in sorted(files):
    b = os.path.basename(f)
    if b.startswith('entries-'): entries.update(load(f))
    elif b.split('.')[0] in ('noun', 'verb', 'adj', 'adv'): syn.update(load(f))
num = {k: i + 1 for i, k in enumerate(sorted(syn))}
owner = {s['id']: w for w, ps in entries.items() for p in ps.values() for s in p.get('sense', [])}
text = lambda x: x if isinstance(x, str) else x.get('text', '')
if os.path.exists(out): os.remove(out)
db = sqlite3.connect(out)
db.executescript('''pragma page_size=4096;
create table syn(id integer primary key, def text, ex text, members text, broader integer, near text);
create table sense(word text collate nocase, shown text, pos text, rank integer, syn integer, ant text, primary key(word, pos, rank, shown)) without rowid;
create table form(form text collate nocase, word text, primary key(form, word)) without rowid;
create table sound(word text, pos text, ipa text, primary key(word, pos)) without rowid;''')
for k, s in syn.items():
    db.execute('insert into syn values(?,?,?,?,?,?)', (num[k], '; '.join(map(text, s.get('definition', []))),
        '\n'.join(filter(None, map(text, s.get('example', [])))), '\n'.join(s.get('members', [])),
        next((num[h] for h in s.get('hypernym', []) if h in num), None), ' '.join(str(num[h]) for h in s.get('similar', []) if h in num)))
missing = 0
for w, ps in entries.items():
    for p, e in ps.items():
        pos = p[0]; at = 100 * (int(p.split('-')[1]) - 1) if '-' in p else 0   # n-1, n-2: separate words spelled alike
        for i, s in enumerate(e.get('sense', [])):
            if s['synset'] not in num: missing += 1; continue
            ants = [owner[a] for a in s.get('antonym', []) if a in owner]
            db.execute('insert or ignore into sense values(?,?,?,?,?,?)', (w, w, pos, at + i, num[s['synset']], '\n'.join(dict.fromkeys(ants))))
        for f in e.get('form', []): db.execute('insert or ignore into form values(?,?)', (f, w))
        ipa = e.get('pronunciation', [])
        if ipa: db.execute('insert or ignore into sound values(?,?,?)', (w, pos, ipa[0]['value']))
db.commit(); db.execute('analyze'); db.execute('vacuum'); db.commit()
print(len(entries), 'words', len(syn), 'meanings', missing, 'dangling', os.path.getsize(out) // 1024, 'KB')

#!/usr/bin/env python3
"""Builds the And Then typeface from source: fonts/build.py [out-folder]"""
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, 'src'))

import compile as comp  # noqa: E402
import style  # noqa: E402

STYLES = [style.REGULAR, style.BOLD, style.ITALIC, style.BOLD_ITALIC]


def one(args):
    st, out = args
    return comp.make(st, out)


if __name__ == '__main__':
    t = time.time()
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, '..', 'Resources', 'Fonts')
    names = sys.argv[2].split(',') if len(sys.argv) > 2 else None
    os.makedirs(out, exist_ok=True)
    jobs = [(s, out) for s in STYLES if not names or s.name in names]
    if len(jobs) > 1:
        from multiprocessing import Pool
        with Pool(len(jobs)) as pool:
            for line in pool.imap(one, jobs):
                print(line)
    else:
        for j in jobs:
            print(one(j))
    print('%.1f s' % (time.time() - t))

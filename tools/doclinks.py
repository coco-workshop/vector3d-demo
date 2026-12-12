#!/usr/bin/env python3
# vector3d-demo - link the routine names in docs/DESIGN.md to their source
# Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
# SPDX-License-Identifier: GPL-3.0-or-later
"""Rewrite the routine names in the first column of docs/DESIGN.md's
routine tables as links to the line where each is defined, so that
GitHub opens the syntax-highlighted source there.

  tools/doclinks.py           update docs/DESIGN.md
  tools/doclinks.py --check   exit 1 if any link is missing or out of date

Routines are labels at the start of a line in src/main.asm and
src/modes.asm. Code that tools/gen.py writes into src/gen.asm (which is
built, not kept in the repo) links to the line of gen.py that emits it.
Run it after changing the code, before a release."""
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DOC = os.path.join(ROOT, 'docs', 'DESIGN.md')
SOURCES = ['src/main.asm', 'src/modes.asm']
# generated routines: name -> the text of the gen.py line that emits them
GENERATED = {
    'ox_cube': 'emit(f"ox_{n}")', 'ox_icosa': 'emit(f"ox_{n}")', 'ox_dodeca': 'emit(f"ox_{n}")',
}


def labels():
    where = {}
    for rel in SOURCES:
        for i, line in enumerate(open(os.path.join(ROOT, rel)), 1):
            m = re.match(r'([A-Za-z_][A-Za-z0-9_]*)\b', line)
            if m and not re.match(r'\S+\s+(equ|rmb|fcb|fdb|fcc)\b', line):
                where.setdefault(m.group(1), (rel, i))
    gen = open(os.path.join(ROOT, 'tools', 'gen.py')).read().splitlines()
    for name, text in GENERATED.items():
        for i, line in enumerate(gen, 1):
            if text in line:
                where[name] = ('tools/gen.py', i)
                break
    return where


def main():
    check = '--check' in sys.argv
    where = labels()
    doc = open(DOC).read()
    out, missing = [], []
    in_routines = False
    for line in doc.splitlines(keepends=True):
        if line.startswith('## '):
            in_routines = line.startswith('## Routines')
        if in_routines and line.startswith('| ') and not line.startswith('| Routine') \
                and not line.startswith('|---'):
            first, rest = line[1:].split('|', 1)

            def link(m):
                name = m.group(1) or m.group(2)
                if name not in where:
                    missing.append(name)
                    return '`%s`' % name
                rel, n = where[name]
                return '[`%s`](../%s#L%d)' % (name, rel, n)
            first = re.sub(r'\[`(\w+)`\]\([^)]*\)|`(\w+)`', link, first)
            line = '|' + first + '|' + rest
        out.append(line)
    new = ''.join(out)
    if missing:
        print('no source line for:', ', '.join(sorted(set(missing))))
    if check:
        if new != doc or missing:
            print('docs/DESIGN.md routine links are out of date: run tools/doclinks.py')
            sys.exit(1)
        print('docs/DESIGN.md routine links are up to date')
        return
    if new != doc:
        open(DOC, 'w').write(new)
        print('docs/DESIGN.md updated')
    else:
        print('docs/DESIGN.md already up to date')
    sys.exit(1 if missing else 0)


if __name__ == '__main__':
    main()

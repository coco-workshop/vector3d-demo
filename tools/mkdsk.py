#!/usr/bin/env python3
# vector3d-demo: write a 35-track Disk BASIC (DECB) disk image
# Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# usage: mkdsk.py OUT.dsk FILE [FILE...]   (files are stored as ML binaries,
# named after the file: VECTOR3D.BIN -> VECTOR3D BIN)
import os
import sys

SECT = 256
dsk = bytearray(b'\xff' * 35 * 18 * SECT)
def sec(t, s):
    return (t * 18 + s - 1) * SECT

fat = bytearray(256)
fat[:68] = b'\xff' * 68
free = list(range(34, 68)) + list(range(33, -1, -1))   # start next to track 17
dirent = b''

def add(name, ext, kind, data):
    global dirent
    n = len(data)
    ns = max(1, -(-n // SECT))
    ng = -(-ns // 9)
    gs = [free.pop(0) for _ in range(ng)]
    for i, g in enumerate(gs):
        t = g // 2
        t += t >= 17
        o = sec(t, 1 + (g % 2) * 9)
        chunk = data[i * 2304:(i + 1) * 2304]
        dsk[o:o + len(chunk)] = chunk
        fat[g] = gs[i + 1] if i < ng - 1 else 0xC0 + ns - 9 * (ng - 1)
    last = n - SECT * (ns - 1)
    dirent += (name.ljust(8).encode() + ext.ljust(3).encode() +
               bytes([kind, 0, gs[0], last >> 8, last & 255]) + bytes(16))

for path in sys.argv[2:]:
    base = os.path.basename(path).upper()
    name, _, ext = base.partition('.')
    add(name[:8], ext[:3], 2, open(path, 'rb').read())

dsk[sec(17, 3):sec(17, 3) + len(dirent)] = dirent
dsk[sec(17, 2):sec(17, 2) + 256] = fat
open(sys.argv[1], 'wb').write(dsk)

#!/usr/bin/env python3
# vector3d-demo: floating-point reference view of the maze, for checking
# what the CoCo draws. Casts one ray per screen column and draws the top
# and bottom of the wall it hits. Where the hit wall changes, it draws a
# vertical line. On a wall seen very side-on, the depth changes quickly from
# column to column, so this fills a wedge: that's this tool, not the demo.
#
# Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# usage: refview.py X Z YAW OUT.png
#   X, Z in world units (64 per cell), YAW in 1/256 turns, as the demo's
#   pxf/16, pzf/16 and yaw. Needs Pillow.
import ast
import math
import os
import sys

from PIL import Image

src = open(os.path.join(os.path.dirname(__file__), 'gen.py')).read()
start = src.index('MAZE = [')
MAZE = ast.literal_eval(src[start + len('MAZE = '):src.index(']', start) + 1])

def solid(i, j):
    if not (0 <= i < 16 and 0 <= j < 16):
        return True
    return MAZE[15 - j][i] == '#'

def render(px, pz, yaw):
    a = yaw * 2 * math.pi / 256
    fx, fz = math.sin(a), math.cos(a)          # forward
    rx, rz = math.cos(a), -math.sin(a)         # right
    img = Image.new('L', (256, 192), 0)
    pix = img.load()
    prev = None
    for sx in range(256):
        t = (sx + 0.5 - 128) / 128              # 90 degree field of view
        dx, dz = fx + rx * t, fz + rz * t
        i, j = int(px // 64), int(pz // 64)
        si = 1 if dx > 0 else -1
        sj = 1 if dz > 0 else -1
        tdx = abs(64 / dx) if dx else 1e9
        tdz = abs(64 / dz) if dz else 1e9
        nx = ((i + (si > 0)) * 64 - px) / dx if dx else 1e9
        nz = ((j + (sj > 0)) * 64 - pz) / dz if dz else 1e9
        while True:
            if nx < nz:
                i += si; d = nx; nx += tdx; face = ('x', i if si > 0 else i + 1)
            else:
                j += sj; d = nz; nz += tdz; face = ('z', j if sj > 0 else j + 1)
            if solid(i, j):
                break
        h = 32 * 128 / d                       # d is depth along forward
        for y in (96 - h, 96 + h):
            if 8 <= y < 184:
                pix[sx, int(y)] = 255
        if prev and (prev[0] != face or abs(prev[1] - d) > 3):
            hh = max(h, prev[2])
            for y in range(max(8, int(96 - hh)), min(184, int(96 + hh) + 1)):
                pix[sx, y] = 255
        prev = (face, d, h)
    return img

if __name__ == '__main__':
    x, z, yaw = float(sys.argv[1]), float(sys.argv[2]), int(sys.argv[3])
    render(x, z, yaw).resize((512, 384), Image.NEAREST).save(sys.argv[4])

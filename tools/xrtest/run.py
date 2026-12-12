#!/usr/bin/env python3
# vector3d-demo - run the tests in XRoar (see docs/TESTING.md)
#
# Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   run.py check [6809|6309|both]   same pixels as refs.json?
#   run.py bench [6809|6309|both]   line test, T, P and frame rates (JSON)
#   run.py pics                     the pictures in docs/images
#   run.py corners [6809|6309|both] [depth]
#                                   grid mode, every pose: corner overshoots
#                                   and gaps where lines meet
#   run.py rates [6809|6309|both] [depth]
#                                   fixed rates with text at the slowest and
#                                   random poses of a grid run (its JSON here)
#   run.py grid [6809|6309|both] [depth]
#                                   grid mode: every pose, timed, and the
#                                   pictures with the pose tables on and off
#   run.py speed [6809|6309|both]   motion per field of time at every buffer
#                                   and rate setting (must not depend on them)

import json, os, sys, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from xrtest import Demo, png

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
BUILD = os.path.join(ROOT, 'build')
DSK = os.path.join(BUILD, 'vector3d.dsk')


def cpus(arg):
    return ['6809', '6309'] if arg in (None, 'both') else [arg]


def check(cpu):
    refs = json.load(open(os.path.join(HERE, 'refs.json')))
    d = Demo(BUILD, DSK, cpu)
    try:
        got = d.hashes()
    finally:
        d.close()
    want = refs['objects'] + refs['maze_' + cpu]
    bad = [i for i, (a, b) in enumerate(zip(got, want)) if a != b]
    print('%s: %d frames, %s' % (cpu, len(got), 'all match' if not bad else 'DIFFER: %s' % bad))
    return not bad


def bench(cpu):
    d = Demo(BUILD, DSK, cpu)
    S = d.S
    R = {'cpu': cpu}
    try:
        R['lines'] = d.lines()
        R['objects'] = []
        for zoom in range(3):
            for o, name in enumerate(('cube', 'icosahedron', 'dodecahedron')):
                for e, h in ((0, 1), (0, 0), (1, 1)):
                    d.mode(2, o, e, h, nbuf=3, zoom=zoom)
                    d.wb(S['spin'], 255)
                    t = d.timing()
                    f3 = d.fps()
                    p = d.profile() if (e, h) == (0, 1) else None
                    d.mode(2, o, e, h, nbuf=2, zoom=zoom)
                    d.wb(S['spin'], 255)
                    f2 = d.fps()
                    R['objects'].append({'zoom': zoom + 1, 'object': name, 'erase': 'band' if e else 'full',
                                         'lines': 'hidden removed' if h else 'wireframe',
                                         'cycles': t, 'fps3': f3, 'fps2': f2, 'profile': p})
        R['maze'] = []
        for (x, z, y), name in ((Demo.VIEWS[0], 'start'), (Demo.VIEW2, 'cell (7,4)')):
            d.mode(3, nbuf=3)
            d.view(x, z, y)
            d.ticks(20)
            t = d.timing()
            f3 = d.fps()
            p = d.profile()
            d.mode(3, nbuf=2)
            d.view(x, z, y)
            f2 = d.fps()
            R['maze'].append({'view': name, 'cycles': t, 'fps3': f3, 'fps2': f2, 'profile': p})
    finally:
        d.close()
    return R


def grid(cpu, out, depth=7):
    """Grid mode, every pose: cycles per frame (T) with the pose tables,
    and the picture with the tables on and off (must be the same)."""
    d = Demo(BUILD, DSK, cpu)
    S = d.S
    rows = []
    try:
        d.wb(S['gmode'], 255)
        d.wb(S['maxd'], depth)
        d.mode(3, nbuf=3)
        poses = d.grid_poses()
        for n, (x, z, y) in enumerate(poses):
            d.wb(S['gready'], 1)
            d.set_pose(x, z, y)
            d.settle()
            on = d.maze_crc()
            t = d.timing()
            d.wb(S['gready'], 0)
            d.settle()
            off = d.maze_crc()
            rows.append({'x': x, 'z': z, 'yaw': y, 'cycles': t, 'same': on == off})
            if n % 100 == 0:
                print('%s: %d/%d' % (cpu, n, len(poses)), file=sys.stderr, flush=True)
    finally:
        d.close()
    json.dump(rows, open(out, 'w'))
    worst = max(rows, key=lambda r: r['cycles'])
    diff = [r for r in rows if not r['same']]
    F = 29868
    v = sorted(r['cycles'] for r in rows)
    print('%s depth %d: %d poses, median %d, worst %d cycles per frame at %s; '
          'fit 3 fields %.1f%%, 2 fields %.1f%%; pictures differing: %d'
          % (cpu, depth, len(rows), v[len(v) // 2], worst['cycles'], (worst['x'], worst['z'], worst['yaw']),
             100 * sum(c <= 3 * F for c in v) / len(v), 100 * sum(c <= 2 * F for c in v) / len(v), len(diff)))
    return rows


def corner_faults(fb):
    """Where lines meet the maze's vertical corner lines (runs of 6 or
    more lit pixels in one column), look at the rows away from the run's
    ends (3 rows at each end are skipped, where wall lines legitimately
    meet it from both sides). There only lines seen through the opening
    should touch it, and from one side. Overshoot: lit pixels on both
    sides of the corner line in the same row (+-1). Gap: a line that
    stops one pixel short (nothing next to the corner, then two lit
    pixels in the same row); steep lines leaving a corner are not
    counted. A heuristic: it can miss faults and can flag lines that
    meet correctly, so flagged poses are looked at before calling them
    faults."""
    W, H = 256, 192
    on = lambda x, y: 0 <= x < W and 8 <= y < 184 and fb[y * 32 + x // 8] & (0x80 >> (x % 8))
    over = gap = 0
    where = []
    for v in range(W):
        y = 8
        while y < 184:
            if not on(v, y):
                y += 1
                continue
            y0 = y
            while y < 184 and on(v, y):
                y += 1
            y1 = y - 1
            if y1 - y0 < 5:
                continue
            for r in range(y0 + 3, y1 - 2):
                if on(v - 1, r) or on(v + 1, r):
                    if (on(v - 1, r - 1) and on(v - 1, r + 1)) or (on(v + 1, r - 1) and on(v + 1, r + 1)):
                        continue        # another vertical line next to it
                L = any(on(v - 1, r + k) for k in (-1, 0, 1))
                R = any(on(v + 1, r + k) for k in (-1, 0, 1))
                if L and R:
                    over += 1
                    where.append(('over', v, r))
                for s in (-1, 1):
                    if not any(on(v + s, r + k) for k in (-1, 0, 1)) and on(v + 2 * s, r) \
                            and on(v + 3 * s, r) \
                            and not any(on(v + 2 * s, r + k) for k in (-2, 2)):
                        gap += 1
                        where.append(('gap', v, r))
    return over, gap, where


def corners(cpu, depth, out):
    """Grid mode, every pose: count corner overshoots and gaps."""
    d = Demo(BUILD, DSK, cpu)
    S = d.S
    rows = []
    try:
        d.wb(S['gmode'], 255)
        d.wb(S['maxd'], depth)
        d.mode(3, nbuf=3)
        poses = d.grid_poses()
        for n, (x, z, y) in enumerate(poses):
            d.set_pose(x, z, y)
            d.settle()
            fb = d.fb()
            o, g, w = corner_faults(fb)
            rows.append({'x': x, 'z': z, 'yaw': y, 'over': o, 'gap': g, 'where': w})
            if n % 500 == 0:
                print('%s: %d/%d' % (cpu, n, len(poses)), file=sys.stderr, flush=True)
    finally:
        d.close()
    json.dump(rows, open(out, 'w'))
    print('%s depth %d: %d poses; overshoots %d in %d poses; gaps %d in %d poses'
          % (cpu, depth, len(rows), sum(r['over'] for r in rows), sum(1 for r in rows if r['over']),
             sum(r['gap'] for r in rows), sum(1 for r in rows if r['gap'])))
    return rows


def rates(cpu, sweep, out, depth=4, n=30):
    """Fixed frame rates with the text drawn, as the program runs: frames
    late over 240 fields at the n slowest poses of a grid sweep (its JSON)
    and n random ones, at each rate fast enough to be worth trying."""
    import random
    rows = json.load(open(sweep))
    slow = sorted(rows, key=lambda r: -r['cycles'])[:n]
    rnd = random.Random(1).sample(rows, n)
    want = {'6809': (4, 3), '6309': (3, 2)}[cpu]      # 15/20 fps, 20/30 fps
    names = {2: 30, 3: 20, 4: 15}
    d = Demo(BUILD, DSK, cpu)
    S = d.S
    res = []
    try:
        d.wb(S['gmode'], 255)
        d.wb(S['maxd'], depth)
        for fr in want:
            d.mode(3, nbuf=3, frate=fr)
            for label, poses in (('slowest', slow), ('random', rnd)):
                frames = late = 0
                for r in poses:
                    d.set_pose(r['x'], r['z'], r['yaw'])
                    d.settle()
                    d.fps()
                    frames += d.last_frames
                    late += d.last_late
                res.append({'fps': names[fr], 'poses': label, 'frames': frames, 'late': late})
                print('%s depth %d, %d fps, %d %s poses: %d of %d frames late'
                      % (cpu, depth, names[fr], n, label, late, frames), flush=True)
    finally:
        d.close()
    json.dump(res, open(out, 'w'))


# Expected motion per 60 Hz field (v1.0.0): (what, per field, tolerance)
SPEEDS = {'spin': 2.0, 'steer': -3.0, 'turn': 1.5, 'walk': 4 * 127 / 32, 'grid': 4.0}


def speed(cpu):
    """Hold keys (by setting their bits just before the movement code) and
    measure how far things move per field of time, at two and three buffers
    and free, 30, 20 and 15 fps. spin/steer: object angle; turn: smooth yaw
    (with its fraction byte); walk: z in 1/16 units along +z, divided by the
    fields (dt) the frames used; grid: yaw of grid turns. Returns failures."""
    d = Demo(BUILD, DSK, cpu)
    S, r = d.S, d.r
    bad = 0
    try:
        for kind, fields in (('spin', 360), ('steer', 360), ('turn', 360), ('walk', 60), ('grid', 360)):
            for nb in (3, 2):
                for rate in (0, 2, 3, 4):
                    if kind in ('spin', 'steer'):
                        d.mode(2, 0, 0, 1, nbuf=nb, frate=rate)
                        d.wb(S['spin'], 255 if kind == 'spin' else 0)
                        hook, get, mask = S['steer'], lambda: d.rd(S['anga']), 0xFF
                    else:
                        d.wb(S['gmode'], 255 if kind == 'grid' else 0)
                        d.mode(3, nbuf=nb, frate=rate)
                        d.view(96 * 16, 96 * 16, 0)      # cell (1,1), facing +z
                        d.wb(S['yawf'], 0)
                        hook = S['gridcam'] if kind == 'grid' else S['movecam']
                        if kind == 'walk':
                            get, mask = (lambda: d.w(S['pzf'])), 0xFFFF
                        else:
                            get, mask = (lambda: d.w(S['yaw'])), 0xFFFF   # yaw:yawf
                    key = {'steer': (5, 8), 'turn': (6, 8), 'grid': (6, 8), 'walk': (3, 8)}.get(kind)
                    d.ticks(30)
                    r.stop()
                    r.cmd('Z0,%x,1' % hook)
                    t0 = prev = None
                    moved = 0
                    dts = []
                    while True:
                        r._pkt('c'); r._read(); r.running = False
                        if key:
                            d.wb(S['keys'] + key[0], d.rd(S['keys'] + key[0]) | key[1])
                        t, v = d.w(S['tick']), get()
                        dts.append(d.rd(S['dt']))
                        if t0 is None:
                            t0, prev = t, v
                            continue
                        dv = (v - prev) & mask
                        if dv > mask // 2:
                            dv -= mask + 1
                        moved += dv
                        prev = v
                        if (t - t0) & 0xFFFF >= fields:
                            break
                    r.cmd('z0,%x,1' % hook)
                    if kind in ('turn', 'grid'):
                        moved /= 256                         # yaw:yawf -> yaw steps
                    per = moved / sum(dts[:-1])              # the moves used these dts
                    want = SPEEDS[kind]
                    ok = abs(per - want) <= 0.02 * abs(want)
                    bad += not ok
                    print('%s %-5s %d buffers, rate %-4s %8.3f a field (want %.3f) %s'
                          % (cpu, kind, nb, ['free', '', '30', '20', '15'][rate], per, want,
                             'ok' if ok else 'WRONG'), flush=True)
    finally:
        d.close()
    return bad


def pics():
    out = os.path.join(ROOT, 'docs', 'images')
    for cpu in ('6809', '6309'):
        d = Demo(BUILD, DSK, cpu)
        S = d.S
        try:
            if cpu == '6309':
                d.mode(0)
                d.ticks(30)
                png(d.fb(), os.path.join(out, 'menu.png'))
            d.lines()
            d.ticks(30)
            png(d.fb(), os.path.join(out, 'lines.png' if cpu == '6809' else 'lines-6309.png'))
            if cpu == '6809':
                continue
            for name, o, h, a, b, z in (('cube', 0, 1, 32, 40, 0), ('dodeca', 2, 1, 90, 200, 0),
                                        ('dodeca-wire', 2, 0, 90, 200, 0), ('zoom3', 0, 1, 32, 40, 2)):
                d.mode(2, o, 0, h, nbuf=3, zoom=z)
                d.pose(a, b)
                d.ticks(20)
                d.timing()
                d.ticks(300)
                png(d.fb(), os.path.join(out, name + '.png'))
            d.mode(3, nbuf=3)
            d.view(*Demo.VIEW2)
            d.ticks(30)
            d.timing()
            d.ticks(300)
            png(d.fb(), os.path.join(out, 'maze.png'))
            d.mode(2, 0, 0, 1, nbuf=3)
            d.pose(32, 40)
            d.ticks(20)
            d.profile()
            d.ticks(300)
            png(d.fb(), os.path.join(out, 'profile.png'))
            d.wb(S['helpfor'], 2)               # the objects' help page (H)
            d.mode(4)
            png(d.fb(), os.path.join(out, 'help.png'))
            d.wb(S['gmode'], 255)               # grid mode, depth 4, 20 fps
            d.wb(S['maxd'], 4)
            d.mode(3, nbuf=3, frate=3)
            d.set_pose(7 * 64 + 32, 4 * 64 + 32, 192)
            d.settle()
            d.timing()
            d.ticks(300)
            png(d.fb(), os.path.join(out, 'grid.png'))
        finally:
            d.close()
    print('pictures written to', out)


if __name__ == '__main__':
    what = sys.argv[1] if len(sys.argv) > 1 else 'check'
    arg = sys.argv[2] if len(sys.argv) > 2 else None
    t = time.time()
    if what == 'check':
        ok = all([check(c) for c in cpus(arg)])
        sys.exit(0 if ok else 1)
    elif what == 'bench':
        print(json.dumps([bench(c) for c in cpus(arg)], indent=1))
    elif what == 'pics':
        pics()
    elif what == 'corners':
        depth = int(sys.argv[3]) if len(sys.argv) > 3 else 7
        for c in cpus(sys.argv[2] if len(sys.argv) > 2 else '6809'):
            corners(c, depth, 'corners-%s-d%d.json' % (c, depth))
    elif what == 'rates':
        depth = int(sys.argv[3]) if len(sys.argv) > 3 else 4
        for c in cpus(sys.argv[2] if len(sys.argv) > 2 else '6809'):
            rates(c, 'grid-%s-d%d.json' % (c, depth), 'rates-%s-d%d.json' % (c, depth), depth)
    elif what == 'speed':
        sys.exit(1 if sum(speed(c) for c in cpus(arg)) else 0)
    elif what == 'grid':
        depth = int(sys.argv[3]) if len(sys.argv) > 3 else 7
        for c in cpus(arg):
            grid(c, 'grid-%s-d%d.json' % (c, depth), depth)
    else:
        sys.exit(__doc__ or 'usage: run.py check|bench|pics [6809|6309|both]')
    print('(%.0f s)' % (time.time() - t), file=sys.stderr)

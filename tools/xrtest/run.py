#!/usr/bin/env python3
# vector3d-demo - run the tests in XRoar (see docs/TESTING.md)
#
# Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
#   run.py check [6809|6309|both]   same pixels as refs.json?
#   run.py bench [6809|6309|both]   line test, T, P and frame rates (JSON)
#   run.py pics                     the pictures in docs/images
#   run.py grid [6809|6309|both] [depth]
#                                   grid mode: every pose, timed, and the
#                                   pictures with the pose tables on and off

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
        for o, name in enumerate(('cube', 'icosahedron', 'dodecahedron')):
            for e, h in ((0, 1), (0, 0), (1, 1)):
                d.mode(2, o, e, h, nbuf=3)
                d.wb(S['spin'], 255)
                t = d.timing()
                f3 = d.fps()
                p = d.profile() if (e, h) == (0, 1) else None
                d.mode(2, o, e, h, nbuf=2)
                d.wb(S['spin'], 255)
                f2 = d.fps()
                R['objects'].append({'object': name, 'erase': 'band' if e else 'full',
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
            for name, o, h, a, b in (('cube', 0, 1, 32, 40), ('dodeca', 2, 1, 90, 200),
                                     ('dodeca-wire', 2, 0, 90, 200)):
                d.mode(2, o, 0, h, nbuf=3)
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
            d.wb(S['helpfor'], 2)               # the objects' help page (K)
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
    elif what == 'grid':
        depth = int(sys.argv[3]) if len(sys.argv) > 3 else 7
        for c in cpus(arg):
            grid(c, 'grid-%s-d%d.json' % (c, depth), depth)
    else:
        sys.exit(__doc__ or 'usage: run.py check|bench|pics [6809|6309|both]')
    print('(%.0f s)' % (time.time() - t), file=sys.stderr)

# vector3d-demo - test harness: runs the program in XRoar and drives it
# through XRoar's GDB target (memory, registers and breakpoints).
#
# Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Needs: XRoar 1.13 or later built with its GDB target (the default), and
# the CoCo 3 ROMs (coco3.rom, disk11.rom), which are not included.
#   XROAR      path of the xroar binary            (default: xroar)
#   XROAR_ROMS directory holding the ROM images    (default: ./roms)

import os, re, socket, subprocess, time, zlib

XROAR = os.environ.get('XROAR', 'xroar')
ROMS = os.environ.get('XROAR_ROMS', 'roms')


class RSP:
    """Minimal GDB remote-serial-protocol client."""

    def __init__(self, port, host='127.0.0.1'):
        for _ in range(100):
            try:
                self.k = socket.create_connection((host, port))
                break
            except OSError:
                time.sleep(0.1)
        else:
            raise RuntimeError('XRoar GDB target not reachable on port %d' % port)
        self.k.settimeout(20)
        self.buf = b''
        self.running = False
        self.k.sendall(b'+')
        self.cmd('?')                       # the target stops when a client connects

    def _pkt(self, data):
        self.k.sendall(b'$' + data.encode() + b'#%02x' % (sum(data.encode()) & 255))

    def _read(self):
        while True:
            self.buf = self.buf.lstrip(b'+')
            i = self.buf.find(b'$')
            j = self.buf.find(b'#', i)
            if i >= 0 and j >= 0 and len(self.buf) >= j + 3:
                d = self.buf[i + 1:j]
                self.buf = self.buf[j + 3:]
                self.k.sendall(b'+')
                return d.decode()
            self.buf += self.k.recv(65536)

    def cmd(self, data):
        self._pkt(data)
        return self._read()

    def stop(self):
        if self.running:
            self.k.sendall(b'\x03')
            self._read()
            self.running = False

    def cont(self):
        self._pkt('c')
        self.running = True
        while b'+' not in self.buf:          # wait for the ack, then let it resume
            self.buf += self.k.recv(65536)
        self.buf = self.buf.replace(b'+', b'', 1)
        time.sleep(0.03)

    def read(self, a, n):
        was = self.running
        self.stop()
        out = b''
        while n > 0:
            m = min(n, 1024)
            out += bytes.fromhex(self.cmd('m%x,%x' % (a, m)))
            a += m
            n -= m
        if was:
            self.cont()
        return out

    def write(self, a, data):
        was = self.running
        self.stop()
        self.cmd('M%x,%x:%s' % (a, len(data), bytes(data).hex()))
        if was:
            self.cont()


def symbols(build):
    """Addresses from the lwasm map, and the program's safe points."""
    S = {}
    for l in open(os.path.join(build, 'vector.map')):
        m = re.match(r'Symbol: (\S+) .*= ([0-9A-F]+)', l)
        if m:
            S[m.group(1)] = int(m.group(2), 16)
    return S


class Demo:
    """vector3d-demo running in XRoar, loaded from its disk with LOADM."""

    PC = 24          # offset of PC in the 'g' reply: CC A B DP X Y U S PC (both CPUs)
    VIEWS = [[1536, 1536, 0], [(7*64+32)*16, (4*64+40)*16, 200], [1536, 1536, 64],
             [1536, 1536, 128], [(3*64+32)*16, (1*64+32)*16, 40], [(5*64+20)*16, (2*64+44)*16, 170]]
    VIEW2 = VIEWS[1]

    def __init__(self, build, dsk, cpu='6809', port=None):
        if port is None:                     # a free port, so runs don't collide
            with socket.socket() as t:
                t.bind(('127.0.0.1', 0))
                port = t.getsockname()[1]
        self.S = symbols(build)
        self.cpu = cpu
        args = [XROAR, '-ui', 'null', '-ao', 'null', '-machine', 'coco3']
        if cpu == '6309':
            args += ['-machine-cpu', '6309']
        args += ['-rompath', ROMS, '-gdb', '-gdb-port', str(port), '-no-ratelimit',
                 '-no-disk-write-back', '-load-fd0', dsk, '-type', 'LOADM"VECTOR"\r']
        self.p = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.r = RSP(port)
        self.r.cont()
        self.run_to(self.S['scankeys'])     # the program is up when its key scan runs
        self.r.cont()

    def close(self):
        self.p.kill()
        self.p.wait()

    # memory
    def rd(self, a): return self.r.read(a, 1)[0]
    def w(self, a): b = self.r.read(a, 2); return b[0] * 256 + b[1]
    def r32(self, a): return int.from_bytes(self.r.read(a, 4), 'big')
    def wb(self, a, v): self.r.write(a, [v & 255])
    def ww(self, a, v): self.r.write(a, [(v >> 8) & 255, v & 255])

    def ticks(self, n):
        """Wait n 60 Hz fields of emulated time (the program's own counter)."""
        t0 = self.w(0)
        time.sleep(n / 2500)
        while (self.w(0) - t0) & 0xFFFF < n:
            time.sleep(0.02)

    def run_to(self, addr):
        """Run until addr is reached; the target is left stopped there."""
        r = self.r
        r.stop()
        r.cmd('Z0,%x,1' % addr)
        r._pkt('c')
        r.running = True
        r._read()
        r.running = False
        r.cmd('z0,%x,1' % addr)

    def jump(self, addr, sp=None, cc=None):
        """Set PC (and S, CC) while stopped."""
        g = self.r.cmd('g')
        if cc is not None:
            g = '%02x' % cc + g[2:]
        if sp is not None:
            g = g[:self.PC - 4] + '%04x' % sp + g[self.PC:]
        g = g[:self.PC] + '%04x' % addr + g[self.PC + 4:]
        self.r.cmd('G' + g)

    def call(self, addr):
        """Run a routine as if called from the key scan (e.g. starttime)."""
        self.run_to(self.S['scankeys'])
        self.jump(addr)
        self.r.cont()

    def mode(self, m, o=None, e=0, h=1, nbuf=None):
        """Start mode m (0-3) as the menu would, with objects settings."""
        S, r = self.S, self.r
        self.run_to(S['scankeys'])
        put = lambda a, v: r.cmd('M%x,1:%02x' % (a, v & 255))
        put(S['mode'], m)
        if o is not None:
            put(S['objn'], o); put(S['erase'], 255 if e else 0); put(S['hidden'], 255 if h else 0)
        put(S['bench'], 0)
        if nbuf is not None:
            put(S['nbuf'], nbuf)
        self.jump([S['m0'], S['m1'], S['m2'], S['m3']][m], sp=0x0E00, cc=0x80)
        r.cont()
        self.ticks(90)

    def view(self, x, z, yaw):
        S = self.S
        self.ww(S['pxf'], x); self.ww(S['pzf'], z); self.wb(S['yaw'], yaw)

    def pose(self, a, b):
        S = self.S
        self.wb(S['spin'], 0); self.wb(S['anga'], a); self.wb(S['angb'], b)

    # measurements
    def timing(self):
        """The T key: cycles per frame over 64 unlocked frames."""
        self.call(self.S['starttime'])
        while self.rd(self.S['bench']):
            time.sleep(0.25)
        return self.r32(self.S['fcyc'])

    def profile(self):
        """The P key: passes 1-4 and clear / lines / rest, cycles per frame."""
        S = self.S
        self.call(S['startprof'])
        while not self.rd(S['pdone']):
            time.sleep(0.25)
        return {'pass': [self.r32(S['pres'] + 4 * i) for i in range(4)],
                'clear': self.r32(S['pclr']), 'lines': self.r32(S['plin']), 'rest': self.r32(S['prst'])}

    def fps(self, fields=240):
        """Frames shown per second: frame ends counted over 240 fields."""
        S, r = self.S, self.r
        self.ticks(90)
        r.stop()
        r.cmd('Z0,%x,1' % S['endframe'])
        t0 = int(r.cmd('m0,2'), 16)
        n = 0
        while True:
            r._pkt('c'); r._read()
            t = int(r.cmd('m0,2'), 16)
            if (t - t0) & 0xFFFF >= fields:
                break
            n += 1
        r.cmd('z0,%x,1' % S['endframe'])
        r.cont()
        return round(n * 59.92 / ((t - t0) & 0xFFFF) * 10) / 10

    def lines(self):
        """The line test: fields for 64 passes of each set."""
        S = self.S
        self.ticks(20)
        for i in range(10):
            self.wb(S['res'] + i, 0)
        self.mode(1)
        while self.w(S['res'] + 8) == 0:
            time.sleep(0.5)
        return [self.w(S['res'] + i) for i in (0, 2, 4, 6, 8)]

    def fb(self):
        """The buffer on show, read through MMU slot 3."""
        r = self.r
        was = r.running
        r.stop()
        save = int(r.cmd('mffa3,1'), 16)
        m = int(r.cmd('m%x,1' % self.S['mode']), 16)
        front = 0x30 if m <= 1 else 0x30 + int(r.cmd('m%x,1' % self.S['shown']), 16)
        r.cmd('Mffa3,1:%02x' % front)
        d = b''.join(bytes.fromhex(r.cmd('m%x,400' % a)) for a in range(0x6000, 0x7800, 1024))
        r.cmd('Mffa3,1:%02x' % save)
        if was:
            r.cont()
        return d

    def hashes(self):
        """CRC-32 of 18 object frames (rows 24-175) and 6 maze views (rows 8-183)."""
        out = []
        for o in range(3):
            for h in (1, 0):
                for a, b in ((20, 12), (90, 200), (170, 77)):
                    self.mode(2, o, 0, h)
                    self.pose(a, b)
                    self.ticks(30)
                    out.append('%08x' % zlib.crc32(self.fb()[24*32:176*32]))
        self.mode(3)
        for x, z, y in self.VIEWS:
            self.view(x, z, y)
            self.ticks(40)
            out.append('%08x' % zlib.crc32(self.fb()[8*32:184*32]))
        return out


def png(fb, path, col=(86, 213, 82)):
    """Frame buffer to a PNG, one pixel to a 3x3 square."""
    from PIL import Image
    im = Image.new('RGB', (256, 192))
    px = im.load()
    for y in range(192):
        for x in range(256):
            if fb[y * 32 + x // 8] & (0x80 >> (x % 8)):
                px[x, y] = col
    im.resize((768, 576), Image.NEAREST).save(path)

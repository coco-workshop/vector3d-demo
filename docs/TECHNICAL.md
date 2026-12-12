# How vector3d-demo works

This is the technical side: the memory map, each routine and why it's built the way it is, and the measurements. The [README](../README.md) is the user guide.

- [Ground rules](#ground-rules)
- [Memory](#memory)
- [Screen and buffering](#screen-and-buffering)
- [Lines](#lines)
- [Erasing](#erasing)
- [Objects](#objects)
- [The maze](#the-maze)
- [6809 and 6309](#6809-and-6309)
- [Measuring](#measuring)
- [Results](#results)
- [What isn't done yet](#what-isnt-done-yet)

## Ground rules

- A stock CoCo 3: 128K is enough. No GIME changes, no extra hardware.
- One program for both CPUs. A 6309 is detected at start-up and gets its own routines for the few places where it helps most.
- 1.79 MHz (`$FFD9`) from start to finish.
- Every timing is stated with how it was measured. Anything not measured is marked as an estimate.

## Memory

The program takes the machine over from BASIC and never returns.

| Logical address | What |
|---|---|
| `$0000-$00FF` | direct page variables (DP = `$00`) |
| `$0167` | BASIC's print hook: `LOADM` puts a `JMP` here, which starts the program (the same trick as adventure-demo) |
| `$0400-$0DFF` | stack (S starts at `$0E00`) |
| `$0E00-$3FFF` | generated code and tables (`src/gen.asm`): sine, row addresses, reciprocals, the font, unrolled clear and vertical-line code, the line routines, compiled objects, benchmark lines, the maze map |
| `$4200-$57FF` | hand-written code (`src/main.asm`, `src/modes.asm`) and work areas |
| `$5FF0-$5FFF` | guard: the band clear may write up to 6 bytes below the screen window |
| `$6000-$7FFF` | the buffer being drawn, through MMU slot 3 (`$FFA3`): one of physical blocks `$30`, `$31` and `$32` |

The generated code goes first at a fixed address, so editing the hand-written code doesn't move the tables.

## Screen and buffering

The GIME runs 256×192 with 2 colours (`$FF98=$80`, `$FF99=$08`): 32 bytes a row, 6144 bytes a screen. That mode was chosen because:

- the whole screen fits in one 8K MMU block, so the back buffer is always at `$6000` and a pixel's address is `rowtab[y] + x/8`;
- a shallow line can build a byte in a register and write it once per 8 pixels;
- clearing is 6K, not 24K as it would be with 16 colours.

There are three buffers, in physical blocks `$30`, `$31` and `$32`. The main loop draws into whichever is mapped at `$6000`, then queues it to be shown. The 60 Hz interrupt (PIA0 field sync) shows a queued buffer by writing its start address to `$FF9D/$FF9E`, and counts fields. You never see a frame being drawn.

- **Three buffers (the default).** One is on show, one may be queued, and the third is being drawn. The next frame can start at once instead of waiting for the screen, so a frame that takes 1.3 fields runs at about 45 frames a second instead of 30. The catch is uneven pacing: some frames stay up for one field and some for two.
- **Two buffers (key D).** The next frame waits until the last one is on show. Every frame stays up for a whole number of fields, so the rate steps between 60, 30 and 20.

Only one buffer can be queued at a time. If a frame finishes while another is still queued, it waits for the next field.

Text is 8×8 characters in a font of our own. It's drawn only when it changes, into both buffers in turn, and the 3D area avoids the text rows, so text normally costs nothing. In the objects mode the text is rows 0-23 and 176-191; in the maze, rows 0-7 and 184-191.

The main menu, and the line test, draw straight into the buffer on show.

## Lines

`line` takes two points on screen. It sorts out the direction and picks one of seven routines.

### Shallow lines (more across than down)

These are drawn left to right with a Bresenham error held in B, the byte being built in A and its address in X. The code is unrolled eight times, once for each bit of the byte:

```
sd3  ora  #$10      ; this pixel
     subb #dy       ; dy is written into the instruction before drawing
     bcs  sdy3      ; error went below zero: step down a row
sd4  ora  #$08
     ...
```

So a pixel that stays on its row costs 7 cycles, and the byte is written once per 8 pixels. A step to the next row writes the byte, moves 32 bytes and reads the new one.

There's no pixel counter. Instead, before drawing, the routine finds the slot just after the last pixel and writes `JMP lexit` over its first three bytes (only once it's in the last byte; the original bytes are put back on the way out). Down and up are two copies, so the row step can be a constant.

Writing dy and dx into 16 instructions costs about 100 cycles, which only pays for itself on longer lines. So lines under 48 pixels across use two more copies that read dy and dx from the direct page instead (`SUBB <ldyv`, 4 cycles rather than 2), with no patching at all. Long lines still patch, and skip even that if dy and dx are the same as last time.

The per-line setup was cut in v0.3.0 by:
- leaving the bounding box (for erasing) to the objects code, which works it out once from the vertices;
- the unpatched short-line copies above;
- working out the start address in line rather than in a subroutine.

The line test's 4-pixel lines measure the setup: about 510 cycles per line before, 394 after (6809).

### Steep lines (more down than across)

These are drawn top to bottom, again unrolled per bit, so the bit mask is a constant:

- **6809:** `LDA ,X / ORA #mask / STA ,X`, step 32 bytes, count with Y.
- **6309:** `OIM #mask,,X` sets the bit in one instruction, and W does the counting (`DECW`).

### Vertical lines

These jump into the middle of 192 unrolled rows (`LDA ,X / ORA <mask / STA ,X / LEAX 32,X`) so that exactly the right number are left: there's no loop and no counter.

## Erasing

Clearing uses the stack: U points at the end of the area and `PSHU A,B,DP,X,Y` writes 7 zero bytes in 12 cycles (11 on a 6309 in native mode). The whole screen is one 5-byte push and then 877 of those, unrolled. Measured: 10,617 cycles on a 6809 and 9,683 on a 6309.

To clear a band of rows, the code jumps into the same sequence at a point picked from a table, so only enough pushes are left. Each buffer remembers the top and bottom row drawn into it last time.

## Objects

### Compiled vertices

Each object is turned into code by `tools/gen.py`. Its coordinates use only a few different values (the cube only ±40; the dodecahedron seven). Each frame, the program multiplies the nine matrix entries by those few values into a small table (`ptab`). Turning a vertex is then three table additions per axis, generated as straight code:

```
ldd  -52,u     ; m6 * z-value
addd -38,u     ; m7 * y-value
addd -24,u     ; m8 * x-value
```

So turning a vertex takes no multiplications at all. The multiplies done each frame are 9 × (number of values), whatever the number of vertices.

### Projection

The depth picks an entry in a 256-byte reciprocal table, and one `MUL` per axis gives the screen position. There's no divide.

### Steering

The arrow keys add or take 3 (of 256 steps to a turn) from the two angles each frame they're held: left and right turn the object round its upright axis, up and down tip it. Steering stops the automatic spin; `A` starts it again. Nothing else in the drawing changes, so the timings below hold whether it's spinning or steered.

### Hidden lines

Each face's three first corners give a cross product on screen. An edge is drawn if either of its two faces faces you. That's exact for convex objects.

## The maze

The camera only turns left and right, and the eye is half way up the walls. That gives three short cuts.

1. **The grid comes for free.** In front of the camera, grid point (i,j) is at `X0 + i·U + j·V`, where U and V are one cell along each axis, turned. Two small tables (`tabC`, `tabS`) hold the multiples, so every grid point costs four additions and no multiplications.
2. **Walls are symmetric.** The top of a wall is as far above the middle of the screen as its foot is below. One reciprocal gives both.
3. **Portals for hidden lines.** Drawing starts in the camera's cell with the whole screen as its window. For each of the cell's four sides that faces the camera:
   - if the next cell is solid, the wall is drawn, clipped to the window;
   - if it's open, its side is projected, the window is narrowed to it, and that cell is drawn the same way.

   Nothing behind a wall is ever looked at, so there's no sorting and no per-pixel depth.

### Tried and taken out: a projection cache

A grid point is shared by up to four walls and portals, so v0.3.0 tried keeping each point's projection for the frame (screen x and the reciprocal, with a frame stamp per point) and reusing it. The picture was the same, pixel for pixel, at six views. But it was slower: on a 6809, 97,071 cycles per frame at the start view against 95,670 without it, and 76,070 against 75,603 at the second view. Points aren't reused often enough in these views to pay for looking them up and stamping them, so the cache was taken out again.

Walls closer than 47 units are clipped there, which keeps every wall's top and bottom on the screen. A corner line is drawn only where the wall changes direction, so a long straight wall is one pair of lines.

### Accuracy

The view was checked against a separate floating-point ray-caster, `tools/refview.py`. At the start position, the long left wall should be exactly `y = x − 32` on screen. The pixels drawn were on that line from x = 42 to 92, and one pixel below it from x = 94 to 114: rounding in fixed point.

## 6809 and 6309

The test for a 6309 is the bytes `$10 $43`. On a 6309 that's `COMD`; a 6809 ignores the prefix and does `COMA`, which leaves B alone.

When a 6309 is found, the program switches to native mode (`LDMD #1`) and points these vectors at its own versions:

| Job | 6809 | 6309 |
|---|---|---|
| steep lines | `LDA/ORA/STA`, Y counter | `OIM`, W counter |
| projection in the maze | four `MUL`s and shifts | `MULD` |
| clipping (a×b/c) | `MUL`s and a 32/16 shift-subtract divide | `MULD` then `DIVQ` |

Everything else is the same code, just faster in native mode. The interrupt handler doesn't look at the stacked registers, so the extra W that native mode stacks doesn't matter.

## Measuring

There are three ways, from rough to exact.

1. **Cycles per frame (key T).** 64 frames are drawn without waiting for the screen and without text, timed by counting 60 Hz fields: `cycles = fields × 29,868 / 64`. That's to within one field over 64 frames: about ±470 cycles per frame.
2. **Raster bars (key B).** The border changes colour at each stage. In the objects mode: blue while clearing, red while working out the picture, green while drawing lines, white while drawing text. In the maze, working out and drawing are one stage (red). The height of each band is its time; a frame that takes several fields fills the border several times over.

   ![Raster bars with the cube, two buffers: blue clearing, red working out, green drawing, then black while waiting for the next field](images/bars.png)
3. **Logic analyser.** `$FF20` bit 1 (the serial port's output) is high from the start of a frame's work to the moment it asks for a flip. That's the line to time on real hardware.

29,868 cycles a field assumes 262 lines of 114 cycles at 1.79 MHz. That's an assumption about the GIME; it hasn't been measured on this board.

## Results

### Line test

| 6809 | 6309 |
|---|---|
| ![Line test on a 6809](images/lines.png) | ![Line test on a 6309](images/lines-6309.png) |

32 lines of each kind, drawn 64 times, timed in 60 Hz fields. Cycles per pixel include each line's setup, so they're a little worse than the inner loops alone. The 4-pixel lines are nearly all setup: their fields × 29,868 / 2,048 lines give the cost of one line.

| Lines | Pixels per pass | 6809 fields | 6809 cycles per pixel | 6309 fields | 6309 cycles per pixel |
|---|---|---|---|---|---|
| Shallow: 128 across, up to 63 down | 4,128 | 152 | 17.1 | 145 | 16.3 |
| Steep: 128 down, up to 63 across | 4,128 | 290 | 32.7 | 218 | 24.6 |
| 45 degrees, 100 pixels | 3,232 | 216 | 31.1 | 210 | 30.3 |
| Vertical, 128 pixels | 4,128 | 166 | 18.7 | 155 | 17.5 |
| Short: 4 pixels, all directions | 128 | 27 | 98.4 (394 a line) | 23 | 83.8 (335 a line) |

Clearing all 6,144 bytes, 256 times: **10,617** cycles each on a 6809, **9,683** on a 6309.

Repeated runs gave the same counts to within one field (the 6309's steep and 45-degree sets gave 219 and 209 in another run).

### Objects

Cycles per frame from the T key: 64 frames, drawn without waiting for the screen and without text. The objects keep turning while they're timed, so a figure belongs to the stretch of turning it was timed over. The dodecahedron wireframe gave 42,935 cycles in one v0.1.0 run and 42,468 in another.

"Full" clears rows 24-175 every frame. "Band" clears only the rows drawn into that buffer last time.

| Object | Erase | Lines | 6809 cycles | 6309 cycles | 6809 fps, 3 / 2 buffers | 6309 fps, 3 / 2 buffers |
|---|---|---|---|---|---|---|
| Cube (8 vertices, 12 edges) | full | hidden removed | 24,734 | 21,000 | 54.7 / 56.7 | 56.9 / 56.7 |
| Cube | full | wireframe | 26,134 | 23,334 | 54.7 / 56.4 | 56.5 / 56.5 |
| Cube | band | hidden removed | 19,600 | 16,800 | 56.9 / 56.5 | 57.9 / 56.7 |
| Icosahedron (12, 30) | full | hidden removed | 38,735 | 32,668 | 42.8 / 28.8 | 50.3 / 30.0 |
| Icosahedron | full | wireframe | 42,935 | 36,868 | 38.1 / 29.0 | 45.8 / 29.1 |
| Icosahedron | band | hidden removed | 33,134 | 27,534 | 49.0 / 29.2 | 56.5 / 56.5 |
| Dodecahedron (20, 30) | full | hidden removed | 36,868 | 31,734 | 45.0 / 29.0 | 52.2 / 32.8 |
| Dodecahedron | full | wireframe | 40,135 | 34,068 | 40.5 / 29.1 | 48.2 / 30.1 |
| Dodecahedron | band | hidden removed | 31,268 | 26,601 | 52.0 / 33.9 | 56.5 / 56.4 |

Frame rates were counted from the program's own flips over 240 fields. With two buffers they step between 60, 30 and 20, because a frame waits for the next field. They're a little under 60 because about one frame in 16 also redraws the status text, and that frame takes two fields. Three buffers help whenever a frame takes more than one field. For the cube, which fits in one, three buffers came out slightly lower on the 6809 (54.7 against 56.7). That's measured, not explained.

### Maze

| View | 6809 cycles per frame | 6309 cycles per frame | 6809 fps, 3 / 2 buffers | 6309 fps, 3 / 2 buffers |
|---|---|---|---|---|
| Start: cell (1,1), facing north up a corridor | 95,670 | 69,069 | 18.2 / 14.9 | 25.5 / 19.9 |
| Cell (7,4), turned to 200 (the picture at the top of the README) | 75,603 | 56,002 | 23.3 / 20.1 | 30.7 / 29.1 |

The 6309 saves 26-28% here, mostly from `MULD` and `DIVQ` in projecting and clipping.

### v0.3.0 against v0.2.0

Cycles per frame, same views and settings:

| | 6809 v0.2.0 | 6809 v0.3.0 | 6309 v0.2.0 | 6309 v0.3.0 |
|---|---|---|---|---|
| Cube, full, hidden removed | 25,201 | 24,734 | 21,934 | 21,000 |
| Dodecahedron, full, hidden removed | 38,268 | 36,868 | 32,201 | 31,734 |
| Dodecahedron, full, wireframe | 42,468 | 40,135 | 36,401 | 34,068 |
| Maze, start view | 98,004 | 95,670 | 71,869 | 69,069 |
| Maze, cell (7,4) | 77,003 | 75,603 | 57,869 | 56,002 |

The cycle savings are modest (2-6%), from the cheaper line setup. The large change is in frame rate, from the third buffer.

### How these were measured

- **Emulator:** XRoar Online (the WebAssembly build), Tandy CoCo 3 with Disk BASIC 2.1 and RS-DOS, RGB monitor, on 11 December 2026, for v0.3.0. For the 6309, the same page with `-machine-cpu=6309`.
- **Clock:** 1.79 MHz, set by the program.
- **Running the tests:** the figures were read straight from the program's variables in emulated memory. To change mode and settings for the runs, the program's variables were set and it was restarted at the mode's entry point, rather than pressing keys. The keys were tried separately, in XRoar. On v0.3.0: D in both modes. On v0.2.0: 1, 2, 3, BREAK (Esc), the arrows in the objects mode and the maze, and A. On v0.1.0: Space, E, H, T, B and C; their code hasn't changed since.
- **Not measured:** anything on real hardware, and the 29,868 cycles per field (262 lines × 114 cycles) that turn field counts into cycles. If the GIME runs a different number of lines, every cycle figure scales with it.
- **The interrupt:** the 60 Hz handler runs during every test, and its cycles are counted in: about 40 cycles a field, roughly 0.13%. That's an estimate from the code.

## What isn't done yet

- **No measurements on real hardware yet.** Every figure above comes from XRoar.
- With three buffers, frames are shown for one field or two, unevenly. Whether that judder shows on a real screen hasn't been looked at.
- Shallow lines that step every pixel (near 45°) cost about 31 cycles a pixel. Each row step writes and re-reads a byte. Lines that slope this much could be drawn by a routine that runs down the rows instead.
- Each line still costs about 394 cycles to set up on a 6809 (measured with the 4-pixel lines). The end-of-line patch and its undo are the biggest part left.
- Every line is drawn with OR, so erasing clears whole rows. Erasing only the bytes each line touched isn't written yet.
- The maze clips with divides (about 600 cycles each on a 6809, an estimate from the code). Precomputed slopes could avoid most of them.

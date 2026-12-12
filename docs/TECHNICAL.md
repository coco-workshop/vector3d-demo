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
| `$0E00-$41FF` | generated code and tables (`src/gen.asm`): sine, row addresses, reciprocals, the font, unrolled clear and vertical-line code, the line routines, compiled objects, benchmark lines, the maze map |
| `$4200-$5CEB` | hand-written code (`src/main.asm`, `src/modes.asm`) and work areas; 772 bytes are left before the guard |
| `$5FF0-$5FFF` | guard: the band clear may write up to 6 bytes below the screen window |
| `$6000-$7FFF` | the buffer being drawn, through MMU slot 3 (`$FFA3`): one of physical blocks `$30`, `$31` and `$32` |
| `$6000-$64C8` (load only) | the key pages (from v0.7.0), loaded by `LOADM` into free BASIC RAM and copied to `$B800` first thing at start-up; there's no room for them below the screen window |
| `$B800-$BFFF` | the key pages at run time, in block `$34` (1,225 of 2,048 bytes used) |
| `$8000-$B7FF` | the maze's grid pose tables (from v0.6.0), in physical blocks `$33` and `$34`, mapped through slots 4 and 5 (`$FFA4`, `$FFA5`) at start-up. BASIC's RAM copy of its ROM normally sits there; the program doesn't use BASIC. Both blocks exist on a 128K machine |

The generated code goes first at a fixed address, so editing the hand-written code doesn't move the tables. In v0.6.0 it ends at `$410C`; the build stops if it ever reaches `$4200`, where the hand-written code starts.

## Screen and buffering

The GIME runs 256×192 with 2 colours (`$FF98=$80`, `$FF99=$08`): 32 bytes a row, 6144 bytes a screen. That mode was chosen because:

- the whole screen fits in one 8K MMU block, so the back buffer is always at `$6000` and a pixel's address is `rowtab[y] + x/8`;
- a shallow line can build a byte in a register and write it once per 8 pixels;
- clearing is 6K, not 24K as it would be with 16 colours.

There are three buffers, in physical blocks `$30`, `$31` and `$32`. The main loop draws into whichever is mapped at `$6000`, then queues it to be shown. The 60 Hz interrupt (PIA0 field sync) shows a queued buffer by writing its start address to `$FF9D/$FF9E`, and counts fields. You never see a frame being drawn.

- **Three buffers (the default).** One is on show, one may be queued, and the third is being drawn. The next frame can start at once instead of waiting for the screen, so a frame that takes 1.3 fields runs at about 45 frames a second instead of 30. The catch is uneven pacing: some frames stay up for one field and some for two.
- **Two buffers (key D).** The next frame waits until the last one is on show. Every frame stays up for a whole number of fields, so the rate steps between 60, 30 and 20.

Only one buffer can be queued at a time. If a frame finishes while another is still queued, it waits for the next field.

### Fixed frame rate (key F)

F steps through free, 60, 30, 20 and 15 frames a second: a frame goes to the screen every 0, 1, 2, 3 or 4 fields. The status line shows ` F30` and so on; nothing when free. Frames are given fields `nextq`, `nextq + N`, `nextq + 2N` and so on. A frame that's ready early waits for its field. One that misses it goes at once and is counted in `late`, and the next ones are timed from there, so a slow frame shifts the beat rather than making the following frames hurry. It works with two or three buffers. The setting is kept when changing mode.

A fixed rate is only steady if the slowest frame fits in N fields. For the maze, the slowest frames were found by timing every pose of grid mode: see [Grid mode](#grid-mode-key-g).

Text is 8×8 characters in a font of our own. It's drawn only when it changes, into both buffers in turn, and the 3D area avoids the text rows, so text normally costs nothing. In the objects mode the text is rows 0-23 and 176-191; in the maze, rows 0-7 and 184-191.

The main menu, and the line test, draw straight into the buffer on show.

### Help pages (H or ENTER)

H or ENTER in a demo shows a page of that demo's keys and what they do, one page each for the line test, the objects and the maze. It's a mode of its own (mode 4), drawn like the menu. Any key goes back to the demo, which starts again as if chosen from the menu, keeping its settings (object, angles, maze position, grid mode, depth, frame rate). The line test doesn't run again: it shows its last results. BREAK goes back to the demo too. The pages are text (row, string) kept in `src/main.asm`; the menu and each demo's bottom line say that H shows help. Until v0.7.0 the help key was K, and H switched the objects between wireframe and hidden lines; that is now W.

## Lines

`line` takes two points on screen. It sorts out the direction and picks one of seven routines.

### Shallow lines (more across than down)

These are drawn left to right with a Bresenham error held in B, the byte being built in A and its address in X. The code is unrolled eight times, once for each bit of the byte. Since v0.4.0 the step to the next row sits inside each bit's slot, and falls straight into the next slot:

```
sd3  ora  #$10      ; this pixel
     subb #dy       ; dy is written into the instruction before drawing
     bcc  sd4       ; error still positive: same row, next pixel
     addb #dx       ; error went below zero: step down a row
     sta  ,x        ;   write the byte
     leax 32,x      ;   next row
     lda  ,x        ;   read the new byte; fall into sd4
sd4  ora  #$08
     ...
```

So a pixel that stays on its row costs 7 cycles, and the byte is written once per 8 pixels. A step to the next row writes the byte, moves 32 bytes and reads the new one. Before v0.4.0 the row step was out of line, and cost a branch out and a branch back; now it costs no branch at all, 3 cycles less per row.

There's no pixel counter. Instead, before drawing, the routine finds the slot just after the last pixel and writes `JMP lexit` over its first three bytes (only once it's in the last byte; the original bytes are put back on the way out). Down and up are two copies, so the row step can be a constant.

Writing dy and dx into 16 instructions costs about 100 cycles, which only pays for itself on longer lines. So lines under 48 pixels across use two more copies that read dy and dx from the direct page instead (`SUBB <ldyv`, 4 cycles rather than 2), with no patching at all. Long lines still patch, and skip even that if dy and dx are the same as last time.

The per-line setup was cut in v0.3.0 by:
- leaving the bounding box (for erasing) to the objects code, which works it out once from the vertices;
- the unpatched short-line copies above;
- working out the start address in line rather than in a subroutine.

The line test's 4-pixel lines measure the setup: about 510 cycles per line before, 394 after (6809). v0.4.0 measured 379 (26 fields). v0.4.1 measures 394 again (27 fields), because short steep lines are back to v0.3.0's code. One field is about ±15 cycles here.

### Steep lines (more down than across)

These are drawn top to bottom, again unrolled per bit, so the bit mask is a constant:

- **6809:** `LDA ,X / ORA #mask / STA ,X`, step 32 bytes, count with Y.
- **6309:** `OIM #mask,,X` sets the bit in one instruction, and W does the counting (`DECW`).

Each row then takes dx from the error, and steps one pixel across if the error goes below zero.

v0.4.0 tried two changes here: laying the slots out in drawing order, so a step across falls through, and writing dx and dy into the code for lines 48 rows or longer, as the shallow lines do. That needed two copies of every steep routine, patched and unpatched, plus their patch code. Steep lines got 7% faster on a 6809, but whole frames gained 0-1 timer steps, and it cost 1,088 bytes of the free RAM below the screen window (2,397 bytes left before, 1,309 after). v0.4.1 takes it out again: the steep lines are v0.3.0's code.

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

### Grid mode (key G)

G switches the maze between smooth movement and grid steps; the status line says `GRID`. In grid mode the camera stands in the centre of a cell facing along an axis:

- **UP / DOWN** step one cell forward or back, **LEFT / RIGHT** turn 90°, each in 4 frames (16 units or 16/256 of a turn per frame). Holding the key keeps going. A step into a wall isn't taken.
- Changing to grid mode snaps the camera to the centre of its cell and the nearest axis.
- **V** sets how many portals deep the maze is drawn: 7 (the default, as before), 5, 4 or 3. The bottom line shows it (`V7`). Beyond that depth nothing is drawn, as in classic dungeon crawlers.

#### Grid pose tables

In grid mode the camera is only ever in one of 7 poses relative to its cell, apart from which way it faces:

| Pose | Where | Yaw |
|---|---|---|
| 0 | centre | on the axis |
| 1-3 | centre | 16, 32, 48 past it (the in-between frames of a turn) |
| 4-6 | ¼, ½, ¾ of a step along it | on the axis |

At start-up the program works out, for each of the 7, every lattice point the maze can ask for (16 × 16), with its own `getpt` and `projx`: camera-space X and Z, screen x and the reciprocal, 8 bytes each, 14 KB in all. That takes about 35 fields on a 6809 and 21 on a 6309, counted to the first frame of the menu. In grid mode, each frame:

- `getpt` looks the point up instead of working it out. A pose facing another way is the same pose with the grid turned, so the indices are mapped per facing: (u, v) = (a, b), (15−b, a), (15−a, 15−b) or (b, 15−a). Half a step facing −z or −x, the camera is exactly on a cell boundary, v is one less, and the one row that falls off the table is worked out instead. The mapping was checked in Python against the program's own arithmetic: every looked-up point is the same X and Z, to the bit.
- `projx` gives the stored answer when it's asked for exactly the X, Z of one of the last two points looked up, and works it out otherwise (a clipped end, say). Same routine, same inputs: the same answer.

Smooth mode doesn't use any of this: the seven calls to `getpt` and `projx` are re-pointed only while a frame is in a table pose, the way P switches stages off. Smooth mode pays only the check, about 30 cycles a frame.

**Same pictures:** every pose grid mode can show (2,830 of them: each open cell's centre at 16 yaws, and the in-between frames of every step) was drawn with the tables on and off, at depths 7 and 4, on both CPUs. All were identical.

#### What the tables saved, and what they cost

Before building them, the maze's maths was measured by calling one routine twice in a build and timing the difference (the picture stays the same). On a 6809, at the start view: projecting a point (`projx`) about 305 cycles, 60 calls a frame; working out a grid point (`getpt`) about 116 cycles, 64 calls; map lookups (`cellat`) about 50 cycles, 105 calls; the divides were only 7 calls. With the tables, in grid mode (P, pass 1):

| View (grid mode, depth 7) | 6809 without → with | 6309 without → with |
|---|---|---|
| Start | 94,970 → 78,636 (−17%) | 67,786 → 62,419 (−8%) |
| Cell (7,4), facing −x | 80,153 → 68,019 (−15%) | 55,535 → 51,918 (−7%) |

The 6309 gains less because its `MULD` makes projecting cheap already. A first version of the lookup, with one general routine for all facings, saved only 10% on a 6809 and nothing on a 6309; one short routine per facing doubled the saving. The cost: 14 KB of RAM in blocks `$33-$34`, 929 bytes more code (1,014 bytes left below the screen window), and the start-up time above.

#### Slowest frames

Every grid pose timed with T, with the tables, cycles per frame:

| Depth | CPU | Median | Worst | Fit 3 fields (20 fps) | Fit 2 fields (30 fps) |
|---|---|---|---|---|---|
| 7 | 6809 | 48,535 | 177,341 | 94.0% | 69.1% |
| 7 | 6309 | 38,268 | 134,406 | 98.6% | 86.4% |
| 5 | 6809 | 47,602 | 134,872 | 97.3% | 74.9% |
| 5 | 6309 | 37,801 | 103,137 | 99.8% | 93.3% |
| 4 | 6809 | 46,202 | 109,671 | 99.4% | 83.1% |
| 4 | 6309 | 36,868 | 81,670 | 100% | 97.2% |

The slowest poses all look along the long corridor in row 1 of the map, where a deep view sees nearly every cell. Depth 5 was measured on a build that differs from v0.6.0 only in its fixed depth; 7 and 4 on v0.6.0.

T leaves out the text, so the rates were also run as the program runs them, text included, 240 fields at each of the 30 slowest poses and 30 random ones (depth 4):

| CPU | Rate | Slowest 30 poses | Random 30 poses |
|---|---|---|---|
| 6809 | 20 fps | 396 of 2,254 frames late | none late |
| 6809 | **15 fps** | **none late** (1,799 frames) | none late |
| 6309 | 30 fps | 1,204 of 2,977 late | 15 of 3,592 late |
| 6309 | **20 fps** | **none late** (2,399 frames) | none late |

So with a view 4 cells deep, every pose of this map fits in four fields on a 6809 and three on a 6309, and with the text as well, 15 frames a second on a 6809 and 20 on a 6309 lost no frames at the slowest poses. Measured in XRoar; a different map with longer open views would need checking again (`run.py grid`).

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

There are four ways, from rough to exact.

1. **Cycles per frame (key T).** 64 frames are drawn without waiting for the screen and without text, timed by counting 60 Hz fields: `cycles = fields × 29,868 / 64`. That's to within one field over 64 frames: about ±470 cycles per frame.
2. **Raster bars (key B).** The border changes colour at each stage. In the objects mode: blue while clearing, red while working out the picture, green while drawing lines, white while drawing text. In the maze, working out and drawing are one stage (red). The height of each band is its time; a frame that takes several fields fills the border several times over.

   ![Raster bars with the cube on a 6809, two buffers: blue clearing, red working out, green drawing, a thin white line for the text and keys, then black while waiting for the next field](images/bars.png)

   The same view on a 6309, in XRoar, showed the white band running from the end of the green to the bottom of the screen, with no black. By the code, the border should go black as soon as the frame is queued, before the wait, so that picture isn't explained yet.
3. **Logic analyser.** `$FF20` bit 1 (the serial port's output) is high from the start of a frame's work to the moment it asks for a flip. That's the line to time on real hardware.

4. **Per-stage timing (key P).** See below.

29,868 cycles a field assumes 262 lines of 114 cycles at 1.79 MHz. That's an assumption about the GIME; it hasn't been measured on this board.

### Per-stage timing (key P)

P, in the objects mode or the maze, makes four timed passes of 256 frames each, drawn without waiting for the screen and without text:

| Pass | Clearing | Line drawing |
|---|---|---|
| 1 | on | on |
| 2 | off | on |
| 3 | on | off |
| 4 | off | off |

A stage is switched off by writing `RTS` over the first byte of its routine (`clearband`, `line`) for the pass, and the byte is put back afterwards. So a normal frame pays nothing for the feature. From the passes:

- **clear** = pass 1 − pass 2
- **lines** = pass 1 − pass 3: drawing only. Working out which lines to draw, projecting and clipping stay in the rest.
- **rest** = pass 1 − clear − lines: the maths (turning, projecting, hidden-line tests, the maze's portals and clipping), plus the frame's own overheads.

Pass 4 measures the rest directly. Comparing it with the rest worked out from the other passes checks that the stages don't interact: in the runs below they agreed to within two fields (234 cycles).

The result replaces the timing line: `T 24617 C  8400 L  8050 R  8167` (on the third row in the objects mode, the bottom row in the maze), until T is pressed. 256 frames make one field worth about 117 cycles per frame, four times finer than T. Leaving the mode, BREAK, D or T during a run ends it and puts the routines back. The full figures are in memory too (`pres`, `pclr`, `plin`, `prst`; see the map file), which is how the scripts in [TESTING.md](TESTING.md) read them.

The text is made once, when the profile ends; redrawing it costs no more than the T line. (A first version formatted the four numbers at every redraw, which took the cube with two buffers from 56.4 to 53.7 frames a second.)

![The profile line after P, cube on a 6309](images/profile.png)

## Results

### Line test

| 6809 | 6309 |
|---|---|
| ![Line test on a 6809](images/lines.png) | ![Line test on a 6309](images/lines-6309.png) |

32 lines of each kind, drawn 64 times, timed in 60 Hz fields. Cycles per pixel include each line's setup, so they're a little worse than the inner loops alone. The 4-pixel lines are nearly all setup: their fields × 29,868 / 2,048 lines give the cost of one line.

| Lines | Pixels per pass | 6809 fields | 6809 cycles per pixel | 6309 fields | 6309 cycles per pixel |
|---|---|---|---|---|---|
| Shallow: 128 across, up to 63 down | 4,128 | 146 | 16.5 | 138 | 15.6 |
| Steep: 128 down, up to 63 across | 4,128 | 291 | 32.8 | 219 | 24.7 |
| 45 degrees, 100 pixels | 3,232 | 196 | 28.3 | 189 | 27.2 |
| Vertical, 128 pixels | 4,128 | 166 | 18.7 | 154 | 17.4 |
| Short: 4 pixels, all directions | 128 | 27 | 98.4 (394 a line) | 22 | 80.2 (321 a line) |

Clearing all 6,144 bytes, 256 times: **10,617** cycles each on a 6809, **9,683** on a 6309. Single runs have come out one field lower over the 256 clears: 10,500 on a 6809 (v0.4.1) and 9,567 on a 6309 (the v0.5.0 picture).

The cycles per pixel are as the program shows them (it rounds down). Repeated runs differ by up to one field per set; the pictures come from other runs than the table (6809: 147, 291, 195, 166, 27; 6309: 138, 218, 189, 154, 23).

### Objects

Cycles per frame from the T key: 64 frames, drawn without waiting for the screen and without text. The objects keep turning while they're timed, so a figure belongs to the stretch of turning it was timed over. The dodecahedron wireframe gave 42,935 cycles in one v0.1.0 run and 42,468 in another. The README's pictures were taken with the object held still at one angle, so the figures shown in them differ from the table.

"Full" clears rows 24-175 every frame. "Band" clears only the rows drawn into that buffer last time.

| Object | Erase | Lines | 6809 cycles | 6309 cycles | 6809 fps, 3 / 2 buffers | 6309 fps, 3 / 2 buffers |
|---|---|---|---|---|---|---|
| Cube (8 vertices, 12 edges) | full | hidden removed | 24,734 | 21,000 | 54.7 / 56.2 | 56.4 / 56.2 |
| Cube | full | wireframe | 26,601 | 22,401 | 54.4 / 56.2 | 56.2 / 56.2 |
| Cube | band | hidden removed | 19,600 | 16,334 | 56.2 / 56.2 | 57.7 / 56.2 |
| Icosahedron (12, 30) | full | hidden removed | 38,268 | 32,201 | 42.3 / 28.7 | 50.7 / 29.7 |
| Icosahedron | full | wireframe | 42,468 | 35,468 | 38.3 / 28.7 | 46.2 / 28.8 |
| Icosahedron | band | hidden removed | 32,668 | 27,067 | 48.9 / 28.8 | 56.2 / 56.2 |
| Dodecahedron (20, 30) | full | hidden removed | 36,401 | 30,801 | 44.7 / 28.7 | 52.5 / 34.0 |
| Dodecahedron | full | wireframe | 39,668 | 33,601 | 40.5 / 28.7 | 48.7 / 29.7 |
| Dodecahedron | band | hidden removed | 31,268 | 25,667 | 51.9 / 33.6 | 56.2 / 56.2 |

Frame rates were counted from the program's own flips over 240 fields. With two buffers they step between 60, 30 and 20, because a frame waits for the next field. They're a little under 60 because about one frame in 16 also redraws the status text, and that frame takes two fields. Three buffers help whenever a frame takes more than one field. For the cube, which fits in one, three buffers have come out slightly lower than two on the 6809 in most runs (v0.3.0: 54.7 against 56.7; v0.4.1: 55.2 against 56.4), though v0.5.0 measured 56.4 for both and v0.6.0 54.7 against 56.2. Whether that gap is real or run-to-run spread hasn't been worked out.

### Maze

| View | 6809 cycles per frame | 6309 cycles per frame | 6809 fps, 3 / 2 buffers | 6309 fps, 3 / 2 buffers |
|---|---|---|---|---|
| Start: cell (1,1), facing north up a corridor | 94,737 | 67,669 | 18.2 / 14.9 | 25.5 / 19.8 |
| Cell (7,4), turned to 200 (the picture at the top of the README) | 74,670 | 55,069 | 23.1 / 19.8 | 31.2 / 28.7 |

The 6309 saves 26-28% here, mostly from `MULD` and `DIVQ` in projecting and clipping.

### Where the time goes (P)

Cycles per frame from the P key, v0.6.0 (smooth mode), in XRoar 1.13.1. The objects are full clear with hidden lines removed, still at the angle where the profile started (the timing doesn't turn them); the maze views are the two above. Percentages are of pass 1.

| Scene | CPU | Pass 1 (all) | Clear | Lines | Rest | Pass 4 (rest, measured) |
|---|---|---|---|---|---|---|
| Cube | 6809 | 24,617 | 8,283 (34%) | 8,050 (33%) | 8,284 (34%) | 8,167 |
| Icosahedron | 6809 | 38,385 | 8,401 (22%) | 13,068 (34%) | 16,916 (44%) | 16,917 |
| Dodecahedron | 6809 | 36,634 | 8,283 (23%) | 10,733 (29%) | 17,618 (48%) | 17,617 |
| Maze, start | 6809 | 94,970 | 9,683 (10%) | 15,050 (16%) | 70,237 (74%) | 70,236 |
| Maze, cell (7,4) | 6809 | 75,020 | 9,684 (13%) | 12,368 (16%) | 52,968 (71%) | 52,852 |
| Cube | 6309 | 21,000 | 7,583 (36%) | 6,417 (31%) | 7,000 (33%) | 6,766 |
| Icosahedron | 6309 | 32,318 | 7,701 (24%) | 10,501 (32%) | 14,116 (44%) | 14,117 |
| Dodecahedron | 6309 | 31,034 | 7,583 (24%) | 8,633 (28%) | 14,818 (48%) | 14,700 |
| Maze, start | 6309 | 67,786 | 8,751 (13%) | 12,717 (19%) | 46,318 (68%) | 46,085 |
| Maze, cell (7,4) | 6309 | 55,302 | 8,867 (16%) | 10,500 (19%) | 35,935 (65%) | 35,934 |

What this says:

- **The maze is mostly maths:** 65-74% of each frame is projecting, clipping and walking the portals. Clearing is 10-16% and drawing the lines 16-19%. Faster lines can't help it much; the next gains there have to come from the maths.
- **The objects are split three ways.** For the cube, clear, lines and rest are a third each. For the icosahedron and dodecahedron the rest (turning, projecting, the hidden-line test) is the biggest part at 44-48%.
- **Clearing the 3D area costs about 8,300-8,400 cycles a frame on a 6809** (rows 24-175) and about 9,600-9,800 in the maze (rows 8-183), a quarter to a third of an object's frame.
- **Spread:** the clear figures, which should be the same for every object, vary by up to two fields (234 cycles), and pass 4 agrees with the worked-out rest to within two fields. Treat each stage figure as ±250 cycles.

### On a real CoCo 3

The P profile was run on an original Tandy CoCo 3 (GIME87) with a 6309 on 11 December 2026 (v0.5.0); the figures were read off the screen:

| Maze start view, 6309 | Pass 1 (T) | Clear | Lines | Rest |
|---|---|---|---|---|
| Tandy CoCo 3, GIME87 | 67,786 | 8,867 | 12,951 | 45,968 |
| XRoar 1.13.1 | 67,786 | 8,867 | 12,834 | 46,085 |

Pass 1 and clearing are identical. Of the four passes, only pass 3 (no line drawing) differs, by one field over 256 frames: 117 cycles per frame, about 0.2%. So, for this program, XRoar's timing matches the real machine to within what P can resolve.

The cube was also profiled, but turned by hand to another angle than the XRoar runs, so only its clearing compares: 7,583 cycles per frame on both. Lines and rest depend on the angle.

What this doesn't show: both sides turn fields into cycles with the same 29,868 cycles per field, so the comparison checks how much work fits in a field, not that number itself.

### v0.4.1 against v0.4.0 and v0.3.0

v0.4.0 changed both the shallow and the steep line loops; v0.4.1 keeps the shallow change and puts the steep lines back to v0.3.0's code, which gives back 1,088 bytes of RAM (see [Steep lines](#steep-lines-more-down-than-across)).

The line test in fields (64 passes). v0.3.0 and v0.4.0 in XRoar Online; v0.4.1 in XRoar 1.13.1 (see [How these were measured](#how-these-were-measured)). The same v0.4.1 binary gave the same counts in both.

| Lines | 6809 v0.3.0 | 6809 v0.4.0 | 6809 v0.4.1 | 6309 v0.3.0 | 6309 v0.4.0 | 6309 v0.4.1 |
|---|---|---|---|---|---|---|
| Shallow | 152 | 147 | 147 | 145 | 138 | 138 |
| Steep | 290 | 271 | 291 | 218 | 209 | 218 |
| 45 degrees | 216 | 196 | 195 | 210 | 189 | 189 |
| Vertical | 166 | 166 | 166 | 155 | 154 | 154 |
| Short, 4 pixels | 27 | 26 | 27 | 23 | 23 | 23 |

Cycles per frame, v0.4.0 and v0.4.1 both timed in XRoar 1.13.1, same settings:

| | 6809 v0.4.0 | 6809 v0.4.1 | 6309 v0.4.0 | 6309 v0.4.1 |
|---|---|---|---|---|
| Cube, full, hidden removed | 24,267 | 24,267 | 20,534 | 21,000 |
| Cube, full, wireframe | 26,134 | 26,601 | 22,401 | 22,401 |
| Icosahedron, full, hidden removed | 38,268 | 38,735 | 32,201 | 32,201 |
| Icosahedron, full, wireframe | 42,468 | 42,935 | 35,468 | 35,468 |
| Dodecahedron, full, hidden removed | 36,868 | 36,868 | 30,334 | 31,268 |
| Dodecahedron, full, wireframe | 39,668 | 40,135 | 33,134 | 33,601 |
| Maze, start view | 94,737 | 95,204 | 67,669 | 67,669 |
| Maze, cell (7,4) | 74,670 | 75,136 | 55,069 | 55,535 |

v0.4.1 is 0 to 2 timer steps (0 to 934 cycles, at most about 3%) slower per frame than v0.4.0; frame rates didn't change beyond run-to-run spread. Against v0.3.0, 45-degree lines keep v0.4.0's gain of 9-10%, and shallow lines 3-5%.

The objects keep turning while they're timed, and the timing window doesn't start at the same angle in every run, so the same build can differ by a step between runs: the 6809 cube gave 24,734 for v0.4.0 in XRoar Online and 24,267 in XRoar 1.13.1.

**Same pixels.** The line loops are meant to make exactly the same choices in every version. To check, frames were compared byte for byte at the same settings: the three objects, hidden lines on and off, at three angles each, rows 24-175 (18 frames), and the maze at six views, rows 8-183 (6 frames).

- v0.4.0 against v0.3.0: the 18 object frames on both CPUs and the 6 maze frames on a 6809, in XRoar Online. All matched. (One stored v0.3.0 frame, the first cube, didn't match at first; v0.3.0 loaded again gave the same frame as v0.4.0, so the stored one was the odd one out.)
- v0.4.1 against both: all 24 frames on a 6809 (XRoar Online and XRoar 1.13.1), and all 24 on a 6309 (XRoar 1.13.1), where the maze frames were also taken from v0.3.0 and v0.4.0. All matched.

The maze isn't drawn quite the same on the two CPUs: five of the six views differ between the 6809 and the 6309, in every version. The 6309 projects and clips with its own multiply and divide (`MULD`, `DIVQ`), which round differently from the 6809 routines. How big the differences are hasn't been looked at.

**Not done: drawing steep runs.** Drawing each run of rows in one go (a run-slice line) was looked at instead. Counted from the code, not measured, it only beats the loops above for runs of 7 rows or more. Those are the steepest lines, so it wasn't written.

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

- **Scripts:** from v0.5.0 the scripts are in the repo, in [`tools/xrtest`](../tools/xrtest); [TESTING.md](TESTING.md) says how to run them. For v0.6.0, `make bench` produced the line, objects and maze tables, `make check` the pixel checks, and `run.py grid` the grid-mode sweeps.
- **Emulator, from v0.4.1:** XRoar 1.13.1 built from source without a display, Tandy CoCo 3 (`-machine coco3`) with the CoCo 3 and Disk BASIC 1.1 ROMs dumped from a real machine, run as fast as it goes (`-no-ratelimit`) and driven through its GDB target: the scripts read and write memory and registers, and use breakpoints to change modes at a safe point and to count frames. The program is loaded from the release disk with `LOADM"VECTOR3D"`, typed in by XRoar. For the 6309, `-machine-cpu 6309`. The same v0.4.1 binary gave the same line-test counts here as in XRoar Online.
- **Emulator, before v0.4.1:** XRoar Online (the WebAssembly build), Tandy CoCo 3 with Disk BASIC 2.1 and RS-DOS, RGB monitor, on 11 December 2026. For the 6309, the same page with `-machine-cpu=6309`.
- **Clock:** 1.79 MHz, set by the program.
- **Pictures:** from v0.4.0 on, the pictures are drawn from the frame buffer read out of emulated memory, one pixel to a 3×3 square, so they show exactly what was in memory, in the emulator's green. The raster-bar picture is a screenshot of XRoar Online's window, because the border isn't in the frame buffer; it was taken for v0.4.0 and not re-taken for v0.4.1, whose objects code and raster bars are unchanged.
- **Running the tests:** the figures were read straight from the program's variables in emulated memory. To change mode and settings for the runs, the program's variables were set and it was restarted at the mode's entry point, rather than pressing keys. The keys were tried separately, in XRoar. v0.4.0 and v0.4.1 change no keys, and they weren't tried again for them. H and ENTER (v0.8.0) were tested in the scripts by setting their bits in the key table just after the key scan, in each demo: each opened that demo's page, and BREAK on the page went back to the demo (the line test without running again); at the menu they do nothing. W was tested the same way in the objects demo, entered from the menu with the 2 key so the setting starts as the program sets it: the first W shows the wireframe (all 12 cube edges, `WIRE ON`), the second removes hidden lines again. An earlier test set the setting to $FF first and missed that W didn't work from start-up; Daniel found it on the real machine. C was tested the same way in v0.8.0 in the menu, the objects and the maze: each press moves the line colour (palette register $FFB1) to the next of its four colours, and the mode stays the same. None of the v0.8.0 keys has been pressed by hand yet. The keys added in v0.6.0 (F, G, V and the arrows in grid mode) were tried by hand on 12 December 2026 on the original Tandy CoCo 3 (GIME87, 6309), in smooth and grid modes, and worked; no figures were recorded. In the scripts, they were tested by setting the variables they set, and the grid moves by setting the arrow bits in the key table just after the key scan. The P key added in v0.5.0 was tried by hand on 11 December 2026, in XRoar on a PC and on a real CoCo 3, and worked in both. Its handling was also tested in the scripts, by setting P's bit in the program's key table just after the key scan. On v0.3.0: D in both modes. On v0.2.0: 1, 2, 3, BREAK (Esc), the arrows in the objects mode and the maze, and A. On v0.1.0: Space, E, H, T, B and C; their code hasn't changed since.
- **Not measured:** anything on real hardware, and the 29,868 cycles per field (262 lines × 114 cycles) that turn field counts into cycles. If the GIME runs a different number of lines, every cycle figure scales with it.
- **The interrupt:** the 60 Hz handler runs during every test, and its cycles are counted in: about 40 cycles a field, roughly 0.13%. That's an estimate from the code.

## What isn't done yet

- **Real hardware:** one timing comparison so far, the P profile on a 6309 (see [On a real CoCo 3](#on-a-real-coco-3)), which matched XRoar to within one field. v0.6.0's grid mode, view depth and fixed rates have run on the same machine, but without figures recorded. The line test, T timings and frame rates haven't been measured on real hardware, nor anything on a 6809, and 29,868 cycles per field is still an assumption.
- With three buffers, frames are shown for one field or two, unevenly. Whether that judder shows on a real screen hasn't been looked at.
- **The maze's maths, still.** Even with the grid tables, the rest of a maze frame is about 54,000 cycles on a 6809 at the start view. The call counts above account for the projections and lookups; the rest, about 35,000 cycles, is the portal walk itself (visiting cells, corner flags from the map, ordering and clipping walls). That's where a 6809 would have to get faster to hold 20 frames a second in every pose at depth 4, or 30 at all.
- **Map lookups:** `cellat` is called about 105 times a frame (about 5,000 cycles on a 6809). Wall and corner flags worked out in advance per cell would cut most of them.
- **The objects' maths:** 44-48% of the icosahedron's and dodecahedron's frames.
- Every line is drawn with OR, so erasing clears whole rows (a quarter to a third of an object's frame). Erasing only the bytes each line touched isn't written yet.
- Shallow lines that step every pixel (near 45°) still cost about 28 cycles a pixel on a 6809, and each line about 394 cycles to set up. Lines are 16-34% of a frame, so these come after the maths.

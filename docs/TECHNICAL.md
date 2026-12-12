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
| `$4200-$5F02` | hand-written code (`src/main.asm`, `src/modes.asm`) and work areas; 237 bytes are left before the guard |
| `$5FF0-$5FFF` | guard: the band clear may write up to 6 bytes below the screen window |
| `$6000-$7FFF` | the buffer being drawn, through MMU slot 3 (`$FFA3`): one of physical blocks `$30`, `$31` and `$32` |
| `$6000-$66E7` (load only) | the help pages (from v0.7.0), and from v1.0.0 the menu's and the line test's texts (used rarely, and RAM below the screen window is short; code refers to them as `label+HOFS`), loaded by `LOADM` into free BASIC RAM and copied to `$B800` first thing at start-up; there's no room for them below the screen window |
| `$B800-$BFFF` | the help pages at run time, in block `$34` (1,768 of 2,048 bytes used) |
| `$C000-$DFFF` | grid pose tables 7-10 (from v1.0.0), in physical block `$35`, mapped through slot 6 (`$FFA6`) at start-up |
| `$8000-$B7FF` | the maze's grid pose tables (from v0.6.0), in physical blocks `$33` and `$34`, mapped through slots 4 and 5 (`$FFA4`, `$FFA5`) at start-up. BASIC's RAM copy of its ROM normally sits there; the program doesn't use BASIC. Both blocks exist on a 128K machine |

The generated code goes first at a fixed address, so editing the hand-written code doesn't move the tables. In v1.0.0 it ends at `$4134`; the build stops if it ever reaches `$4200`, where the hand-written code starts.

## Screen and buffering

The GIME runs 256×192 with 2 colours (`$FF98=$80`, `$FF99=$08`): 32 bytes a row, 6144 bytes a screen. That mode was chosen because:

- the whole screen fits in one 8K MMU block, so the back buffer is always at `$6000` and a pixel's address is `rowtab[y] + x/8`;
- a shallow line can build a byte in a register and write it once per 8 pixels;
- clearing is 6K, not 24K as it would be with 16 colours.

There are three buffers, in physical blocks `$30`, `$31` and `$32`. The main loop draws into whichever is mapped at `$6000`, then queues it to be shown. The 60 Hz interrupt (PIA0 field sync) shows a queued buffer by writing its start address to `$FF9D/$FF9E`, and counts fields. You never see a frame being drawn.

- **Three buffers (the default).** One is on show, one may be queued, and the third is being drawn. The next frame can start at once instead of waiting for the screen, so a frame that takes 1.3 fields runs at about 45 frames a second instead of 30. The catch is uneven pacing: some frames stay up for one field and some for two.
- **Two buffers (key B).** The next frame waits until the last one is on show. Every frame stays up for a whole number of fields, so the rate steps between 60, 30 and 20.

Only one buffer can be queued at a time. If a frame finishes while another is still queued, it waits for the next field.

### Fixed frame rate (key F)

F steps through free, 60, 30, 20 and 15 frames a second: a frame goes to the screen every 0, 1, 2, 3 or 4 fields. The status lines show `RATE:30` and so on, `RATE:FREE` when free (objects: third row; maze: top row). Frames are given fields `nextq`, `nextq + N`, `nextq + 2N` and so on. A frame that's ready early waits for its field. One that misses it goes at once and is counted in `late`, and the next ones are timed from there, so a slow frame shifts the beat rather than making the following frames hurry. It works with two or three buffers. The setting is kept when changing mode.

A fixed rate is only steady if the slowest frame fits in N fields. For the maze, the slowest frames were found by timing every pose of grid mode: see [Grid mode](#grid-mode-key-g).

Text is 8×8 characters in a font of our own. It's drawn only when it changes, into each buffer in turn, and the 3D area avoids the text rows, so text normally costs nothing.

The FPS figure changes every 32 frames, and until v1.0.0 that redrew all the text, in each of the three buffers in turn: clearing the text rows, printing every item, and turning the numbers into text with a 32-bit division per digit. Those three frames each took about 16,300 cycles longer in the maze on a 6809 (13,800 on a 6309), half a field on top of a frame of about 2.5, and about 32,400 longer for the objects (26,100 on a 6309), a whole extra field. In the maze that showed as a slight hitch every second or so; Daniel noticed it on the real CoCo 3. Now, when only the FPS figure has changed, `fpsonly` reprints just that figure where the last full redraw put it (`fpsat`). It's always 4 characters (a leading space for figures under 10), so a shorter figure leaves nothing behind and the compass after it in the maze stays put, and each character overwrites its whole cell, so nothing is cleared. Its digits come from subtracting 100s and 10s. Measured the same way (128 frames with it in every frame, against 128 with no text): about 700 cycles a frame in the maze on either CPU, and under 1,000 for the dodecahedron; one step of that measurement is 233 cycles. The in-place figure was checked against a full redraw pixel for pixel in all three buffers, for figures growing and shrinking (58.1, 9.9, 60.0, 0.5), in the objects and the maze on both CPUs. Everything else is still redrawn in full when it changes, which only happens after a key. In the objects mode the text is rows 0-23 and 168-191; in the maze, rows 0-7 and 184-191.

### Speed doesn't depend on the frame rate (v1.0.0)

Until v1.0.0 everything moved a fixed amount per frame: a spinning object turned 2 and 1 steps, a held arrow 3; in the maze a held arrow turned 3 steps and walked about 2 units, and a grid step took 4 frames and a turn 8. So anything that changed the frame rate changed the speed: the CPU, two or three buffers, the F setting, the zoom, the object, the view depth, even how much of the maze was in view. Daniel noticed it on the real CoCo 3.

Now motion is per field of time. `beginframe` works out `dt`, the fields since the last frame began (from the interrupt's field count, `tick`), at most 8, so a pause or one very slow frame doesn't make a jump. Each frame moves `dt` fields' worth:

| What | Speed (per field) | Per second | Before (per frame) |
|---|---|---|---|
| Objects, spinning | 2 and 1 steps of 256 | 120 and 60 steps | 2 and 1 |
| Objects, arrows | 3 steps | 180 steps | 3 |
| Maze, smooth, turning | 1.5 steps (`yaw` has a fraction byte, `yawf`) | 90 steps, a full turn in 2.8 s | 3 |
| Maze, smooth, walking | sin and cos × 4·dt / 32 in 1/16 units: up to 0.99 units | about 60 units, a cell a second | sin and cos / 4: up to 2 units |
| Maze, grid | one sub-step every 2 fields | a step in 0.13 s, a 90° turn in 0.27 s | one sub-step a frame |

The objects keep their old speed at 60 frames a second, which the cube runs at. The maze's speeds are about what a 6809 gave before at the start view (34 frames a second): both a little slower than then (it gave about 100 steps and 67 units a second). Walking carries the bits shifted out of each frame's step to the next (`mrx`, `mrz`); dropped, they would cost up to 1/16 of the speed at one field a frame and 1/64 at four. At most a frame walks 8 units (dt 8), inside the 12-unit collision radius, so a slow frame can't step through a wall.

Grid mode has to land on the poses that have tables, so it can't move by a fraction of a sub-step. Its time goes into `gacc`, and every 2 fields of it makes one sub-step, so a frame makes none, one or several. A step always takes 8 fields and a turn 16, but at some frame rates the motion is less even than before: at 20 frames a second (3 fields a frame), frames alternate between 1 and 2 sub-steps. When a step or turn ends with an arrow still held, the next one starts at once with the time left over; with no arrow held, the left-over time is dropped, so a new step starts at once.

`run.py speed` checks this (see [TESTING.md](TESTING.md)). Measured in XRoar on both CPUs, holding the keys for 360 fields (60 for walking) with two and three buffers at free, 30, 20 and 15 frames a second, and the objects at zoom 3 too (where the frame rate falls to 30-54): the spinning object moved 2.000 steps a field (1.994-2.006 where the 360-field window cut a frame), steered 3.000, a smooth turn 1.478-1.500 (1.5 expected), and walking along an axis 15.87 sixteenths of a unit per field of `dt` (15.875 expected; 14.000 at a slant whose cosine is 112/127, as expected). A grid turn moved 4.00-4.04 steps of yaw a field (4 expected) at every setting and depth 7 and 4, and every frame of every grid step and turn was on a table pose. Grid turn frames still match a fresh render of their pose (120 frames each at two and three buffers, free, 20 and 15 frames a second, both CPUs). During a T or P run `dt` is held at 1, so a timed object turns 2 and 1 steps per frame as it did before: frames there are shorter than a field, and per field it would turn by uneven amounts, so the timings would cover different angles from run to run. Everything above is measured with that build. The cost: working out `dt` adds about 45 cycles to each frame on a 6809 (counted from the instructions, not measured; under a tenth of a timer step), and the code 76 bytes, plus 6 bytes of direct page (237 bytes of RAM left below the screen window, 313 before). The pictures and all timings are otherwise unchanged; the [Objects](#objects) table was timed again, and moved by at most one timer step (467 cycles) from the build before, as runs do; the P figures moved by at most one of their steps (about 117 cycles), and the profile picture was re-taken.

On the real CoCo 3 (6309) the final build ran well by eye; the speeds weren't measured there.

### On-screen status

Status text is written as `NAME:VALUE` pairs split by `, `:

| Where | Row | Example |
|---|---|---|
| Objects | 1 | `OBJ:CUBE, BUF:3, FPS:58.1` |
| Objects | 2 | `ERASE:FULL, WIRE:OFF, SPIN:MAN` (or `AUTO`) |
| Objects | 3 | `CPU:6809, ZOOM:1, RATE:FREE` |
| Objects | 22 | `T:24617` after T, or the P result |
| Maze | 1 | `BUF:3, FPS:31.4, DIR:NE`; with a fixed rate `BUF:3, RATE:30, FPS:31.4, DIR:NE` |
| Maze | 24 | `T:55069, VIEW:7, SMOOTH, H:HELP` (`GRID` in grid mode), or the P result |
| Line test | 1 | `LINE TEST, CPU:6809` |
| Menu | 5 | `CPU:6309, NATIVE MODE` |

The FPS figure is always 4 characters (`FPS: 9.5`), so it can be redrawn on its own without moving anything after it (below). In the maze, `DIR:` is the compass point the camera faces (N, NE, E … NW; north is +z on the map, yaw 0), so that a wall filling the view up close doesn't leave you without your bearings. It is redrawn on its own too, when it changes: about 466 cycles in that frame on a 6809 and 233 on a 6309, measured the same way as the FPS figure. The maze's top row has no room for `RATE:FREE` as well as the compass, so it shows the rate only when it is fixed. The key reminders at the bottom use the same form (`O:OBJ, H:HELP, BREAK:MENU`). The maze has only its top and bottom rows for text, so it leaves out the CPU (the menu shows it). The P result is too long for spaces after its commas: `T:22517,C:7700,L:7934,R:6883`.

### The fence

A dotted outline marks the area each demo draws and clears in:

- **Objects:** a box around the area the current zoom can reach (see [Zoom](#zoom-key-z)), with dotted rows just above and below it and a dot every 4 rows two pixels outside each side.
- **Maze:** dotted rows 8 and 183. The maze draws the full width, so the screen's edges are its sides.

The dots are drawn once into each of the three buffers when the mode starts, and no frame draws or clears them again:

- The objects' clear covers only the box, and nothing is drawn outside it.
- The maze clears rows 10-182. The near plane is 47.5 units (it was 47), so the nearest walls reach rows 10-182, and the full-height corner lines were shortened to match.
- A band clear can zero up to 6 bytes of the row before its band (it writes 7 bytes at a time, downwards). The maze's 3D clear spills into row 9, which nothing draws in. Only the maze's bottom text clear reaches a fence row (183), so the text code puts that row's dots back whenever it redraws the text, which only happens when the text changes.

`tools/xrtest` checks this: in every frame tested, every fence dot must be there and no pixel may be lit outside the box apart from the fence and the text.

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

The objects don't clear whole rows any more (from v1.0.0): they clear only their box (`boxclr`). Each box is 14 or 21 bytes wide, a whole number of 7-byte pushes, so a row is two or three `PSHU`s and nothing outside the box is touched. A loop then steps U up a row (`LEAU -18,U` or `LEAU -11,U`), about 14 cycles a row on top of the pushes. Band erase (key E) clears the rows drawn last time, inside the box.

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

The arrow keys add or take 3 (of 256 steps to a turn) from the two angles for each field they're held (3 a frame before v1.0.0): left and right turn the object round its upright axis, up and down tip it. Steering stops the automatic spin; `A` starts it again. Nothing else in the drawing changes, so the timings below hold whether it's spinning or steered.

### Hidden lines

Each face's three first corners give a cross product on screen. An edge is drawn if either of its two faces faces you. That's exact for convex objects.

### Zoom (key Z)

Z steps through three sizes: 1.0, 1.3 and 1.6 times the original. The compiled vertex code refers to an object's coordinate values only by their place in its value table, so each zoom is just another table of the same values, scaled (`ov_cube` holds three: ±40, ±52, ±64). Choosing a zoom points at a different table; no code changes and nothing per frame costs more for it. A bigger object costs more only because its lines are longer and its box is bigger.

`tools/gen.py` works out each zoom's box from a worst case, not from sampled angles. A point at distance R from the centre lands at most `(t × rr) >> 8` pixels out, where t is its turned coordinate and rr the reciprocal for its depth. Every integer (t, z) within R + 1 of the centre is tried, for the largest object at that zoom, and 1 pixel is added for rounding. Then the box is widened to whole 7-byte pushes:

| Zoom | Largest R | Box rows | Box x | Drawn at most (measured) |
|---|---|---|---|---|
| 1 | 69.3 | 55-137 | 72-183 | rows 58-135, x 91-163 |
| 2 | 90.1 | 41-151 | 72-183 | rows 46-147, x 77-177 |
| 3 | 110.9 | 27-165 | 40-207 | rows 31-162, x 62-193 |

1.6 is as far as it goes: the depth index into the reciprocal table is `z - 16` in 8 bits, so z can't be nearer than -112, and the cube's corner at zoom 3 reaches -111. The build stops if a zoom would go past that. The measured extents are from every object at 128 angles each, in all four erase and hidden-line settings, on both CPUs.

Z starts the mode again with the new box (which clears and re-fences the buffers), keeping the object, angles and other settings.

## The maze

The camera only turns left and right, and the eye is half way up the walls. That gives three short cuts.

1. **The grid comes for free.** In front of the camera, grid point (i,j) is at `X0 + i·U + j·V`, where U and V are one cell along each axis, turned. Two small tables (`tabC`, `tabS`) hold the multiples, so every grid point costs four additions and no multiplications.
2. **Walls are symmetric.** The top of a wall is as far above the middle of the screen as its foot is below. One reciprocal gives both.
3. **Portals for hidden lines.** Drawing starts in the camera's cell with the whole screen as its window. For each of the cell's four sides that faces the camera:
   - if the next cell is solid, the wall is drawn, clipped to the window;
   - if it's open, its side is projected, the window is narrowed to it, and that cell is drawn the same way.

   Nothing behind a wall is ever looked at, so there's no sorting and no per-pixel depth.

### Corners (v1.0.0)

Up to v0.8.0 the window through an opening was widened by one pixel each side (`max(wl, sxa-1)`, `min(wr, sxb+1)`). Walls seen through it were then cut off one pixel past the corner line, so their top and bottom lines stuck out past the corner, and openings hidden just behind a corner still let the renderer walk into the cells beyond, only to clip everything there away. The window is now exactly the opening: the corner line and the walls behind it end at the same projected x.

`run.py corners` checks every grid pose for lines that touch a corner line from both sides part way down it (overshoot) or stop one pixel short of it (gap). It's a heuristic, so flagged poses were looked at one by one:

| | Overshoot, depth 7 | Overshoot, depth 4 | Gap, depth 7 | Gap, depth 4 |
|---|---|---|---|---|
| v0.8.0 (both CPUs) | 1,588 poses | 1,162 poses | 22 poses | 0 |
| v1.0.0 (both CPUs) | 0 | 0 | 2 poses | 0 |

The two gaps left are where the view depth ends: the corridor goes on, but drawing stops 7 cells in, one or two pixels before a nearer corner. At depth 16 they go away. The pictures are otherwise the same: across the six benchmark views, the old version had 2-8 extra pixels per view, all of them overshoot.

What it saved: in the start view the renderer visited 13 cells and handled 18 walls before, and 8 cells and 13 walls now. The figures are in [Results](#maze).

### Blank frames near walls and doorways (v1.0.0)

Walking through the maze, the whole picture blinked about once a second: a few frames with most of the walls missing. Daniel saw it on the real CoCo 3 and in XRoar, only in the maze and only when moving, and filmed it. Driving the camera through the maze in XRoar, moving and turning as a player would, gave about 40 blank or nearly blank frames in 2,500, identically on both CPUs. All of them came from two faults at the near plane:

1. **Openings very near the camera.** Openings are clipped at `ZPORT` (2 units) before their ends are projected. With the camera within about a unit of an opening, at an angle, one end is behind the camera; clipping moved it to 2 units in front, where it can land off the same side of the screen as the other end. The opening was then judged invisible and nothing beyond it was drawn: a blank frame. But the part of the opening between 2 units and the camera is still in view, and as it gets nearer its screen position runs off to the edge on the side where the opening's line crosses the camera's own plane (Z = 0). So the clipped end's screen x is now that edge. The crossing point is `X0 = Xv + (Xc - Xv) × (0 - Zv) / (Zc - Zv)` (v the end in front, c the clipped one, one multiply-divide, only in frames where an opening is clipped). If X0 is within a unit of the camera, the line passes all but through the eye and its side can't be trusted: the camera is standing in the doorway, so it looks through with the whole window in its own cell, as the old code did when both ends were near, and not at all deeper down (a line through the eye is seen edge-on).

   Two attempts on the way failed, and the checks below caught both. A rule that picked the edge from which side of the cell the opening is on (no arithmetic) is only right when both corners are in front of the camera: a point behind the camera projects mirrored, and in benchmark view 1 it drew walls that a near wall should hide. And every version until the last treated `nclip`'s "nothing clipped" (0) as "end b clipped", which moved ends that were never clipped; that broke three of the six benchmark views. The final version draws those six views pixel for pixel as before.
2. **Walls seen edge-on**, with both ends on the same screen column after clipping, were skipped, corner lines included. They now draw their corners. This also covers a wall end at exactly the near plane (`ZNEAR`, 47.5 units): ends nearer than that get a full-height corner line, ends further away the wall's own, and an end at exactly that depth clipped the wall to no width, so it had neither.

   A third change, counting an end at exactly `ZNEAR` as near, was made on the way and then taken out again: with the edge-on fix in place it changed nothing. That was checked by building the program three times, each with one of the fixes taken back out, and walking each the same 2,500-frame route: without the near-opening fix 29 frames were wrong, without the edge-on fix 1 (and its own test pose was blank), without the `ZNEAR` change none, and its own test pose still drew its corner.

After the fixes, the same walks (three random routes of 4,000 frames, both CPUs) were checked again, and every frame much emptier than both its neighbours was compared with the floating-point reference renderer `tools/refview.py`. The ones left are correct: the camera faces a wall from close up, the wall fills the screen and its edges are off it, and the reference draws nothing either. One frame in the first test differed: a corner the reference puts 3 pixels inside the left edge lands about 9 pixels outside it here. That's precision, not logic: `campre` takes the camera's position in whole units (the sixteenths are dropped), which moves a corner a few units away by a few pixels. It's listed under [What isn't done yet](#what-isnt-done-yet).

The checks were scripts run for this release (`/tmp`, not in the repo); the walking drives the program's own movement code by setting the arrow bits in the key table before `movecam`.

### Grid mode (key G)

G switches the maze between smooth movement and grid steps; the bottom line says `GRID` or `SMOOTH`. In grid mode the camera stands in the centre of a cell facing along an axis:

- **UP / DOWN** step one cell forward or back in 4 sub-steps of 16 units, **LEFT / RIGHT** turn 90° in 8 sub-steps of 8/256 of a turn. From v1.0.0 each sub-step is 2 fields of time, so a step takes 8 fields (0.13 s) and a turn 16 (0.27 s) at any frame rate (see [Speed doesn't depend on the frame rate](#speed-doesnt-depend-on-the-frame-rate-v100)). Holding the key keeps going. A step into a wall isn't taken.
- Changing to grid mode snaps the camera to the centre of its cell and the nearest axis.
- **V** sets how many portals deep the maze is drawn: 7 (the default, as before), 5, 4 or 3. The bottom line shows it (`VIEW:7`). Beyond that depth nothing is drawn, as in classic dungeon crawlers.

#### Grid pose tables

In grid mode the camera is only ever in one of 11 poses relative to its cell, apart from which way it faces:

| Pose | Where | Yaw |
|---|---|---|
| 0 | centre | on the axis |
| 1-3 | centre | 16, 32, 48 past it (the in-between frames of a turn) |
| 4-6 | ¼, ½, ¾ of a step along it | on the axis |
| 7-10 | centre | 8, 24, 40, 56 past it (from v1.0.0: turns take 8 sub-steps) |

Turns take 8 sub-steps of 11.25° from v1.0.0 (4 of 22.5° before); steps still take 4. A 90° turn in 4 frames moved nearly every line on the screen by a long way from one frame to the next, and at 30 frames a second the eye, a camera and an LCD all see two such frames at once, which looked like lines left on the screen (Daniel filmed it). In XRoar every frame of a turn was the same as a fresh render of its pose (120 frames of turns and steps on each CPU), so nothing was really left behind: the steps were too big. Poses 7-10 give the extra angles their own tables, so turning frames are as fast as any other grid frame.

At start-up the program works out, for each of the 11, every lattice point the maze can ask for (16 × 16), with its own `getpt` and `projx`: camera-space X and Z, screen x and the reciprocal, 8 bytes each, 2 KB a pose, 22 KB in all. That takes 55 fields on a 6809 and 33 on a 6309, counted to the first frame of the menu (35 and 21 with v0.6.0's 7 poses). In grid mode, each frame:

- `getpt` looks the point up instead of working it out. A pose facing another way is the same pose with the grid turned, so the indices are mapped per facing: (u, v) = (a, b), (15−b, a), (15−a, 15−b) or (b, 15−a). Half a step facing −z or −x, the camera is exactly on a cell boundary, v is one less, and the one row that falls off the table is worked out instead. The mapping was checked in Python against the program's own arithmetic: every looked-up point is the same X and Z, to the bit.
- `projx` gives the stored answer when it's asked for exactly the X, Z of one of the last two points looked up, and works it out otherwise (a clipped end, say). Same routine, same inputs: the same answer.

Smooth mode doesn't use any of this: the seven calls to `getpt` and `projx` are re-pointed only while a frame is in a table pose, the way P switches stages off. Smooth mode pays only the check, about 30 cycles a frame.

**Same pictures:** every pose grid mode can show (4,814 of them from v1.0.0: each open cell's centre at 32 yaws, and the in-between frames of every step; 2,830 with v0.6.0's 16 yaws) was drawn with the tables on and off, at depths 7 and 4, on both CPUs. All were identical.

#### What the tables saved, and what they cost

Before building them, the maze's maths was measured by calling one routine twice in a build and timing the difference (the picture stays the same). On a 6809, at the start view: projecting a point (`projx`) about 305 cycles, 60 calls a frame; working out a grid point (`getpt`) about 116 cycles, 64 calls; map lookups (`cellat`) about 50 cycles, 105 calls; the divides were only 7 calls. With the tables, in grid mode (P, pass 1):

| View (grid mode, depth 7) | 6809 without → with | 6309 without → with |
|---|---|---|
| Start | 94,970 → 78,636 (−17%) | 67,786 → 62,419 (−8%) |
| Cell (7,4), facing −x | 80,153 → 68,019 (−15%) | 55,535 → 51,918 (−7%) |

The 6309 gains less because its `MULD` makes projecting cheap already. A first version of the lookup, with one general routine for all facings, saved only 10% on a 6809 and nothing on a 6309; one short routine per facing doubled the saving. The cost: 14 KB of RAM in blocks `$33-$34` (22 KB in `$33-$35` from v1.0.0), 929 bytes more code (1,014 bytes left below the screen window then), and the start-up time above.

#### Slowest frames

Every grid pose timed with T, with the tables, cycles per frame:

| Depth | CPU | Median | Worst | Fit 3 fields (20 fps) | Fit 2 fields (30 fps) |
|---|---|---|---|---|---|
| 7 | 6809 | 47,602 | 181,541 | 93.4% | 69.5% |
| 7 | 6309 | 37,335 | 135,339 | 98.4% | 86.4% |
| 4 | 6809 | 45,735 | 113,871 | 99.2% | 81.7% |
| 4 | 6309 | 35,934 | 84,003 | 100% | 96.7% |

v1.0.0, all 4,814 poses, including the 1,984 in-between angles of the 8-frame turns. On the 2,830 poses of the 4-frame turns, the same v1.0.0 renderer measured medians of 49,002, 37,801, 46,202 and 36,868 and worst poses of 179,674, 134,872, 113,405 and 82,603. The slowest new pose is one of the in-between angles (216, half way between 208 and 224), on the same corridor. The slowest poses all look along the long corridor in row 1 of the map, where a deep view sees nearly every cell. v0.6.0 measured, in the same order, medians of 48,535, 38,268, 46,202 and 36,868 and worst poses of 177,341, 134,406, 109,671 and 81,670 cycles; depth 5 (v0.6.0 only) 47,602 / 134,872 on a 6809 and 37,801 / 103,137 on a 6309. Before the [blank-frame](#blank-frames-near-walls-and-doorways-v100) fix, the same build measured medians of 47,602, 37,801, 45,268 and 36,401 and worst poses of 175,941, 133,005, 108,738 and 80,736: the corners fix gains grid poses about 1% (standing in a cell's centre facing along an axis rarely leaves an opening just behind a corner), and the blank-frame fix costs 1-4%.

T leaves out the text, so the rates were also run as the program runs them, text included, 240 fields at each of the 30 slowest poses and 30 random ones (depth 4, v1.0.0, `run.py rates`):

| CPU | Rate | Slowest 30 poses | Random 30 poses |
|---|---|---|---|
| 6809 | 20 fps | 702 of 2,157 frames late | none late (2,400) |
| 6809 | **15 fps** | **none late** (1,800 frames) | none late (1,800) |
| 6309 | 30 fps | 1,445 of 2,861 late | none late (3,600) |
| 6309 | **20 fps** | **none late** (2,400 frames) | none late (2,400) |

So with a view 4 cells deep, every pose of this map fits in four fields on a 6809 and three on a 6309, and with the text as well, 15 frames a second on a 6809 and 20 on a 6309 lost no frames at the slowest poses. Measured in XRoar; a different map with longer open views would need checking again (`run.py grid`).

### Tried and taken out: a projection cache

A grid point is shared by up to four walls and portals, so v0.3.0 tried keeping each point's projection for the frame (screen x and the reciprocal, with a frame stamp per point) and reusing it. The picture was the same, pixel for pixel, at six views. But it was slower: on a 6809, 97,071 cycles per frame at the start view against 95,670 without it, and 76,070 against 75,603 at the second view. Points aren't reused often enough in these views to pay for looking them up and stamping them, so the cache was taken out again.

Walls closer than 47.5 units (47 before v1.0.0) are clipped there, which keeps every wall's top and bottom on the screen. A corner line is drawn only where the wall changes direction, so a long straight wall is one pair of lines.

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
2. **Raster bars (key R).** The border changes colour at each stage. In the objects mode: blue while clearing, red while working out the picture, green while drawing lines, white while drawing text. In the maze, working out and drawing are one stage (red). The height of each band is its time; a frame that takes several fields fills the border several times over.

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

A stage is switched off by writing `RTS` over the first byte of its routine (`clearband` and `boxclr`, `line`) for the pass, and the byte is put back afterwards. So a normal frame pays nothing for the feature. From the passes:

- **clear** = pass 1 − pass 2
- **lines** = pass 1 − pass 3: drawing only. Working out which lines to draw, projecting and clipping stay in the rest.
- **rest** = pass 1 − clear − lines: the maths (turning, projecting, hidden-line tests, the maze's portals and clipping), plus the frame's own overheads.

Pass 4 measures the rest directly. Comparing it with the rest worked out from the other passes checks that the stages don't interact: in the runs below they agreed to within two fields (234 cycles).

The result replaces the timing line: `T:24617,C:8400,L:8050,R:8167` (above the keys in the objects mode, the bottom row in the maze), until T is pressed. 256 frames make one field worth about 117 cycles per frame, four times finer than T. Leaving the mode, BREAK, B or T during a run ends it and puts the routines back. The full figures are in memory too (`pres`, `pclr`, `plin`, `prst`; see the map file), which is how the scripts in [TESTING.md](TESTING.md) read them.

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

Cycles per frame from the T key: 64 frames, drawn without waiting for the screen and without text. The objects keep turning while they're timed, so a figure belongs to the stretch of turning it was timed over; the same build can differ by a timer step between runs. The README's pictures were taken with the object held still at one angle, so the figures shown in them differ from the table.

"Full" clears the zoom's whole box every frame. "Band" clears only the rows drawn into that buffer last time, inside the box. v1.0.0, XRoar 1.13.1:

| Zoom | Object | Erase | Lines | 6809 cycles | 6309 cycles | 6809 fps, 3 / 2 buffers | 6309 fps, 3 / 2 buffers |
|---|---|---|---|---|---|---|---|
| 1 | Cube (8 vertices, 12 edges) | full | hidden removed | 19,600 | 16,334 | 59.7 / 59.7 | 59.7 / 59.7 |
| 1 | Cube | full | wireframe | 21,000 | 17,267 | 59.7 / 59.7 | 59.7 / 59.7 |
| 1 | Cube | band | hidden removed | 18,667 | 15,867 | 59.7 / 59.7 | 59.7 / 59.7 |
| 1 | Icosahedron (12, 30) | full | hidden removed | 33,134 | 27,534 | 52.9 / 29.7 | 59.7 / 59.7 |
| 1 | Icosahedron | full | wireframe | 37,801 | 31,268 | 46.7 / 29.7 | 56.7 / 29.8 |
| 1 | Icosahedron | band | hidden removed | 32,201 | 26,601 | 54.7 / 29.8 | 59.7 / 59.7 |
| 1 | Dodecahedron (20, 30) | full | hidden removed | 31,268 | 26,134 | 55.9 / 34.0 | 59.7 / 59.7 |
| 1 | Dodecahedron | full | wireframe | 35,001 | 28,934 | 50.7 / 29.7 | 59.7 / 59.7 |
| 1 | Dodecahedron | band | hidden removed | 30,334 | 25,201 | 57.9 / 40.8 | 59.7 / 59.7 |
| 2 | Cube | full | hidden removed | 21,934 | 18,667 | 59.7 / 59.7 | 59.7 / 59.7 |
| 2 | Cube | full | wireframe | 25,667 | 21,000 | 59.7 / 59.7 | 59.7 / 59.7 |
| 2 | Cube | band | hidden removed | 21,000 | 17,734 | 59.7 / 59.7 | 59.7 / 59.7 |
| 2 | Icosahedron | full | hidden removed | 36,868 | 30,334 | 47.7 / 29.7 | 57.7 / 36.0 |
| 2 | Icosahedron | full | wireframe | 43,868 | 36,401 | 39.9 / 29.7 | 48.5 / 29.7 |
| 2 | Icosahedron | band | hidden removed | 35,001 | 28,934 | 49.9 / 29.7 | 59.4 / 56.7 |
| 2 | Dodecahedron | full | hidden removed | 34,534 | 28,934 | 51.2 / 29.7 | 59.7 / 53.9 |
| 2 | Dodecahedron | full | wireframe | 39,201 | 32,668 | 44.9 / 29.7 | 54.2 / 29.8 |
| 2 | Dodecahedron | band | hidden removed | 32,668 | 27,067 | 53.9 / 29.8 | 59.7 / 59.7 |
| 3 | Cube | full | hidden removed | 26,134 | 21,934 | 59.7 / 57.7 | 59.7 / 59.7 |
| 3 | Cube | full | wireframe | 31,734 | 26,601 | 55.9 / 30.7 | 59.7 / 59.7 |
| 3 | Cube | band | hidden removed | 24,267 | 21,000 | 59.7 / 59.7 | 59.7 / 59.7 |
| 3 | Icosahedron | full | hidden removed | 42,001 | 35,001 | 42.0 / 29.7 | 50.2 / 29.8 |
| 3 | Icosahedron | full | wireframe | 52,269 | 42,935 | 34.0 / 29.8 | 40.8 / 29.7 |
| 3 | Icosahedron | band | hidden removed | 39,201 | 32,668 | 44.8 / 29.7 | 53.7 / 29.8 |
| 3 | Dodecahedron | full | hidden removed | 38,735 | 32,668 | 45.4 / 29.7 | 53.9 / 29.8 |
| 3 | Dodecahedron | full | wireframe | 45,268 | 37,801 | 38.9 / 29.7 | 46.7 / 29.7 |
| 3 | Dodecahedron | band | hidden removed | 36,401 | 30,334 | 48.7 / 29.8 | 58.4 / 42.7 |

Against v0.8.0, which cleared rows 24-175 across the whole screen, at the size that is now zoom 1:

| Object, full clear, hidden removed | 6809 v0.8.0 | 6809 v1.0.0 | 6309 v0.8.0 | 6309 v1.0.0 |
|---|---|---|---|---|
| Cube | 24,734 | 19,600 | 21,000 | 16,334 |
| Icosahedron | 38,268 | 33,134 | 32,201 | 27,534 |
| Dodecahedron | 36,401 | 31,268 | 30,801 | 26,134 |

The cycles saved are all in clearing: on a 6809 the cube's clear went from 8,283 to 3,150 cycles a frame (P, below); its line drawing and maths are unchanged.

Frame rates were counted from the program's own flips over 240 fields. With two buffers they step between 60, 30 and 20, because a frame waits for the next field. The cube now holds 59.7 frames a second on both CPUs; up to v0.8.0 it showed 54-57, because every 32 frames the whole status text was redrawn in each buffer in turn, which took a field each time. Now only the FPS figure is redrawn (see [Screen and buffering](#screen-and-buffering)). Three buffers help whenever a frame takes more than one field.

### Maze

| View | 6809 cycles per frame | 6309 cycles per frame | 6809 fps, 3 / 2 buffers | 6309 fps, 3 / 2 buffers |
|---|---|---|---|---|
| Start: cell (1,1), facing north up a corridor | 76,536 | 56,002 | 23.0 / 19.7 | 31.5 / 29.7 |
| Cell (7,4), turned to 200 (the picture at the top of the README) | 76,070 | 55,535 | 23.1 / 19.7 | 31.8 / 29.7 |

v0.8.0 took 94,737 (6809) and 67,669 (6309) at the start view, at 18.2 and 25.5 frames a second with three buffers, and 74,670 and 55,069 at cell (7,4). The start view is faster because the window through an opening is now exactly the opening (see [Corners](#corners-v100)): openings hidden just behind a corner no longer lead the renderer into cells whose walls are then clipped away. The view at cell (7,4) had no such openings. The fix for [blank frames](#blank-frames-near-walls-and-doorways-v100) costs about 2.5%: the same build without it measured 74,670 at both views on a 6809 (55,069 on a 6309), with the same pictures.

The 6309 saves 26-27%, mostly from `MULD` and `DIVQ` in projecting and clipping.

### Where the time goes (P)

Cycles per frame from the P key, v1.0.0 (smooth mode), in XRoar 1.13.1. The objects are full clear with hidden lines removed, still at the angle where the profile started (the timing doesn't turn them); the maze views are the two above. Percentages are of pass 1.

| Scene | CPU | Pass 1 (all) | Clear | Lines | Rest | Pass 4 (rest, measured) |
|---|---|---|---|---|---|---|
| Cube, zoom 1 | 6809 | 19,484 | 3,150 (16%) | 8,167 (42%) | 8,167 (42%) | 8,167 |
| Icosahedron, zoom 1 | 6809 | 33,251 | 3,267 (10%) | 13,067 (39%) | 16,917 (51%) | 17,034 |
| Dodecahedron, zoom 1 | 6809 | 31,501 | 3,150 (10%) | 10,734 (34%) | 17,617 (56%) | 17,500 |
| Cube, zoom 2 | 6809 | 22,284 | 4,317 (19%) | 9,801 (44%) | 8,166 (37%) | 8,167 |
| Icosahedron, zoom 2 | 6809 | 36,868 | 4,317 (12%) | 15,634 (42%) | 16,917 (46%) | 16,917 |
| Dodecahedron, zoom 2 | 6809 | 34,418 | 4,317 (13%) | 12,601 (37%) | 17,500 (51%) | 17,500 |
| Cube, zoom 3 | 6809 | 26,484 | 7,000 (26%) | 11,317 (43%) | 8,167 (31%) | 8,167 |
| Icosahedron, zoom 3 | 6809 | 42,001 | 6,883 (16%) | 18,084 (43%) | 17,034 (41%) | 16,800 |
| Dodecahedron, zoom 3 | 6809 | 38,851 | 6,883 (18%) | 14,350 (37%) | 17,618 (45%) | 17,384 |
| Maze, start | 6809 | 76,653 | 9,450 (12%) | 14,467 (19%) | 52,736 (69%) | 52,619 |
| Maze, cell (7,4) | 6809 | 76,420 | 9,568 (13%) | 12,368 (16%) | 54,484 (71%) | 54,485 |
| Cube, zoom 1 | 6309 | 16,334 | 2,917 (18%) | 6,534 (40%) | 6,883 (42%) | 6,766 |
| Icosahedron, zoom 1 | 6309 | 27,534 | 2,917 (11%) | 10,384 (38%) | 14,233 (52%) | 14,117 |
| Dodecahedron, zoom 1 | 6309 | 26,367 | 2,916 (11%) | 8,750 (33%) | 14,701 (56%) | 14,700 |
| Cube, zoom 2 | 6309 | 18,784 | 3,967 (21%) | 8,051 (43%) | 6,766 (36%) | 6,883 |
| Icosahedron, zoom 2 | 6309 | 30,568 | 3,851 (13%) | 12,484 (41%) | 14,233 (47%) | 14,000 |
| Dodecahedron, zoom 2 | 6309 | 28,817 | 3,966 (14%) | 10,150 (35%) | 14,701 (51%) | 14,583 |
| Cube, zoom 3 | 6309 | 22,517 | 6,417 (28%) | 9,217 (41%) | 6,883 (31%) | 6,766 |
| Icosahedron, zoom 3 | 6309 | 35,118 | 6,301 (18%) | 14,584 (42%) | 14,233 (41%) | 14,000 |
| Dodecahedron, zoom 3 | 6309 | 32,668 | 6,301 (19%) | 11,551 (35%) | 14,816 (45%) | 14,700 |
| Maze, start | 6309 | 56,119 | 8,634 (15%) | 12,251 (22%) | 35,234 (63%) | 35,001 |
| Maze, cell (7,4) | 6309 | 55,769 | 8,751 (16%) | 10,617 (19%) | 36,401 (65%) | 36,518 |

What this says:

- **The maze is mostly maths:** 62-71% of each frame is projecting, clipping and walking the portals. Clearing is 13-16% and drawing the lines 17-22%. Faster lines can't help it much; the next gains there have to come from the maths.
- **Zoom costs only clearing and lines.** The rest (turning, projecting, the hidden-line test) is the same at every zoom: 8,167 cycles for the cube on a 6809 at zooms 1, 2 and 3. Lines grow with the size, and clearing with the box.
- **Clearing the box costs, on a 6809, 3,150 cycles a frame at zoom 1, 4,317 at zoom 2 and 6,883-7,000 at zoom 3.** v0.8.0 cleared rows 24-175 across the screen for 8,283-8,517 cycles, a quarter to a third of an object's frame. The maze clears rows 10-182, about 9,500 cycles.
- **Spread:** the clear figures, which should be the same for every object at one zoom, vary by up to two fields (234 cycles), and pass 4 agrees with the worked-out rest to within two fields. Treat each stage figure as ±250 cycles.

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

- **Scripts:** from v0.5.0 the scripts are in the repo, in [`tools/xrtest`](../tools/xrtest); [TESTING.md](TESTING.md) says how to run them. For v1.0.0, `make bench` produced the line, objects and maze tables, `make check` the pixel checks, `run.py grid` the grid-mode sweeps, `run.py corners` the corner counts and `run.py rates` the fixed-rate checks. The fence and box checks were scripts run for this release, not kept in the repo; what they tested is in [The fence](#the-fence) and [Zoom](#zoom-key-z).
- **Emulator, from v0.4.1:** XRoar 1.13.1 built from source without a display, Tandy CoCo 3 (`-machine coco3`) with the CoCo 3 and Disk BASIC 1.1 ROMs dumped from a real machine, run as fast as it goes (`-no-ratelimit`) and driven through its GDB target: the scripts read and write memory and registers, and use breakpoints to change modes at a safe point and to count frames. The program is loaded from the release disk with `LOADM"VECTOR3D"`, typed in by XRoar. For the 6309, `-machine-cpu 6309`. The same v0.4.1 binary gave the same line-test counts here as in XRoar Online.
- **Emulator, before v0.4.1:** XRoar Online (the WebAssembly build), Tandy CoCo 3 with Disk BASIC 2.1 and RS-DOS, RGB monitor, on 11 December 2026. For the 6309, the same page with `-machine-cpu=6309`.
- **Clock:** 1.79 MHz, set by the program.
- **Pictures:** from v0.4.0 on, the pictures are drawn from the frame buffer read out of emulated memory, one pixel to a 3×3 square, so they show exactly what was in memory, in the emulator's green. The raster-bar picture is a screenshot of XRoar Online's window, because the border isn't in the frame buffer; it was taken for v0.4.0 and not re-taken for v0.4.1, whose objects code and raster bars are unchanged.
- **Running the tests:** the figures were read straight from the program's variables in emulated memory. To change mode and settings for the runs, the program's variables were set and it was restarted at the mode's entry point, rather than pressing keys. The keys were tried separately, in XRoar. v0.4.0 and v0.4.1 change no keys, and they weren't tried again for them. Z (v1.0.0) was tested by setting its bit in the key table just after the key scan, in the objects demo entered from the menu with the 2 key: four presses gave zoom 2, 3, 1, 2, and the mode stayed in the objects; it hasn't been pressed by hand yet. H and ENTER (v0.8.0) were tested in the scripts by setting their bits in the key table just after the key scan, in each demo: each opened that demo's page, and BREAK on the page went back to the demo (the line test without running again); at the menu they do nothing. W was tested the same way in the objects demo, entered from the menu with the 2 key so the setting starts as the program sets it: the first W shows the wireframe (all 12 cube edges, `WIRE ON`), the second removes hidden lines again. An earlier test set the setting to $FF first and missed that W didn't work from start-up; Daniel found it by pressing W on a test disk. C was tested the same way in v0.8.0 in the menu, the objects and the maze: each press moves the line colour (palette register $FFB1) to the next of its four colours, and the mode stays the same. Of the v0.8.0 keys, W and H were pressed by hand on a v0.8.0 test disk (that is how the W fault was found; which machine it ran on wasn't recorded). The fixed W, ENTER and C haven't been pressed by hand since. The keys added in v0.6.0 (F, G, V and the arrows in grid mode) were tried by hand on 12 December 2026 on the original Tandy CoCo 3 (GIME87, 6309), in smooth and grid modes, and worked; no figures were recorded. In the scripts, they were tested by setting the variables they set, and the grid moves by setting the arrow bits in the key table just after the key scan. The P key added in v0.5.0 was tried by hand on 11 December 2026, in XRoar on a PC and on a real CoCo 3, and worked in both. Its handling was also tested in the scripts, by setting P's bit in the program's key table just after the key scan. On v0.3.0: D in both modes. On v0.2.0: 1, 2, 3, BREAK (Esc), the arrows in the objects mode and the maze, and A. On v0.1.0: Space, E, H, T, B and C; their code hasn't changed since. In v1.0.0 R (raster bars, was B), B (buffers, was D) and O (next object, was Space in the objects) were tested by setting their bits in the key table just after the key scan, in the menu, the objects and the maze: R turned the bars on and off in all three, B switched 3 → 2 → 3 buffers in the objects and the maze, O stepped to the next object, and D and Space in the objects no longer did anything. They haven't been pressed by hand yet.
- **Not measured:** anything on real hardware beyond [On a real CoCo 3](#on-a-real-coco-3), and the 29,868 cycles per field (262 lines × 114 cycles) that turn field counts into cycles. If the GIME runs a different number of lines, every cycle figure scales with it.
- **The interrupt:** the 60 Hz handler runs during every test, and its cycles are counted in: about 40 cycles a field, roughly 0.13%. That's an estimate from the code.

## What isn't done yet

- **Real hardware:** one timing comparison so far, the P profile on a 6309 (see [On a real CoCo 3](#on-a-real-coco-3)), which matched XRoar to within one field. v0.6.0's grid mode, view depth and fixed rates have run on the same machine, but without figures recorded. v1.0.0's test builds and the final build ran there too, by hand: everything worked, the maze no longer blinked, grid turns looked better, and the final build ran well with the speed change; no figures were taken. The line test, T timings and frame rates haven't been measured on real hardware, nor anything on a 6809, and 29,868 cycles per field is still an assumption.
- With three buffers, frames are shown for one field or two, unevenly. Whether that judder shows on a real screen hasn't been looked at.
- **The maze's maths, still.** The rest of a maze frame (P) is about 51,000-53,000 cycles on a 6809 in the two benchmark views (v1.0.0, smooth mode). The call counts above (measured on v0.6.0) account for the projections and lookups; most of the rest is the portal walk itself (visiting cells, corner flags from the map, ordering and clipping walls). That's where a 6809 would have to get faster to hold 20 frames a second in every pose at depth 4, or 30 at all.
- **Camera precision in the maze:** `campre` uses the camera's position in whole units, so a very near corner can be a few pixels off where exact maths puts it, and one at the screen edge can be missing for a frame (see [Blank frames](#blank-frames-near-walls-and-doorways-v100)).
- **Map lookups:** `cellat` is called about 105 times a frame (about 5,000 cycles on a 6809). Wall and corner flags worked out in advance per cell would cut most of them.
- **The objects' maths:** 41-56% of the icosahedron's and dodecahedron's frames, the same cycles at every zoom.
- Every line is drawn with OR, so erasing clears the objects' whole box (10-28% of an object's frame since v1.0.0, a quarter to a third before). Erasing only the bytes each line touched isn't written yet.
- Shallow lines that step every pixel (near 45°) still cost about 28 cycles a pixel on a 6809, and each line about 394 cycles to set up. Lines are 16-34% of a frame, so these come after the maths.

# Changelog

All notable changes are listed here. Versions follow vMAJOR.MINOR.PATCH.

## v1.0.0 - 2026-12-12

The first major version. v0.8.0 was never released; its changes are listed here too.

**Rendering**

- **Fix: the maze picture blinked while walking** (seen on the real CoCo 3 and in XRoar, filmed by Daniel). A few frames had most of the walls missing, from two faults at the near plane: an opening within a unit or so of the camera could be judged invisible (its clipped end was placed 2 units ahead, off the screen, instead of at the screen edge it runs to, which is now worked out from where the opening's line crosses the camera's plane; standing in a doorway looks through it); walls seen edge-on (including a wall end at exactly the near-plane depth, which clips the wall to no width) were skipped, corners and all. Each fix was shown to be needed by building the program without it and walking the same route. In walks of thousands of frames on both CPUs, every frame much emptier than its neighbours now matches the floating-point reference renderer (a wall filling the view from close up), apart from one corner at the screen edge that is a few pixels out from the camera position's whole-unit precision.
- **Maze corners:** walls seen through an opening no longer stick out a pixel past the corner line. The window through an opening was widened by a pixel each side; it is now exactly the opening. Over every grid pose, overshoots went from 1,588 poses (depth 7) and 1,162 (depth 4) to none, on both CPUs.
- **Faster maze start view, from the same fix:** openings hidden just behind a corner no longer lead the renderer into cells it then clips away (13 cells visited at the start view before, 8 now). Start view: 94,737 → 74,670 cycles a frame on a 6809, 67,669 → 55,069 on a 6309 (76,536 and 56,002 with the blink fix above, which costs about 2.5%); with the text fix below, 18.2 → 23.0 fps (6809, three buffers). Grid mode gains about 1% from it (median at depth 7 on a 6809: 48,535 → 47,602 cycles), and gives it back with the blink fix (49,002).
- **Zoom (key Z):** the objects at 1.0, 1.3 or 1.6 times the old size. A zoom is just another table of the object's coordinate values, so choosing one costs nothing per frame; the maths takes the same cycles at every zoom. 1.6 is the most the 8-bit depth index allows, and the build checks it.
- **Box clear for the objects:** each zoom has a box worked out at build time from a worst-case bound, and only the box is cleared, instead of rows 24-175 across the screen. Clearing a cube frame on a 6809: 8,283 → 3,150 cycles at zoom 1. Cube, hidden lines removed: 24,734 → 19,600 cycles a frame (6809), 21,000 → 16,334 (6309). At zoom 3 the cube takes 26,134 on a 6809, still inside one field.
- **The fence:** a dotted outline round the area each demo draws in, the objects' box (all four sides) and the maze's rows. It's drawn once per buffer when a mode starts; no frame draws or clears it. For that, the maze's near plane moved from 47 to 47.5 units (the nearest walls are one row shorter at each end) and its clear covers rows 10-182.
- **Speed no longer depends on the frame rate** (noticed by Daniel on the real CoCo 3). Everything used to move a fixed amount per frame, so the CPU, the buffers, the F setting, the zoom, the object or the view depth changed how fast things spun, turned and walked. Now each frame moves by the 60 Hz fields since the last one (at most 8): the objects spin 2 and 1 steps a field and steer 3 (their old speed at 60 fps); the smooth maze turns 1.5 steps a field and walks up to about 1 unit a field; a grid step always takes 8 fields (0.13 s) and a turn 16 (0.27 s), in sub-steps of 2 fields that still land on the pose tables (at some rates a frame makes 2 of them). Measured in XRoar on both CPUs at every buffer and rate setting: the same speed everywhere to within the measuring window.
- **Grid turns take 8 sub-steps** of 11.25° instead of 4 of 22.5° (steps still take 4). The big jumps between turn frames looked like lines left on the screen (filmed by Daniel; in XRoar every turn frame matched a fresh render of its pose, so nothing was really left behind). Four more grid pose tables (8, 24, 40, 56 past an axis, 8 KB in block $35) keep every turn frame on a table; start-up takes 55 fields on a 6809 (35 before).

**Screens and keys**

- **Compass in the maze:** the top row says which way you face (`DIR:N`, `NE` … `NW`; north is +z on the map), so a wall filling the view up close doesn't leave you without your bearings. It's redrawn on its own when it changes (about 466 cycles on a 6809). The row is now `BUF:3, FPS:31.4, DIR:NE`, with `RATE:30, ` before FPS when the rate is fixed; FPS is always 4 characters (`FPS: 9.5`). To make room, the menu's and the line test's texts moved up next to the help pages (237 bytes are left below the screen window after the speed change above).
- **Fix: a hitch about every second in the maze** (seen on the real CoCo 3). Each FPS update redrew all the status text in each buffer in turn, which cost about 16,300 cycles a frame in the maze on a 6809 and 32,400 for the objects, for three frames in a row. Now only the FPS figure is reprinted, in place: about 700 cycles. The cube now holds 59.7 fps (54-57 before). FPS is therefore last on its row in the objects; the maze's top row reads `BUF:3, FPS:31.4, DIR:NE` (see the compass).
- **Status in `NAME:VALUE` form:** `OBJ:CUBE, BUF:3, FPS:58.1` / `ERASE:FULL, WIRE:OFF, SPIN:MAN` / `CPU:6809, ZOOM:1, RATE:FREE` in the objects; `BUF:3, FPS:31.4, DIR:NE` and `T:76536, VIEW:7, SMOOTH, H:HELP` in the maze; the key reminders likewise. The objects' T and P results moved to the row above the keys.
- **Keys that say what they do:** R for raster bars (was B), B for buffers (was D), O for the next object (was SPACE; SPACE still runs the line test again). The menu, the bottom rows and the help pages say so.
- **Help on H or ENTER** in each demo, instead of K. Any key, BREAK included, goes back to the demo. The pages list every key that works in that demo, now including Z, C, 1 2 3 and BREAK.
- **W** switches the objects between wireframe and hidden lines (was H). **Fix:** the wireframe could never be turned on: the setting starts at 1 and the key flipped all its bits, giving $FE, which still meant hidden lines removed. The test scripts set it to $FF and so hid the bug; they now set 1. Found by Daniel, pressing W on a test disk.
- **Program file renamed** to `VECTOR3D.BIN`: load it with `LOADM"VECTOR3D"`. The release files are `release/VECTOR3D.BIN` and `release/vector3d.dsk`.

**Tests and docs**

- **docs/DESIGN.md:** how the program is put together, with ten flow diagrams (start-up, modes, the frame and flip, the objects, the maze and its portal renderer, grid tables, keys, T and P), every routine linked to its line in the source, and the number formats. `tools/doclinks.py` writes and checks the links.
- `run.py corners` counts corner overshoots and gaps over every grid pose; `run.py rates` checks fixed frame rates with the text at the slowest and random grid poses; `run.py speed` checks that motion per field of time is the same at every buffer and rate setting.
- **Fix:** the line-test pictures had been blank since v0.6.0: the scripts took the picture before the test's 256 screen clears had finished. They now wait for it to finish.
- All results re-measured for v1.0.0 (see docs/TECHNICAL.md), all pictures re-taken, a new one of zoom 3.
- Tested in XRoar: in every frame tested, every fence dot is there and nothing is drawn outside the box or the maze's rows (1,536 object frames per zoom per CPU; 10,228 maze frames per CPU); band and full erase give the same pictures; Z, H, ENTER, W and C by setting their bits in the key table. Daniel ran the test builds up to the compass on his CoCo 3 (6309) by hand, with no faults; the final build, with the speed change, hasn't been run on real hardware yet.

## v0.7.0 - 2026-12-12

- **Key pages (K):** in each demo, K shows a page of that demo's keys and what they do. Any key goes back (the line test shows its last results instead of running again), BREAK to the menu. The menu lists F and says that K shows each demo's keys; the demos' bottom lines say "K KEYS".
- The pages are loaded at $6000 and copied at start-up to $B800-$BFFF (block $34, above the grid pose tables); 772 bytes of RAM are left below the screen window.
- The maze's bottom line shows the timing in 6 digits to make room: `T 94737 CYC V7 K KEYS BREAK MENU`.
- Timings are the same as v0.6.0 to within one timer step. Pictures re-taken, with a new one of a key page.

## v0.6.0 - 2026-12-12

- **Grid mode (key G)** in the maze: the arrows step one cell or turn 90°, each in 4 frames. Smooth movement is still there.
- **Grid pose tables:** in grid mode the camera is only ever in 7 poses relative to its cell (and their turned copies), so the grid points and their projections are worked out once at start-up (14 KB in RAM blocks $33-$34, about 0.6 s on a 6809). Grid-mode frames are 15-17% faster on a 6809 and 7-8% on a 6309. Every one of the 2,830 grid poses draws the same picture with and without them, on both CPUs.
- **Fixed frame rate (key F):** free, 60, 30, 20 or 15 fps, shown on the status line; frames that miss their field are counted.
- **View depth (key V)** in the maze: 7, 5, 4 or 3 portals.
- **Measured:** every grid pose timed, at depths 7, 5 and 4. At depth 4 every pose fits in four fields on a 6809 and three on a 6309; with the text as well, 15 fps (6809) and 20 fps (6309) lost no frames at the 30 slowest poses. At depth 7 the slowest pose takes 177,341 cycles on a 6809. Tables in docs/TECHNICAL.md.
- **Measured before building:** what each part of the maze's maths costs (projecting about 305 cycles a point on a 6809, 60 a frame; the clipping divides only 7 a frame).
- **Tests:** about 50 times faster (XRoar kept stopped between steps, `TCP_NODELAY`); `run.py grid` sweeps every grid pose; a failed XRoar start no longer leaves XRoar running.
- Smooth mode is unchanged within one timer step; RAM left below the screen window is 1,014 bytes (929 less).
- Pictures re-taken, with a new one of grid mode.
- Tried by hand on an original Tandy CoCo 3 (GIME87, 6309): smooth and grid modes, F, G and V all work.

## v0.5.1 - 2026-12-11

- **Fix:** a P result stayed on screen after changing mode, where it looked like that mode's result (seen on a real CoCo 3: the cube's figures under the maze). Starting a mode now clears it.
- **First real-hardware comparison:** P on an original Tandy CoCo 3 (GIME87) with a 6309 matches XRoar for the maze start view to within one field (117 cycles per frame); figures in docs/TECHNICAL.md. The P key has been tried by hand in XRoar and on the real machine.
- Pictures re-taken.

## v0.5.0 - 2026-12-11

- **Per-stage timing, key P** (objects and maze): four timed passes of 256 frames with clearing and line drawing switched on and off, giving the cycles per frame for clearing, drawing lines and the rest. The result replaces the timing line until T is pressed. A stage is switched off by writing `RTS` over its first byte for the pass, so normal frames don't pay for it. Uses 447 bytes; 1,943 bytes of RAM are left below the screen window.
- **First results:** the maze spends 65-74% of each frame on maths and only 16-19% drawing lines; the objects split roughly into thirds, with the maths largest for the bigger ones. Tables in docs/TECHNICAL.md.
- **Tests in the repo:** `tools/xrtest`, with `make check` (pixels against stored frames, both CPUs), `make bench` (all timings as JSON) and `make pics` (the pictures). They run XRoar without a display and drive it through its GDB target; see docs/TESTING.md. XRoar and the ROMs aren't included.
- **Fix:** in the maze, the camera could still move during a T timing run if a key was held: the check before moving had been written on the same line as the previous instruction, so the assembler took it as a comment.
- Pictures re-taken, with a new one of the profile line.

## v0.4.1 - 2026-12-11

- **Steep lines back to v0.3.0's code.** v0.4.0's steep-line change needed two copies of every steep routine and used 1,088 bytes of the free RAM below the screen window, for 0-1 timer steps per frame. Taking it out gives that RAM back (2,397 bytes free again); whole frames are 0-3% slower than v0.4.0, and frame rates are unchanged. The shallow-line change stays.
- **Testing:** timings and pixel checks now run in XRoar 1.13.1 built without a display and driven through its GDB target. The same binary gives the same line-test counts as in XRoar Online. The 6309 maze frames are now checked too; they differ from the 6809's, in every version.
- Pictures re-taken, apart from the raster bars, which haven't changed.

## v0.4.0 - 2026-12-11

The second optimisation pass, on the line loops. Measured in XRoar; the figures, and the comparison with v0.3.0, are in docs/TECHNICAL.md.

- **Shallow lines:** the step to the next row is now inside each pixel's slot and falls into the next one, so it no longer branches out and back.
- **Steep lines:** the slots are laid out in drawing order, so a step across falls through. Lines 48 rows or longer have dx and dy written into the code, as shallow lines already did.
- **Result:** 45-degree lines are 9-10% faster and steep lines 7% faster on a 6809. Whole frames gain 0-4%. Every frame checked drew the same pixels as v0.3.0.
- **Looked at and not written:** drawing steep lines a run of rows at a time. By a count of cycles it only wins for runs of 7 rows or more.
- Pictures re-taken, now drawn straight from the frame buffer.

## v0.3.0 - 2026-12-11

The first optimisation pass. Each change was measured on its own, in XRoar; the figures are in docs/TECHNICAL.md.

- **Three buffers:** the next frame starts while the last one waits for the screen. On a 6809 the dodecahedron goes from 29 to about 45 frames a second, and the maze's start view from 15 to 18. D switches back to two buffers, for comparison.
- **Cheaper lines:** each line costs about 394 cycles to set up on a 6809, down from 510. The bounding box is worked out once per object, not per line. Lines under 48 pixels across aren't patched. And the address is worked out in place.
- **Line test:** a fifth set of 4-pixel lines, to measure the setup.
- **Tried and taken out:** caching the maze's projected grid points. It drew the same picture but was slightly slower (about 1%), so it was removed.

## v0.2.0 - 2026-12-11

- **Main menu:** the program starts at a menu showing the version and the CPU found. 1, 2 and 3 open the demos; BREAK comes back to it from any of them.
- **Steering:** in the objects mode, the arrow keys turn the object, which stops the automatic spin. A starts it spinning again, and the status line shows which it's doing.
- The objects mode's help is now two lines at the bottom, and the area cleared each frame is rows 24-175.
- The maze's help line now says BREAK goes back to the menu.
- Timings re-measured for this version; pictures re-taken.

## v0.1.0 - 2026-12-11

The first proof of concept.

- **Line test:** shallow, steep, 45-degree and vertical lines, 64 passes of 32 each. Shows the fields taken and the cycles per pixel, and the cycles to clear the screen.
- **Objects:** a cube, an icosahedron and a dodecahedron, spinning. Hidden lines can be removed or shown, and the last frame can be erased by clearing the whole picture area or only the rows drawn.
- **Maze:** walk round a 16×16 maze with free turning. Walls are drawn through portals, so nothing hidden is looked at, and as outlines with corner lines only where a wall turns.
- **Timing:** T times 64 frames without waiting for the screen and shows the cycles per frame. B shows raster bars in the border. `$FF20` bit 1 marks each frame's work for a logic analyser.
- **6809 and 6309:** one program. A 6309 is found at start-up, switched to native mode, and given its own steep-line, multiply and divide routines.
- **Disk:** `LOADM"VECTOR"` starts the program by itself.
- **Measured** in XRoar only; nothing on real hardware yet. The figures are in docs/TECHNICAL.md.

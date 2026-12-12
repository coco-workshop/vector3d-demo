# Changelog

All notable changes are listed here. Versions follow vMAJOR.MINOR.PATCH.

## v0.8.0 - 2026-12-12

- **Help on H or ENTER** in each demo, instead of K. Any key, BREAK included, goes back to the demo.
- **Help pages list every key** that works in that demo, now including C (line colour), 1 2 3 (another demo) and BREAK (main menu).
- **Program file renamed** to `VECTOR3D.BIN`: load it with `LOADM"VECTOR3D"`. The release files are `release/VECTOR3D.BIN` and `release/vector3d.dsk`.
- **W** switches the objects between wireframe and hidden lines (was H).
- **Fix:** the wireframe could never be turned on. The setting starts at 1 and the key flipped all its bits, giving $FE, which still meant hidden lines removed. The test scripts set it to $FF and so hid the bug; they now set 1. Found on the real machine.
- The objects' status line says `WIRE ON` / `WIRE OFF` instead of `HID ON` / `HID OFF`.
- Each demo's screen says `H HELP`; the menu says `IN A DEMO, H OR ENTER SHOWS HELP`.
- Tested in XRoar by setting key bits: H, ENTER, BREAK on the help page, W, and C (colours) in the menu, objects and maze. Not yet pressed by hand.
- Timings identical to v0.7.0. Pictures re-taken.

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

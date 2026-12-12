# Changelog

All notable changes are listed here. Versions follow vMAJOR.MINOR.PATCH.

## v0.5.1 - 2026-12-11

- **Fix:** a P result stayed on screen after changing mode, where it looked like that mode's result (seen on a real CoCo 3: the cube's figures under the maze). Starting a mode now clears it.
- **First real-hardware comparison:** P on an original Tandy CoCo 3 (GIME87) with a 6309 matches XRoar for the maze start view to within one field (117 cycles per frame); photos and figures in docs/TECHNICAL.md. The P key has been tried by hand in XRoar and on the real machine.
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

# Changelog

All notable changes are listed here. Versions follow vMAJOR.MINOR.PATCH.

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

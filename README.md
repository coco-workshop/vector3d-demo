# vector3d-demo

*Optimised 3D vector rendering for the Tandy Color Computer 3: a technical proof of concept*

![A dungeon corridor, drawn in lines](docs/images/maze.png)

This is an experiment, not a game. It shows how fast a stock CoCo 3 can draw 3D in lines, using tricks built around the 6809 (or 6309) and the GIME, and it measures the result. It's here to find out whether a game like Dungeon Escape could be drawn this way.

It runs on any CoCo 3 with 128K or more, on a 6809 or a 6309. A 6309 is found by itself and then runs in native mode, with its own faster routines.

## Pictures

| | |
|---|---|
| ![The main menu](docs/images/menu.png) | ![The line test](docs/images/lines.png) |
| ![A cube](docs/images/cube.png) | ![The maze](docs/images/maze.png) |
| ![A dodecahedron, hidden lines removed](docs/images/dodeca.png) | ![The same, as a wireframe](docs/images/dodeca-wire.png) |
| ![The maze in grid mode, 4 cells deep, fixed at 20 frames a second](docs/images/grid.png) | ![The P profile of the cube](docs/images/profile.png) |
| ![The cube at zoom 3, in its dotted box](docs/images/zoom3.png) | ![The objects demo's help page (H)](docs/images/help.png) |

## What's in it

A main menu leads to three demos, and BREAK brings you back to it from any of them:

1. **Line test.** Draws 32 lines of each kind (shallow, steep, 45 degrees, vertical and very short) 64 times over and reports the cycles per pixel, plus the time to clear the screen.
2. **Objects.** A cube, an icosahedron and a dodecahedron, with or without hidden lines, at three sizes (Z). They spin by themselves, or you can turn them with the arrow keys. There are two ways of erasing the last frame to compare.
3. **Maze.** Walk around a small maze, as you would in a dungeon game, with walls drawn as outlines: smoothly, or in grid steps and 90° turns (G), with a choice of how deep the view goes (V).

The frame rate can be left free or fixed at 60, 30, 20 or 15 frames a second (F). Things move at the same speed whatever the frame rate: a slower setting shows fewer, bigger steps. A dotted outline marks the area each demo draws in; it's drawn once, not every frame.

## Getting started

**You need** a CoCo 3 with 128K or more, and a disk drive, CoCoSDC or emulator.

1. Download [release/vector3d.dsk](release/vector3d.dsk).
2. Put it in drive 0:
   - **XRoar:** choose a CoCo 3 and insert it in drive 1 (XRoar counts from 1). For a 6309, start XRoar with `-machine-cpu 6309`.
   - **VCC:** insert it in the FD-502's drive 0.
   - **CoCoSDC:** copy it to the card, and type `DRIVE 0,"VECTOR3D.DSK"`.
   - **A real drive:** write it to a 35-track disk.
3. Type `LOADM"VECTOR3D"`. It starts by itself, at the main menu.

It has been tried in XRoar on a 6809 and on a 6309, and earlier versions (up to v0.6.0) by hand on an original Tandy CoCo 3 with a GIME87 and a 6309. v1.0.0's test builds, up to the one before the speed change, were run by hand on the same machine: everything worked, with no blinking in the maze; no figures were taken. The final v1.0.0 build has been run only in XRoar so far. VCC, a CoCoSDC and a CoCo 3 with a 6809 haven't been tried yet.

[release/VECTOR3D.BIN](release/VECTOR3D.BIN) is the same program on its own, for tools that load a binary directly.

It doesn't go back to BASIC: press reset when you've finished.

## Keys

| Key | Where | What it does |
|---|---|---|
| `H` or `ENTER` | each demo | a help page listing that demo's keys and what they do; any key goes back to the demo |
| `1` `2` `3` | anywhere | line test, objects, maze |
| `BREAK` | anywhere | back to the main menu (`Esc` in XRoar) |
| `C` | anywhere | change the line colour (green, white, yellow, cyan) |
| `R` | anywhere | raster bars: the border shows how long each stage takes |
| `T` | objects, maze | time 64 frames without waiting for the screen, and show the cycles per frame |
| `P` | objects, maze | time each stage (clearing, line drawing, the rest) over 4 × 256 frames, and show them on the timing line |
| `B` | objects, maze | buffers: three (the default) or two; the status line shows which (`BUF:3`) |
| `Space` | line test | run it again |
| `O` | objects | next object |
| `E` | objects | erase by clearing the whole picture area, or only the rows drawn last time |
| `W` | objects | wireframe, or hidden lines removed |
| `Z` | objects | zoom: three sizes (1.0, 1.3 and 1.6 times); the dotted box shows the area each one can reach |
| arrows | objects | turn the object (left and right spin it, up and down tip it); this stops the automatic spin |
| `A` | objects | automatic spin on or off |
| arrows | maze | walk and turn; in grid mode, step one cell (0.13 s) or turn 90° (0.27 s) |
| `G` | maze | smooth movement or grid steps |
| `V` | maze | view depth: 7, 5, 4 or 3 portals (the bottom line shows `VIEW:7`) |
| `F` | anywhere | frame rate: free, or fixed at 60, 30, 20 or 15 frames a second (`RATE:30` on the status line) |

## Results so far

Measured for v1.0.0 in XRoar's emulation, at 1.79 MHz. On an original Tandy CoCo 3 (GIME87, 6309), the P profile of the maze (v0.5.0) matched XRoar to within one field (see [docs/TECHNICAL.md](docs/TECHNICAL.md#on-a-real-coco-3)); nothing else has been measured on real hardware yet. The full tables, and what each figure includes, are in [docs/TECHNICAL.md](docs/TECHNICAL.md#results).

| | 6809 | 6309 (native mode) |
|---|---|---|
| Shallow lines, cycles per pixel | 16.5 | 15.6 |
| Steep lines, cycles per pixel | 32.8 | 24.7 |
| Setting up a line, cycles | 394 | 321 |
| Clearing the whole screen, cycles | 10,617 | 9,683 |
| Cube, hidden lines removed, cycles per frame (zoom 1 / zoom 3) | 19,600 / 26,134 | 16,334 / 21,934 |
| Dodecahedron, hidden lines removed (zoom 1 / zoom 3) | 31,268 / 38,735 | 26,134 / 32,668 |
| Maze, start view (smooth mode) | 76,536 | 56,002 |
| Frame rate, three buffers: cube / dodecahedron / maze (zoom 1) | 60 / 56 / 23 fps | 60 / 60 / 32 fps |
| Frame rate, two buffers: cube / dodecahedron / maze (zoom 1) | 60 / 34 / 20 fps | 60 / 60 / 30 fps |

Grid mode, every one of its 4,814 poses timed: with the maze drawn 4 cells deep (V4), every pose of this map fits in four fields on a 6809 and three on a 6309. Run with the text as well, a fixed **15 fps on a 6809** and **20 fps on a 6309** lost no frames at the 30 slowest poses. At the full depth of 7, the slowest poses take up to 181,541 cycles on a 6809 (six fields). Details in [docs/TECHNICAL.md](docs/TECHNICAL.md#grid-mode-key-g).

Where a frame's time goes, from the P key (6809, share of the frame):

| | Clearing | Drawing lines | Maths and the rest |
|---|---|---|---|
| Cube, zoom 1 | 16% | 42% | 42% |
| Dodecahedron, zoom 1 | 10% | 34% | 56% |
| Maze, start view | 12% | 19% | 69% |

One 60 Hz field is about 29,868 cycles, so anything under that can run at 60 frames a second. The cube does (59.7 measured, at every zoom). With three buffers, a frame that takes more than one field no longer has to wait for a second one; that's what lifts the dodecahedron from 34 to 56 frames a second on a 6809.

## Building

You need [lwtools](http://www.lwtools.ca/) (lwasm 4.25 was used) and Python 3. Then:

```
make
```

This writes `build/VECTOR3D.BIN` and `build/vector3d.dsk`.

To check the pictures and re-measure everything in XRoar (`make check`, `make bench`, `make pics`), see [docs/TESTING.md](docs/TESTING.md).

## How it works

- [docs/DESIGN.md](docs/DESIGN.md): how the program is put together, with diagrams of its flow, and what each routine does.
- [docs/TECHNICAL.md](docs/TECHNICAL.md): the techniques, why they were chosen, and every measurement.

## Licence

GPL-3.0-or-later: see [LICENSE](LICENSE).

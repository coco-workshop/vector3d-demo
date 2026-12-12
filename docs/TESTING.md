# Testing in XRoar

The timings, pixel checks and pictures in this repo come from scripts in [`tools/xrtest`](../tools/xrtest) that run the program in [XRoar](https://www.6809.org.uk/xroar/), without a window, and drive it through XRoar's GDB target. They read and write memory and registers, and use breakpoints to change modes at a safe point, to count frames and to count fields.

XRoar is kept stopped between steps. Memory is read and written while it's stopped, and it only runs to breakpoints: to the program's 60 Hz interrupt handler to let fields pass, or to the end of a frame. Asking a running XRoar to stop takes about 0.2 s, while a breakpoint stop takes about 2 ms, so this is what makes the runs fast. The client also turns on `TCP_NODELAY`; without it, every exchange waited about 40 ms.

## What you need

- **XRoar 1.13.1 or later**, built with its GDB target (the default). Without a display is enough, for example:

  ```
  ./configure --without-gtk3 --without-gtk2 --without-gtkgl --without-sdl3 \
      --without-sdl2 --without-opengl --without-alsa --without-oss --without-pulse
  make
  ```

- **The CoCo 3 ROMs**, `coco3.rom` and `disk11.rom` (Disk BASIC 1.1), dumped from your own machine. They aren't included.
- **Python 3**, and Pillow for the pictures.
- **lwtools**, to build the program (see the [README](../README.md#building)).

Tell the scripts where XRoar and the ROMs are:

```
export XROAR=/path/to/xroar
export XROAR_ROMS=/path/to/roms
```

## Running

| Command | What it does | Time here |
|---|---|---|
| `make check` | Checks that the routine links in [DESIGN.md](DESIGN.md) are up to date (`tools/doclinks.py --check`; `make doclinks` rewrites them), then draws 18 object frames and 6 maze views on each CPU and compares them byte for byte with [`refs.json`](../tools/xrtest/refs.json) | about 4 seconds |
| `make bench` | The line test, then for each object at each zoom and the maze: T timing, P profile, and frames per second with 3 and 2 buffers. Prints JSON | about 1 minute |
| `make pics` | Re-takes the pictures in `docs/images` (all but the raster bars) | about 5 seconds |
| `run.py grid [cpu] [depth]` | Grid mode: every pose (4,814 in this map), timed with T, and drawn with the grid pose tables on and off, which must give the same picture. Writes `grid-<cpu>-d<depth>.json` and prints the median, worst and how many fit 2 and 3 fields | about 5 minutes per CPU and depth |
| `run.py corners [cpu] [depth]` | Grid mode, every pose: counts lines that overshoot a corner line or stop one pixel short of it (see [TECHNICAL.md](TECHNICAL.md#corners-v100)). A heuristic: look at flagged poses before calling them faults. Writes `corners-<cpu>-d<depth>.json` | about 1 minute per CPU and depth |
| `run.py speed [cpu]` | Motion per field of time: holds the keys (spin, steer, smooth turn and walk, grid turns) at two and three buffers and free, 30, 20 and 15 fps, and checks each is within 2% of its expected speed (see [TECHNICAL.md](TECHNICAL.md#speed-doesnt-depend-on-the-frame-rate-v100)). Walking is divided by the fields its frames were given (`dt`), so the window's ends don't blur it | a few minutes per CPU |
| `run.py rates [cpu] [depth]` | Fixed frame rates as the program runs them, text included: late frames over 240 fields at the 30 slowest and 30 random poses of a `grid` run's JSON (in the current folder), at 15 and 20 fps (6809) or 20 and 30 fps (6309) | about 5 minutes per CPU |

`run.py check 6809` or `run.py bench 6309` runs one CPU.

If XRoar doesn't start the program, the run stops XRoar before giving up, so a failed start doesn't leave it running flat out and slowing the next run. Every run starts XRoar afresh, loads the program from `build/VECTOR3D.DSK` with `LOADM"VECTOR3D"` (typed in by XRoar), and runs as fast as the emulator goes (`-no-ratelimit`). The program's own 60 Hz field counter keeps the time, so the results are in emulated time and don't depend on the PC.

## How the measurements are made

- **T timing:** the script calls the routine the T key calls and reads the result: cycles per frame over 64 frames drawn without waiting for the screen, one field over 64 frames being about 467 cycles.
- **P profile:** likewise for the P key. Four passes of 256 frames: everything, no clearing, no line drawing, neither; about 117 cycles per field over 256 frames. See [TECHNICAL.md](TECHNICAL.md#per-stage-timing-key-p).
- **Frames per second:** a breakpoint at the end of each frame counts the frames over 240 fields, after 90 fields to settle. With a fixed frame rate, the program's count of late frames is read over the same window.
- **Grid poses:** after setting a pose, the scripts wait for three frame ends and then two fields, so the frame on show was drawn entirely after the change.
- **Line test:** the program's own results, in fields for 64 passes. The scripts wait for the line test to say it has finished (the 256 screen clears come after the line sets), so the picture shows the results. Before v1.0.0 they didn't, and the line-test pictures committed from v0.6.0 on were blank (the faster test harness of v0.6.0 took the picture too early).
- **Pictures and pixel checks:** the buffer on show is read through MMU slot 3, so the pictures are exactly what was in memory.

## Where XRoar matches XRoar Online

The same v0.4.1 binary gave the same line-test counts in XRoar 1.13.1 here as in XRoar Online. Timings of the spinning objects can differ by one timer step between runs of the same build, because the timing doesn't start at the same angle every time.

## Not covered

- **Keys.** XRoar can type into BASIC, but not press keys in a running program, so the scripts call the routines the keys call, or set the key's bit in the program's key table just after the key scan. The keys themselves are tried by hand.
- **The raster bars**, which are in the border, not the frame buffer.
- **Real hardware.** Everything here is emulated, including the 29,868 cycles per field that turn fields into cycles.

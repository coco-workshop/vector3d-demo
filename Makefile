# vector3d-demo build
# Needs lwasm from lwtools (http://www.lwtools.ca/) and Python 3.
LWASM ?= lwasm
PYTHON ?= python3

all: build/VECTOR3D.BIN build/vector3d.dsk

src/gen.asm: tools/gen.py VERSION
	$(PYTHON) tools/gen.py $@

build/VECTOR3D.BIN: src/main.asm src/modes.asm src/gen.asm
	@mkdir -p build
	$(LWASM) --6309 --format=decb --list=build/vector.lst --map=build/vector.map -o $@ src/main.asm

build/vector3d.dsk: build/VECTOR3D.BIN tools/mkdsk.py
	$(PYTHON) tools/mkdsk.py $@ build/VECTOR3D.BIN

# Tests in XRoar: see docs/TESTING.md (needs XROAR and XROAR_ROMS set)
check: all
	$(PYTHON) tools/xrtest/run.py check both

bench: all
	$(PYTHON) tools/xrtest/run.py bench both

pics: all
	$(PYTHON) tools/xrtest/run.py pics

clean:
	rm -rf build src/gen.asm

.PHONY: all clean check bench pics

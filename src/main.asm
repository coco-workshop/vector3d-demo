; vector3d-demo - optimised 3D vector rendering proof of concept
; for the Tandy Color Computer 3 (6809 and 6309)
;
; Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
; SPDX-License-Identifier: GPL-3.0-or-later
;
; Screen: GIME 256x192, 1 bit per pixel, 32 bytes per row, 6144 bytes.
; Three frame buffers in physical 8K blocks $30, $31 and $32 (key B uses
; two of them). The buffer being drawn ("back") is always mapped at
; logical $6000-$7FFF (MMU task 0, slot 3, register $FFA3), so drawing
; code never needs to know which buffer it is writing to.
; The program runs with DP = $00 and never returns to BASIC.
;
; This file: start-up, main loop, interrupt, keys, frame begin/end,
; fixed frame rate, T/P timing, text, clearing, maths and lines.
; The demo modes themselves are in modes.asm (included near the end);
; tables and generated code are in gen.asm (written by tools/gen.py).
; docs/DESIGN.md has diagrams of the flow and a list of the routines.
;
; Register conventions used throughout:
;   - DP is always $00, so "<name" is a 1-byte direct-page address.
;   - Routines say what they take and return; anything not mentioned
;     may be changed. Most of them change A, B (D) and X.
;   - Fixed point is written as integer.fraction bits: 12.4 means
;     12 bits of whole units and 4 bits of sixteenths.

	pragma	6309

BUF	equ	$6000		; back buffer window
BUFEND	equ	BUF+6144
BLKA	equ	$30		; physical block of buffer 0 (1 and 2 follow)
ZNEAR	equ	760		; maze wall near plane (47.5 units, 12.4 fixed): the
				; nearest walls reach rows 10-182, inside the fence
ZPORT	equ	32		; maze portal near plane (2 units)
MAXD	equ	7		; maze portal recursion depth at start (key V)

; ---------------------------------------------------------------- DP vars
; All variables live in the direct page ($0000-$00FF), so every access
; is a short, fast direct-page instruction. start clears them all.
	org	0
tick	rmb	2		; 60 Hz field counter (IRQ)
pend	rmb	1		; buffer waiting to be shown ($FF = none)
shown	rmb	1		; buffer on show
cpu	rmb	1		; 0 = 6809, 1 = 6309 (native mode)
back	rmb	1		; buffer currently mapped as back buffer
mode	rmb	1		; 0 menu, 1 lines, 2 objects, 3 maze
rbars	rmb	1		; raster bars on
colix	rmb	1		; palette choice
keys	rmb	8		; key matrix, 1 = down (per column)
press	rmb	8		; newly pressed this scan
vmask	rmb	1		; vertical line: bit mask of the column
lx0	rmb	1		; line endpoints: keep this order
ly0	rmb	1
lx1	rmb	1
ly1	rmb	1
ldxv	rmb	1		; line: |dx| (ldxv and ldyv must stay adjacent)
ldyv	rmb	1		; line: |dy|; vertical lines: rows - 1
lcnt	rmb	1		; line: pixels left
pptr	rmb	2		; shallow line: address of the patched exit
porig	rmb	3		; shallow line: the bytes the patch replaced
ymin	rmb	1		; objects: rows used by this frame's vertices
ymax	rmb	1
bbox	rmb	6		; ymin,ymax drawn into buffers 0, 1, 2
s8a	rmb	1		; smul8 operands (kept for the sign fix-up)
s8b	rmb	1
ma	rmb	2		; maths: multiplier, multiplicand, ...
mb	rmb	2
mr	rmb	4		; ... 32-bit result / dividend
md	rmb	2		; ... divisor
msign	rmb	1		; muldiv: sign of the result
dcnt	rmb	1		; general loop counter
rr	rmb	1		; objects: reciprocal for this vertex; matrix entry
tt	rmb	1		; scratch byte
lead	rmb	1		; number printing: leading-zero flag
dig	rmb	1		; number printing: digits left; FPS tens
v_stR	rmb	2		; CPU specific routine vectors
v_stL	rmb	2
v_proj	rmb	2
v_mdiv	rmb	2
frames	rmb	1		; frames shown since the FPS figure was last worked out
ftick	rmb	2		; tick when that count started
fps10	rmb	2		; frames a second x 10
tmp	rmb	2		; scratch
tmp2	rmb	2		; scratch (objects: name of the current object)
; objects
erase	rmb	1		; 0 full clear, 1 band clear
hidden	rmb	1		; 1 = hidden lines removed
objn	rmb	1		; current object (0 cube, 1 icosahedron, 2 dodecahedron)
anga	rmb	1		; turn about the upright axis (256 steps a turn)
angb	rmb	1		; tip (256 steps a turn)
sn	rmb	1		; sincos results, signed 1.7
cs	rmb	1
sa	rmb	1		; sin/cos of anga and angb, signed 1.7
ca	rmb	1
sb	rmb	1
cb	rmb	1
mat	rmb	9		; rotation matrix, row by row, signed 1.7
ovals	rmb	2		; object: its value table for this zoom
oxf	rmb	2		; object: compiled vertex code
oedg	rmb	2		; object: edge list
ofac	rmb	2		; object: face list
onval	rmb	1		; object: number of values, faces, vertices
onfac	rmb	1
onvert	rmb	1
; maze
pxf	rmb	2		; camera x, z in 12.4 world units
pzf	rmb	2
yaw	rmb	1
yawf	rmb	1		; smooth mode: fraction of yaw (turns 1.5 steps a field)
mrx	rmb	1		; smooth mode: x and z steps' remainders (0-31,
mrz	rmb	1		; 1/32 of a 12.4 step), carried to the next frame
camx	rmb	2		; integer units
camz	rmb	2
ci	rmb	1		; camera's cell (column i, row j of the map)
cj	rmb	1
X0	rmb	2		; camera space position of lattice point (0,0)
Z0	rmb	2
ptx	rmb	2		; getpt result: a lattice point in camera space
ptz	rmb	2
pax	rmb	2		; the two ends (a, b) of the wall or opening in hand
paz	rmb	2
pbx	rmb	2
pbz	rmb	2
ti	rmb	1		; camera's position inside its cell (grid poses)
tj	rmb	1
vi	rmb	1		; visit: cell, window, depth
vj	rmb	1
wl	rmb	1
wr	rmb	1
dep	rmb	1
dirp	rmb	2		; current direction record
ni	rmb	1		; the neighbouring cell being looked at
nj	rmb	1
ca_	rmb	1		; corner flags for ends a and b
cb_	rmb	1
sxa	rmb	2		; screen x of ends a and b (16 bit, may be off screen)
sxb	rmb	2
ta_	rmb	2		; wall half-height in pixels at ends a and b
tb_	rmb	2
cla	rmb	1		; end a / b moved by clipping
clb	rmb	1
nl	rmb	2		; doport: the new window (nl = left, nl+1 = right)
nr	rmb	2
mvd	rmb	2		; movement step; line test: result pointer
prof	rmb	1		; P profile: 0 off, else phase+1 (1-4)
pdone	rmb	1		; a profile has finished: show its line
prep	rmb	1		; 64-frame runs left in this phase
pacc	rmb	2		; ticks so far in this phase
bench	rmb	1		; frames left in an unlocked timing run
btick	rmb	2		; tick when the timing run started
fcyc	rmb	4		; last timing run: cycles per frame
res	rmb	10		; line test: ticks per set
txtd	rmb	1		; text rows need redrawing in this many buffers
spin	rmb	1		; objects: $FF = turn by themselves
nbuf	rmb	1		; 2 or 3 buffers
frate	rmb	1		; fixed frame rate: 0 free, else fields per frame
nextq	rmb	2		; fixed rate: field at which the next frame may go
late	rmb	2		; fixed rate: frames that missed their field
gmode	rmb	1		; maze: 0 smooth, 1 grid steps
ganim	rmb	1		; maze grid: sub-steps left in this step or turn
gdx	rmb	2		; maze grid: change of x, z, yaw per sub-step
gdz	rmb	2
gdy	rmb	1
gready	rmb	1		; grid pose tables built
gtab	rmb	1		; this frame's lookup routine (0 = none)
gpose	rmb	1		; this frame's grid pose (0-6)
gpbase	rmb	2		; table of this frame's pose
gpa	rmb	2		; last two points looked up (0 = none)
gpb	rmb	2
maxd	rmb	1		; maze: portal recursion depth (7, 5, 4, 3)
helpfor	rmb	1		; the demo (1-3) the help page was opened from
m1done	rmb	1		; the line test has results to show again
clrt	rmb	2		; line test: ticks for 256 clears
gu	rmb	1		; gbuild: lattice point being built
gv	rmb	1
zoom	rmb	1		; objects: zoom level 0-2 (key Z)
bxtop	rmb	1		; objects: this zoom's box (from zbox)
bxbot	rmb	1
bxc0	rmb	1		; first byte column
bxk	rmb	1		; 7-byte pushes a row (2 or 3)
bxend	rmb	2		; BUF + first column + width: a row's end
bcnt	rmb	1		; boxclr: rows left
fpsd	rmb	1		; FPS figure alone needs redrawing in this many buffers
fpsat	rmb	2		; its screen address (set by a full text redraw)
dirlast	rmb	1		; maze: compass point last drawn (0-7)
dird	rmb	1		; maze: compass needs redrawing in this many buffers
dirat	rmb	2		; its screen address
mtick	rmb	2		; tick at the last beginframe
dt	rmb	1		; fields since the frame before (0-8): motion is
				; scaled by it, so speeds don't depend on frame rate
gacc	rmb	1		; maze grid: fields not yet used for a sub-step
DPEND	equ	*

; ---------------------------------------------------------------- code
	org	$0E00
	setdp	0
	include	"gen.asm"
GENEND	equ	*
	ifgt	GENEND-$4200
	error	"generated code overlaps $4200"
	endc

	org	$4200

; ---------------------------------------------------------------- start
; LOADM jumps here (through the hook at $0167). Takes the machine over
; from BASIC: interrupts off, own stack, own direct page, GIME set up
; for 256x192x2, then the menu. BASIC is never returned to.
start	orcc	#$50		; IRQ and FIRQ off while we set up
	lds	#$0E00		; stack $0400-$0DFF, below the generated code
; The help pages are loaded at HELPLD, in the BASIC RAM the screen
; buffers will use; copy them to HELPRUN (block $34, above the grid
; pose tables) before anything else touches that memory.
	lda	#$34
	sta	$FFA5
	ldx	#HELPLD
	ldu	#HELPRUN
@h	ldd	,x++
	std	,u++
	cmpx	#helpend
	blo	@h
	clra
	tfr	a,dp		; DP = $00: all variables are direct page
	ldx	#0
@c	clr	,x+		; every variable starts at 0
	cmpx	#DPEND
	blo	@c
; CPU detection: $10 $43 is COMD on a 6309; a 6809 ignores the
; page-2 prefix and executes COMA.
	ldd	#$0001
	fcb	$10,$43		; COMD (6309) or COMA (6809)
	cmpb	#$01		; B untouched: it's a 6809
	beq	@m09
	lda	#1
	sta	<cpu
	ldmd	#1		; 6309 native mode
	ldu	#stL309
	ldy	#prj309
	ldd	#mdv309
	bra	@vec
@m09	ldu	#stL09
	ldy	#prj09
	ldd	#mdv09
; The routines that differ by CPU are called through these vectors
; (jsr [v_proj] and so on), so the rest of the code doesn't care.
@vec	std	<v_mdiv
	sty	<v_proj
	stu	<v_stL
	ldd	#stR09
	tst	<cpu
	beq	@v1
	ldd	#stR309
@v1	std	<v_stR
; GIME: CoCo 3 mode, MMU on, constant $FExx, 256x192x2 graphics
	sta	$FFD9		; 1.79 MHz
	lda	#$4C		; INIT0: CoCo 3 mode, MMU on, GIME IRQ/FIRQ off,
	sta	$FF90		; $FExx constant, standard SCS (disk at $FF40)
	clr	$FF91		; INIT1: MMU task 0, timer at 63.5 us
	clr	$FF92		; no GIME IRQ sources: the PIA's field sync is used
	clr	$FF93		; no GIME FIRQ sources
	lda	#$80		; VMODE: graphics, 60 Hz, 1 line per row
	sta	$FF98
	lda	#$08		; VRES: 192 rows, 32 bytes a row, 2 colours
	sta	$FF99
	clr	$FF9A		; border black
	clr	$FF9B
	clr	$FF9C		; no vertical scroll
	clr	$FF9F		; no horizontal offset
	clr	$FFB0		; palette 0 (background): black
	jsr	setcol		; palette 1 (lines): green
	ldd	#$C000		; show buffer 0: block $30 = address $60000,
	sta	$FF9D		; which the GIME takes in units of 8 bytes
	stb	$FF9E		; ($60000 / 8 = $C000)
	lda	#$FF
	sta	<pend		; no buffer waiting to be shown
	lda	#3
	sta	<nbuf		; three buffers to start with
; IRQ: PIA0 field sync (60 Hz). Both the $010C RAM vector and the
; $FEF7 secondary vector are pointed at our handler.
	lda	#$7E
	sta	$010C
	sta	$FEF7
	ldx	#irq
	stx	$010D
	stx	$FEF8
	lda	$FF01
	anda	#$FE		; PIA0 CA1 (horizontal sync): no interrupt
	sta	$FF01
	lda	$FF03
	ora	#$01		; PIA0 CB1 (field sync, 60 Hz): interrupt on
	sta	$FF03
	lda	$FF02		; read port B to clear any pending field sync
	andcc	#$EF		; IRQ on
	clr	$FF20		; logic analyser marker low (see beginframe)
	lda	#1
	sta	<hidden		; objects start with hidden lines removed ...
	lda	#$FF
	sta	<spin		; ... and turning by themselves
	lda	#$33		; grid pose tables: blocks $33-$34 at $8000-$BFFF
	sta	$FFA4		; (help pages in the top 2K of $34) and block $35
	lda	#$34		; at $C000-$DFFF (the poses turned by 8, 24, 40, 56)
	sta	$FFA5
	lda	#$35
	sta	$FFA6
	jsr	gbuild		; about 0.6 s on a 6809 (the screen stays blank)
	lda	#MAXD
	sta	<maxd
	clr	<mode		; start at the menu

; ---------------------------------------------------------------- main loop
; Every mode (m0-m4, in modes.asm) runs its own loop and comes back here
; when a key changes <mode>. This is the only place a mode is chosen.
mainlp	jsr	unpatch		; a profile cut short by BREAK leaves no RTS behind
	clr	<prof
	lda	<mode
	lbeq	m0
	cmpa	#1
	lbeq	m1
	cmpa	#2
	lbeq	m2
	cmpa	#3
	lbeq	m3
	jmp	m4

; ---------------------------------------------------------------- IRQ
; 60 Hz, at the start of vertical blanking (PIA0 field sync). This is
; where buffers are flipped: endframe only queues a finished buffer in
; <pend>, and the flip happens here, during blanking, so a frame is never
; seen half drawn. Also counts fields in <tick>, the program's clock.
; Short on purpose (about 40 cycles): it runs during every frame.
irq	lda	$FF02		; acknowledge the PIA's field sync interrupt
	lda	<pend		; a buffer waiting? show it now
	bmi	@n		; $FF: nothing queued
	sta	<shown
	lsla
	ldx	#vidtab		; buffer number -> GIME video start address
	ldd	a,x
	sta	$FF9D
	stb	$FF9E
	lda	#$FF
	sta	<pend		; queue empty again
@n	ldd	<tick
	addd	#1
	std	<tick
	rti

; ---------------------------------------------------------------- palette
; Key C: the line colour (palette register 1) cycles through these RGB
; values: green, white, yellow, cyan. The background stays black.
pals	fcb	$12,$3F,$36,$1B
setcol	ldx	#pals
	ldb	<colix
	andb	#3
	lda	b,x
	sta	$FFB1
	rts

; ---------------------------------------------------------------- keys
; Scan all 8 columns. keys[c] bit r = key down; press[c] = new presses.
; The keyboard is a matrix: writing a 0 to one bit of $FF02 (PIA0 port B)
; selects a column, and the rows of that column read back as 0 bits in
; $FF00. A key is column c, row r: e.g. W is press+7 bit $04, H press+0
; bit $02. press[] is "down now and not down last scan", so a held key
; acts once; the arrows use keys[] instead, to act while held.
scankeys
	ldx	#0		; column 0-7
	ldb	#$FE		; one 0 bit: the column being read
@l	stb	$FF02
	lda	$FF00
	coma			; 1 = key down
	anda	#$7F		; bit 7 is the joystick comparator, not a key
	pshs	a
	lda	keys,x		; last scan
	coma
	anda	,s		; down now, up last time
	sta	press,x
	puls	a
	sta	keys,x
	leax	1,x
	orcc	#1		; shift a 1 in behind the 0: next column
	rolb
	cmpx	#8
	bne	@l
	lda	#$FF		; no column selected
	sta	$FF02
	rts

; global keys: 1/2/3 mode, BREAK menu, R raster bars, C colour, H/ENTER help, F frame rate.
; Called by every mode right after scankeys. Returns with the Z flag
; clear if <mode> was changed (the caller then jumps to mainlp), Z set
; if the mode stays. The checks are in priority order: a mode key wins.
globkeys
	lda	<press+2
	bita	#$40		; BREAK
	beq	@k1
	clra
	bra	@set
@k1	lda	<press+1
	bita	#$10		; '1'
	beq	@a
	lda	#1
	bra	@set
@a	lda	<press+2
	bita	#$10		; '2'
	beq	@b
	lda	#2
	bra	@set
@b	lda	<press+3
	bita	#$10		; '3'
	beq	@c
	lda	#3
@set	sta	<mode
	andcc	#$FB		; Z clear = mode changed
	rts
@c	lda	<press+0
	bita	#$42		; 'H' or ENTER: this demo's help page
	beq	@c2
	lda	<mode
	beq	@c2		; not from the menu ...
	cmpa	#4
	bhs	@c2		; ... nor from the help page itself
	sta	<helpfor	; remember which demo to go back to
	lda	#4		; mode 4: help page
	bra	@set
@c2	lda	<press+2
	bita	#$04		; 'R': raster bars
	beq	@d
	com	<rbars
	clr	$FF9A		; border back to black (bar sets it when on)
@d	lda	<press+3
	bita	#$01		; 'C'
	beq	@e
	inc	<colix
	jsr	setcol
@e	lda	<press+6
	bita	#$01		; 'F': frame rate free, 60, 30, 20
	beq	@f
	lda	<frate
	inca
	cmpa	#5
	blo	@g
	clra
@g	sta	<frate
	jsr	ratereset	; time the new rate from now
	lda	<nbuf
	sta	<txtd		; status line shows RATE: redraw it
@f	orcc	#$04		; Z set = stay
	rts

; Fixed frame rate (key F: free, 60, 30, 20, 15 fps = 0-4 fields per
; frame). Frames go to the screen every frate fields, at
; fields nextq, nextq+frate, ... A frame that is ready early waits for
; its field. One that misses it goes at once, is counted in late, and
; the next ones are timed from there.
; Called by endframe before the buffer is queued; the IRQ then shows
; it at the next field, so a frame waiting here goes up on field nextq.
pace	ldd	<tick
	subd	<nextq
	bmi	pace		; before its field: wait
	beq	@on		; exactly on time
	ldd	<late		; after it: count a late frame ...
	addd	#1
	std	<late
	ldd	<tick		; ... and time the next one from now
	bra	@n
@on	ldd	<nextq
@n	addb	<frate		; next frame's field = this one + frate
	adca	#0
	std	<nextq
	rts

; start the fixed-rate timing again from now
ratereset
	ldd	#0
	std	<late
	ldd	<tick
	addb	<frate
	adca	#0
	std	<nextq
	rts

; ---------------------------------------------------------------- frames
; Wait until the last flip happened, work out dt (fields of time since
; the last frame began: all motion is scaled by it, so speeds don't
; depend on the frame rate), then map the new back buffer.
; Every demo frame is: beginframe, clear, draw, (text), endframe.
; With three buffers there's always a free one (<back> is neither shown
; nor queued), so nothing waits here. With two, the one to draw into is
; the one being replaced on screen, so wait until the queued frame has
; actually gone up. Timing runs (T, P) never flip, so never wait.
beginframe
	tst	<bench
	bne	@m
	lda	<nbuf		; two buffers: wait until the last one is on show
	cmpa	#3
	beq	@m
@w	tst	<pend
	bpl	@w
@m	ldx	<tick		; dt = fields since the last frame began,
	tfr	x,d		; at most 8 (after a pause, or a slow
	subd	<mtick		; frame, don't jump far: 8 fields keeps a
	stx	<mtick		; maze step inside the collision radius)
	tsta
	bne	@big
	cmpb	#8
	bls	@dt
@big	ldb	#8
@dt	tst	<bench		; a T or P run turns the object 1 frame's worth
	beq	@st		; per frame, as before v1.0.0, so its timings
	ldb	#1		; cover the same angles at any speed
@st	stb	<dt
	lda	<back
	adda	#BLKA		; buffer 0-2 -> physical block $30-$32
	sta	$FFA3		; mapped at $6000: all drawing goes there
	lda	#$02
	sta	$FF20		; logic analyser marker high: frame work
	rts

; GIME video start ($FF9D/$FF9E) of each buffer: block * $2000 / 8
vidtab	fdb	$C000,$C400,$C800

; End a frame. Normally: queue the drawn buffer for the IRQ to show,
; pick the next back buffer, and every 32 frames work out the FPS
; figure. During a T or P timing run (<bench> counting down) nothing is
; shown; when the run's 64 frames are done the cycles per frame are
; worked out from the fields they took.
endframe
	clr	$FF20		; marker low
	tst	<bench
	beq	@nb
; unlocked timing run: no flip, count down, then cycles/frame =
; ticks * 29868 / 64
	clr	$FF9A
	dec	<bench
	bne	@r
	ldd	<tick
	subd	<btick	; D = fields the 64 frames took
	tst	<prof
	lbne	profrun		; part of a P profile: it adds up the passes
	std	<ma
	ldd	#29868		; cycles in a field (262 lines x 114 cycles)
	std	<mb
	jsr	umul16		; mr = fields x 29868
	ldb	#6		; / 64 frames
@sh	lsr	<mr
	ror	<mr+1
	ror	<mr+2
	ror	<mr+3
	decb
	bne	@sh
	ldd	<mr
	std	<fcyc
	ldd	<mr+2
	std	<fcyc+2
	lda	<nbuf
	sta	<txtd
	ldd	<tick		; restart the frame-rate window
	std	<ftick
	clr	<frames
@r	rts
; queue this buffer to be shown at the next field (one can wait at a time)
@nb	tst	<frate		; fixed frame rate: wait for this frame's field
	beq	@w
	jsr	pace
@w	tst	<pend		; only one buffer can wait: if one still is,
	bpl	@w		; wait for the IRQ to show it
	orcc	#$10		; IRQ off while <pend>, <shown> and <back> change
	lda	<back
	sta	<pend		; queued: shown at the next field
	ldb	<nbuf
	cmpb	#3
	beq	@t
	eora	#1		; two buffers: the other one
	bra	@s
@t	lda	#3		; three: the one neither shown nor waiting
	suba	<shown		; (buffers are 0, 1, 2: the three add up to 3)
	suba	<pend
@s	sta	<back
	andcc	#$EF		; IRQ on again
	clr	$FF9A		; raster bars: border black between frames
; frame rate: every 32 frames, fps*10 = 32*59.92*10 / ticks
	inc	<frames
	lda	<frames
	anda	#31
	bne	@x
	ldd	<tick
	subd	<ftick
	std	<md		; fields the last 32 frames took
	ldd	<tick
	std	<ftick
	clr	<mr
	clr	<mr+1
	ldd	#19174		; 32 frames x 59.92 fields/s x 10
	std	<mr+2
	jsr	udiv		; fps x 10 = 19174 / fields
	ldd	<mr+2
	std	<fps10
	lda	<nbuf		; only the FPS figure changed: redraw just that
	sta	<fpsd		; (a whole text redraw cost a maze frame on a
@x	rts			; 6809 about 16,000 cycles, and showed as a hitch)

; start an unlocked 64-frame timing run (key T)
; "Unlocked": frames are drawn back to back without waiting for the
; screen or drawing text, so the time measured is the drawing alone.
; endframe counts <bench> down and works out the result.
NBENCHF	equ	64
starttime
@w	tst	<pend		; let a queued frame go up first
	bpl	@w
	clr	<pdone
	jsr	unpatch		; T during a profile ends the profile
	clr	<prof
	lda	#NBENCHF
	sta	<bench
	lda	<nbuf
	sta	<txtd
	ldd	<tick
	std	<btick
	rts

; mr (32 bit) / 10 -> mr, remainder in B
; udiv only divides 32 by 16 bits when the quotient fits in 16 bits, so
; this divides in two steps, high word then low word, like long division
; by hand. Used for printing numbers (one call per digit), which makes
; it slow: about 900 cycles a digit on a 6809. Not for every frame.
div10	ldd	#10
	std	<md
	ldd	<mr+2
	pshs	d
	ldd	<mr
	std	<mr+2
	clr	<mr
	clr	<mr+1
	jsr	udiv
	ldx	<mr+2
	std	<mr
	puls	d
	std	<mr+2
	pshs	x
	jsr	udiv
	puls	x
	stx	<mr
	rts

; print mr (32 bit unsigned) as 7 characters, right aligned
p32	lda	#7
	pshs	x
	bsr	fmt32
	puls	x
	jmp	prt
; print mr (32 bit unsigned) without padding
p32l	lda	#7
	pshs	x
	bsr	fmt32
	puls	x
@s	lda	,y
	cmpa	#' '
	lbne	prt
	leay	1,y
	bra	@s
; format mr (32 bit unsigned) right aligned in A characters (at most 7);
; returns Y pointing at the text (in numbuf, ends with a zero byte)
; Digits are made from the right (least significant first), so the
; text is built backwards from the end of numbuf.
fmt32	sta	<dig
	ldu	#numbuf+7
@d	pshs	u
	jsr	div10
	puls	u
	addb	#'0'
	stb	,-u
	dec	<dig
	ldd	<mr
	bne	@d
	ldd	<mr+2
	bne	@d
@f	tst	<dig
	beq	@p
	lda	#' '
	sta	,-u
	dec	<dig
	bra	@f
@p	tfr	u,y
	rts
numbuf	rmb	7
	fcb	0

;;; on-screen status, NAME:VALUE pairs split by ", "
; All text is drawn by the mode's own text code, only in frames where
; <txtd> (whole text) or <fpsd> (FPS figure only) says it's needed.
; objects row 21: "T:24617", or the P result
t_sep	fcc	/, /
	fcb	0
t_tl	fcc	/T:/
	fcb	0
t_run	fcc	/RUNNING/
	fcb	0
timeline
	ldx	#BUF+21*256
	tst	<pdone
	lbne	profline
	ldy	#t_tl
	jsr	prt
	ldy	#t_run
	tst	<bench
	lbne	prt
	ldd	<fcyc
	std	<mr
	ldd	<fcyc+2
	std	<mr+2
	jmp	p32l

; maze row 23: "T:94737, VIEW:7, GRID, H:HELP", or the P result
t_mt	fcc	/T:/
	fcb	0
t_mk	fcc	/, VIEW:/
	fcb	0
t_mg	fcc	/, GRID/
	fcb	0
t_ms	fcc	/, SMOOTH/
	fcb	0
t_mk2	fcc	/, H:HELP/
	fcb	0
mzline	ldx	#BUF+23*256
	tst	<pdone
	lbne	profline
	ldy	#t_mt
	jsr	prt
	ldd	<fcyc
	std	<mr
	ldd	<fcyc+2
	std	<mr+2
	jsr	p32l
	ldy	#t_mk		; V = view depth
	jsr	prt
	lda	<maxd
	adda	#'0'
	jsr	pchr
	ldy	#t_ms
	tst	<gmode
	beq	@s
	ldy	#t_mg
@s	jsr	prt
	ldy	#t_mk2
	jmp	prt

; ---------------------------------------------------------------- profile
; Key P: four timed passes of 256 frames each (4 x 64), drawn without
; waiting for the screen and without text:
;   pass 1 everything, 2 no clearing, 3 no line drawing, 4 neither.
; A stage is switched off by writing RTS over the first byte of its
; routine (clearband and boxclr, line), so normal frames pay nothing for
; this. psav keeps the bytes written over; unpatch puts them back, and
; mainlp and enterdb call it, so a profile cut short can't leave a
; routine switched off.
; Results, cycles per frame (32 bit each): pres+0 pass 1 ... pres+12
; pass 4; then clear = p1-p2, lines = p1-p3, rest = p1-clear-lines.
; Pass 4 is kept to check that the stages add up.
NPREP	equ	4
pres	rmb	16
pclr	rmb	4
plin	rmb	4
prst	rmb	4
psav	fcb	0,0,0	; first bytes of clearband, line and boxclr
t_pc	fcc	/,C:/
	fcb	0
t_pl	fcc	/,L:/
	fcb	0
t_pr	fcc	/,R:/
	fcb	0

startprof
@w	tst	<pend
	bpl	@w
	clr	<pdone
	lda	#1
	sta	<prof
	bsr	pphase
	lda	<nbuf
	sta	<txtd
	rts

; set up the pass in prof (1-4): patches, counters, start the run
; prof - 1 as two bits: bit 0 = clearing off, bit 1 = lines off, which
; gives passes 1-4 = all, no clear, no lines, neither.
pphase	jsr	unpatch
	lda	<prof
	deca
	bita	#1
	beq	@a
	lda	clearband
	sta	psav
	lda	boxclr
	sta	psav+2
	lda	#$39		; RTS
	sta	clearband
	sta	boxclr
	lda	<prof
	deca
@a	bita	#2
	beq	@b
	lda	line
	sta	psav+1
	lda	#$39
	sta	line
@b	lda	#NPREP
	sta	<prep
	clr	<pacc
	clr	<pacc+1
pnext	lda	#NBENCHF
	sta	<bench
	ldd	<tick
	std	<btick
	rts

; put back whatever pphase wrote over
unpatch	lda	psav
	beq	@a
	sta	clearband
	clr	psav
@a	lda	psav+1
	beq	@b
	sta	line
	clr	psav+1
@b	lda	psav+2
	beq	@c
	sta	boxclr
	clr	psav+2
@c	rts

; end of a 64-frame run during a profile; D = ticks it took
profrun	addd	<pacc
	std	<pacc
	dec	<prep
	bne	pnext
; pass done: cycles per frame = ticks * 29868 / 256
	std	<ma
	ldd	#29868
	std	<mb
	jsr	umul16
	lda	<prof
	deca
	lsla
	lsla
	ldx	#pres
	leax	a,x
	lda	<mr+1		; / 256 frames = >> 8: mr's top 3 bytes
	ldb	<mr+2
	std	2,x
	clr	,x
	lda	<mr
	sta	1,x
	lda	<prof
	cmpa	#4
	beq	@done
	inca
	sta	<prof
	jmp	pphase
@done	jsr	unpatch
	clr	<prof
; clear = p1 - p2, lines = p1 - p3, rest = p1 - clear - lines
	ldx	#pres
	ldy	#pres+4
	ldu	#pclr
	bsr	sub32
	ldx	#pres
	ldy	#pres+8
	ldu	#plin
	bsr	sub32
	ldx	#pres
	ldy	#pclr
	ldu	#prst
	bsr	sub32
	ldx	#prst
	ldy	#plin
	ldu	#prst
	bsr	sub32
	bsr	pmk
	lda	#1
	sta	<pdone
	lda	<nbuf
	sta	<txtd
	ldd	<tick		; restart the frame-rate window
	std	<ftick
	clr	<frames
	rts

; ,u = ,x - ,y (32 bit, big-endian); U may equal X
sub32	ldd	2,x
	subd	2,y
	pshs	d
	ldd	,x
	sbcb	1,y
	sbca	,y
	std	,u
	puls	d
	std	2,u
	rts

; "T:94737,C:8867,L:12951,R:45968": pass 1 and the three stages, made
; into text once when the profile ends, so redrawing it costs no more
; than the T line. No spaces after the commas, to fit 32 columns; cut
; at 32 characters in case all four numbers are long.
profstr	rmb	48
pmk	ldu	#profstr
	ldd	#'T*256+':
	std	,u++
	ldy	#pres
	bsr	@n
	ldy	#t_pc
	bsr	@s
	ldy	#pclr
	bsr	@n
	ldy	#t_pl
	bsr	@s
	ldy	#plin
	bsr	@n
	ldy	#t_pr
	bsr	@s
	ldy	#prst
	bsr	@n
	clr	,u
	clr	profstr+32
	rts
@n	ldd	,y
	std	<mr
	ldd	2,y
	std	<mr+2
	lda	#7
	pshs	u
	jsr	fmt32
	puls	u
@t	lda	,y		; no padding
	cmpa	#' '
	bne	@s
	leay	1,y
	bra	@t
@s	lda	,y+
	beq	@x
	sta	,u+
	bra	@s
@x	rts

profline
	ldy	#profstr
	jmp	prt

; clear the objects mode's text rows (0-23 and 168-191)
cleartext
	clra
	ldb	#23
	jsr	clearband
	lda	#168
	ldb	#191
	jmp	clearband

; Clear rows A-B (A = $FF: nothing) of the objects' box, which is a whole
; number of 7-byte pushes wide, so nothing outside it is touched. U goes
; from the end of the bottom row's part upwards, a row at a time.
; PSHU A,B,DP,X,Y stores 7 bytes below U in 12 cycles (DP is $00 and
; A, B, X, Y are zeroed, so all 7 bytes are zero) - much faster than
; storing a byte or a word at a time. Two or three of them clear one
; row of the box; LEAU then moves U to the end of the box's part of the
; row above (U went down by 14 or 21; a row is 32 bytes).
boxclr	cmpa	#$FF
	beq	@x		; band erase with nothing drawn yet
	pshs	b
	nega
	adda	,s		; rows = B - A + 1
	inca
	sta	<bcnt
	puls	b
	lda	#32
	mul			; D = bottom row x 32
	addd	<bxend		; + BUF + end column: just after the last byte
	tfr	d,u
	clra			; everything that PSHU pushes must be 0
	clrb
	tfr	d,x
	tfr	d,y
	lda	<bxk
	cmpa	#3
	beq	@k3a
	clra			; A held bxk: zero it again
@k2	pshu	a,b,dp,x,y	; 14 bytes a row
	pshu	a,b,dp,x,y
	leau	-18,u	; -32 + 14: end of the row above
	dec	<bcnt
	bne	@k2
	rts
@k3a	clra
@k3	pshu	a,b,dp,x,y	; 21 bytes a row
	pshu	a,b,dp,x,y
	pshu	a,b,dp,x,y
	leau	-11,u	; -32 + 21
	dec	<bcnt
	bne	@k3
@x	rts

; set up the box for this zoom, and fence it with dots in all three
; buffers: dotted rows just above and below it, and a dot every 4 rows
; one pixel outside its sides. Nothing draws or clears there afterwards.
; zbox (generated by tools/gen.py from a worst-case bound, see
; docs/TECHNICAL.md "Zoom") has 4 bytes per zoom: top row, bottom row,
; first byte column, 7-byte pushes per row.
zsetup	ldx	#zbox
	ldb	<zoom
	lslb
	lslb
	abx
	ldd	,x
	std	<bxtop		; bxtop, bxbot
	ldd	2,x
	std	<bxc0		; bxc0, bxk
	lda	<bxk		; width = 7k
	ldb	#7
	mul
	addb	<bxc0
	addd	#BUF
	std	<bxend
	lda	#BLKA		; for each of the three buffers:
@b	sta	$FFA3
	pshs	a
	lda	<bxtop		; dotted row just above the box
	deca
	bsr	@h
	lda	<bxbot		; and just below it
	inca
	bsr	@h
	lda	<bxtop		; sides, rows top-1 .. bottom+1
	deca
@s	pshs	a
	bsr	@ra
	ldb	<bxc0
	decb
	abx
	lda	#$02		; second pixel left of the box
	sta	,x
	ldb	<bxk
	lda	#7
	mul
	incb
	abx
	lda	#$40		; second pixel right of it
	sta	,x
	puls	a
	adda	#4
	cmpa	<bxbot
	bls	@s
	puls	a
	inca
	cmpa	#BLKA+3
	bne	@b
	rts
; row A address -> X
@ra	ldb	#32
	mul
	addd	#BUF
	tfr	d,x
	rts
; dotted row A across the box, corners included
@h	bsr	@ra
	ldb	<bxc0
	decb
	abx
	lda	#$02
	sta	,x+
	lda	<bxk
	ldb	#7
	mul
	lda	#$88
@l	sta	,x+
	decb
	bne	@l
	lda	#$40
	sta	,x
	rts

; key B: switch between 2 and 3 buffers (Z clear = switched; the mode
; then starts again, which clears all three buffers)
keyB	lda	<press+2
	bita	#$01		; 'B'
	beq	@x
	lda	<nbuf
	eora	#1		; 2 <-> 3
	sta	<nbuf
	andcc	#$FB
@x	rts

; key P pressed? (Z clear = yes)
keyP	lda	<press+0
	bita	#$04		; 'P'
	rts

; key T pressed? (Z clear = yes)
keyT	lda	<press+4
	bita	#$04		; 'T'
	rts

; raster bar colour (border) if enabled
; A = colour. Modes call this between stages (clearing, maths, lines,
; text), so with key R on, the border's colour bands show how far down
; the screen the beam got during each stage: a live time chart.
bar	tst	<rbars
	beq	@x
	sta	$FF9A
@x	rts

; ---------------------------------------------------------------- clear
; The whole buffer mapped at $6000: U starts at its end and clr_full
; (generated: one 5-byte push, then 877 7-byte pushes) works down to
; its start. 6144 bytes in about 10,600 cycles on a 6809.
clearall
	ldu	#BUFEND
	clra
	clrb
	tfr	d,x
	tfr	d,y
	jmp	clr_full

; The fence: dotted lines on rows A and B in all three buffers, just
; outside the rows a mode clears and draws in. Drawn once when the mode
; starts (enterdb has cleared the buffers); the 3D clear stops a row
; short of it, because a band clear can zero up to 6 bytes of the row
; before its band. Only a text clear reaches a fence row, so the text
; code puts that row back with dotrow when it redraws the text.
fence	pshs	b,a
	lda	#BLKA
@b	sta	$FFA3
	pshs	a
	ldb	1,s
	bsr	dotrow
	ldb	2,s
	bsr	dotrow
	puls	a
	inca
	cmpa	#BLKA+3
	bne	@b
	leas	2,s
	rts
; dotted row B in the buffer mapped at slot 3
dotrow	lda	#32
	mul
	addd	#BUF
	tfr	d,x
	ldd	#$8820		; a dot every 4 pixels, 32 bytes
@l	sta	,x+
	decb
	bne	@l
	rts

; general band clear (any row count): A = top, B = bottom
; Jumps into the middle of the same unrolled pushes as clearall, at the
; point (from the generated table bandent) that leaves just enough
; pushes for the band. Pushes are 7 bytes and rows 32, so the last push
; can zero up to 6 bytes of the row above the band: callers keep that
; row free of anything that must stay (see "fence").
; The jump is made by pushing the entry address and "returning" to it
; (the final RTS); clr_end's own RTS then returns to our caller.
clearband
	cmpa	#$FF
	beq	@x		; band erase with nothing drawn yet
	pshs	a
	incb
	pshs	b
	lda	#32
	mul
	addd	#BUF
	tfr	d,u		; U = just after the bottom row
	puls	b
	subb	,s+		; rows
	ldx	#bandent
	abx
	abx
	ldx	,x		; entry point for that many rows
	pshs	x		; RTS below goes there
	clra
	clrb
	tfr	d,x
	tfr	d,y
@x	rts

; ---------------------------------------------------------------- text
; print 0-terminated string at Y to screen address X
prt	lda	,y+
	beq	@x
	jsr	pchr
	bra	prt
@x	rts

; A = character, X = screen address; X advances by one
; The font (generated) has 8 bytes per character from space (32) up,
; one byte per pixel row. Each of the 8 rows is stored straight to the
; screen, 32 bytes apart, so a character overwrites its whole 8x8 cell:
; nothing under it needs clearing first.
pchr	pshs	u
	suba	#32		; font starts at the space
	ldb	#8
	mul
	addd	#font
	tfr	d,u
	lda	,u+
	sta	,x
	lda	,u+
	sta	32,x
	lda	,u+
	sta	64,x
	lda	,u+
	sta	96,x
	lda	,u+
	sta	128,x
	lda	,u+
	sta	160,x
	lda	,u+
	sta	192,x
	lda	,u
	sta	224,x
	leax	1,x
	puls	u,pc

; D = unsigned value, printed as 5 characters, right aligned
; Each digit is found by subtracting its power of ten until it goes
; below zero. Leading zeros print as spaces (the last digit always
; prints). Used by the line test's table.
pow10	fdb	10000,1000,100,10,1
pnum	ldy	#pow10
	clr	<lead
@d	clr	<dig
@s	subd	,y
	bcs	@r
	inc	<dig
	bra	@s
@r	addd	,y
	pshs	d
	lda	<dig
	bne	@nz
	tst	<lead
	bne	@nz
	cmpy	#pow10+8
	beq	@nz
	lda	#' '
	bra	@p
@nz	inc	<lead
	lda	<dig
	adda	#'0'
@p	jsr	pchr
	puls	d
	leay	2,y
	cmpy	#pow10+10
	blo	@d
	rts

; D = value * 10, printed as "n.n" without padding (status lines)
pdec1l	std	<mr+2
	clr	<mr
	clr	<mr+1
	ldd	#10
	std	<md
	jsr	udiv
	pshs	b
	clr	<mr		; quotient (16 bit) is in mr+2
	clr	<mr+1
	jsr	p32l
	lda	#'.'
	jsr	pchr
	puls	a
	adda	#'0'
	jmp	pchr

; D = value * 10, printed as "nnnn.n"
pdec1	std	<mr+2
	clr	<mr
	clr	<mr+1
	ldd	#10
	std	<md
	jsr	udiv
	pshs	b
	ldd	<mr+2
	jsr	pnum
	lda	#'.'
	jsr	pchr
	puls	a
	adda	#'0'
	jmp	pchr

; "BUF:3" at X
cpun	fcc	/6809/
	fcb	0
cpuh	fcc	/6309/
	fcb	0
t_bufl	fcc	/BUF:/
	fcb	0
fpst	fcc	/, FPS:/
	fcb	0
status	ldy	#t_bufl
	jsr	prt
	lda	<nbuf
	adda	#'0'
	jmp	pchr

; ", FPS:58.1" at X. Notes where the figure goes, so that when only the
; figure changes it can be redrawn alone. Returns with X at the figure
; (it is always 4 characters wide: step over it to print after it).
pfpsl	ldy	#fpst
	jsr	prt
	stx	<fpsat
; the FPS figure at X: "58.1" or " 9.5", always 4 characters, so a
; shorter figure leaves no old digit behind and what follows stays put. Each character overwrites
; its whole cell, so nothing needs clearing. Digits by subtraction (fps10
; is at most 600): a few hundred cycles, not a 32-bit division per digit.
pfpsv	pshs	x
	ldd	<fps10
	clr	<dig		; tens
@t	cmpd	#100
	blo	@o
	subd	#100
	inc	<dig
	bra	@t
@o	lda	#'0'		; ones in A, tenths in B
@u	cmpb	#10
	blo	@p
	subb	#10
	inca
	bra	@u
@p	pshs	b
	pshs	a
	lda	<dig		; tens, or a space: always 4 characters, so
	beq	@sp		; whatever follows stays put
	adda	#'0'
	bra	@tp
@sp	lda	#' '
@tp	jsr	pchr
	puls	a
	jsr	pchr		; ones
	lda	#'.'
	jsr	pchr
	puls	a
	adda	#'0'
	jsr	pchr		; tenths
	puls	x,pc

; maze: "DIR:NE" at X - the compass point the camera faces. Yaw 0 is
; north (+z), 64 east (+x), 128 south, 192 west; each point covers 32
; steps of yaw (45 degrees), centred on it. Notes where the 2 letters go
; and which point is shown, so that a change can be drawn in place.
t_dir	fcc	/DIR:/
	fcb	0
dirtxt	fcc	/N NEE SES SWW NW/
pdir	ldy	#t_dir
	jsr	prt
	stx	<dirat
; the compass point at X, 2 characters (padded), and remember it
pdirv	lda	<yaw
	adda	#16		; round to the nearest point
	lsra
	lsra
	lsra
	lsra
	lsra			; 0-7
	sta	<dirlast
	lsla
	ldy	#dirtxt
	leay	a,y
	lda	,y+
	jsr	pchr
	lda	,y
	jmp	pchr

; maze, frames without a full text redraw: if the compass point has
; changed, redraw just it, in each buffer in turn (as the FPS figure)
dironly	lda	<yaw
	adda	#16
	lsra
	lsra
	lsra
	lsra
	lsra
	cmpa	<dirlast
	beq	@c
	ldb	<nbuf		; changed: every buffer needs it
	stb	<dird
@c	tst	<dird
	beq	@x
	dec	<dird
	ldx	<dirat
	bra	pdirv
@x	rts

; the FPS figure alone, in the buffer being drawn, if it's due
fpsonly	tst	<fpsd
	beq	@x
	dec	<fpsd
	ldx	<fpsat
	lbra	pfpsv
@x	rts

; "CPU:6809" at X
t_cpul	fcc	/CPU:/
	fcb	0
pcpu	ldy	#t_cpul
	jsr	prt
	ldy	#cpun
	tst	<cpu
	beq	@a
	ldy	#cpuh
@a	jmp	prt

; "RATE:FREE" or "RATE:30" at X
t_rate	fcc	/RATE:/
	fcb	0
t_fr	fcc	/FREE/		; 5 bytes each
	fcb	0
	fcc	/60/
	fcb	0,0,0
	fcc	/30/
	fcb	0,0,0
	fcc	/20/
	fcb	0,0,0
	fcc	/15/
	fcb	0,0,0
prate	ldy	#t_rate
	jsr	prt
	ldy	#t_fr
	lda	<frate
	ldb	#5
	mul
	leay	d,y
	jmp	prt

; ---------------------------------------------------------------- maths
; signed 8x8: A * B -> D
; MUL is unsigned. For a negative operand, its unsigned value is 256
; more than its signed one, which adds 256 x (the other operand) to the
; product; taking the other operand off the high byte undoes that.
smul8	sta	<s8a
	stb	<s8b
	mul
	tst	<s8a
	bpl	@a
	suba	<s8b
@a	tst	<s8b
	bpl	@b
	suba	<s8a
@b	rts

; unsigned 16x16: ma * mb -> mr (32 bit)
; Four 8x8 MULs: low x low, high x high, then the two cross products
; added in at the middle (carries into the top byte).
umul16	lda	<ma+1
	ldb	<mb+1
	mul
	std	<mr+2
	lda	<ma
	ldb	<mb
	mul
	std	<mr
	lda	<ma+1
	ldb	<mb
	mul
	addd	<mr+1
	std	<mr+1
	bcc	@a
	inc	<mr
@a	lda	<ma
	ldb	<mb+1
	mul
	addd	<mr+1
	std	<mr+1
	bcc	@b
	inc	<mr
@b	rts

; unsigned 32/16: mr / md -> quotient in mr+2 (16 bit), remainder in D.
; Requires mr high word < md.
; Shift-and-subtract, one quotient bit per pass, 16 passes: D holds the
; running remainder, and each quotient bit is shifted into mr+2/mr+3 as
; the dividend's low word shifts out. About 400 cycles on a 6809.
udiv	ldd	<mr
	pshs	a
	lda	#16
	sta	<dcnt
	puls	a
@l	lsl	<mr+3
	rol	<mr+2
	rolb
	rola
	bcs	@s
	cmpd	<md
	blo	@n
@s	subd	<md
	inc	<mr+3
@n	dec	<dcnt
	bne	@l
	rts

; signed muldiv: ma * mb / md -> D (all signed 16 bit), 6809 version
; Called through v_mdiv. Used by the maze's clipping. Works on the
; absolute values (umul16, udiv) and puts the sign back at the end.
mdv09	clr	<msign
	ldd	<ma
	bpl	@a
	com	<msign
	coma
	comb
	addd	#1
	std	<ma
@a	ldd	<mb
	bpl	@b
	com	<msign
	coma
	comb
	addd	#1
	std	<mb
@b	ldd	<md
	bpl	@c
	com	<msign
	coma
	comb
	addd	#1
	std	<md
@c	jsr	umul16
	jsr	udiv
	ldd	<mr+2
	tst	<msign
	bpl	@x
	coma
	comb
	addd	#1
@x	rts

; 6309 version: MULD then DIVQ
mdv309	ldd	<ma
	muld	<mb		; Q (D:W) = D x mb, signed 32-bit
	divq	<md		; W = Q / md, D = remainder, signed
	tfr	w,d
	rts

; projection: D = X (signed), mb = RZ  ->  D = (X * RZ) >> 13
; Called through v_proj. RZ comes from the maze's reciprocal table
; (rztab = 131072 / depth), so this is "X / depth" scaled to pixels,
; with a multiply instead of a divide. >> 13 is done as << 3 and then
; taking the top 16 bits of the 32-bit product.
prj09	clr	<msign
	tsta
	bpl	@a
	com	<msign
	coma
	comb
	addd	#1
@a	std	<ma
	jsr	umul16
	lsl	<mr+2
	rol	<mr+1
	rol	<mr
	lsl	<mr+2
	rol	<mr+1
	rol	<mr
	lsl	<mr+2
	rol	<mr+1
	rol	<mr
	ldd	<mr
	tst	<msign
	bpl	@x
	coma
	comb
	addd	#1
@x	rts

prj309	muld	<mb		; Q = X x RZ (signed)
	addr	w,w		; Q << 1 (W's carry into D) ...
	rold
	addr	w,w		; ... << 2 ...
	rold
	addr	w,w		; ... << 3: D = Q >> 13
	rold
	rts

; A = angle -> <sn, <cs
; 256 steps a turn, signed 1.7 (+-127). Cosine is sine a quarter turn
; (64 steps) on; B wraps round at 256 by itself.
sincos	ldx	#sintab
	tfr	a,b
	abx
	lda	,x
	sta	<sn
	ldx	#sintab
	addb	#64
	abx
	lda	,x
	sta	<cs
	rts

; ---------------------------------------------------------------- lines
; Draw (lx0,ly0)-(lx1,ly1). All coordinates must be on screen.
; ldxv and ldyv must stay adjacent (ldd <ldxv in the patch routines).
; Lines are ORed in (pixels set, never cleared), which is why every
; frame starts by clearing. The ends are sorted so x always grows; then:
;   shallow (|dx| >= |dy|), going down or up: an unrolled loop that
;     builds a byte in A and writes it once per 8 pixels (generated
;     code, sd*/su* and their slot tables). Lines 48 pixels across or
;     more first write dx and dy into that code (sdpatch, supatch), so
;     it uses immediate operands; shorter ones use copies that read them
;     from the direct page, because patching wouldn't pay for itself.
;   steep (|dy| > |dx|): one row at a time, through v_stR / v_stL
;     (different code for the 6809 and the 6309).
;   vertical: vert.
; docs/TECHNICAL.md "Lines" has the details and the timings.
SHORTL	equ	48		; shallow lines shorter than this aren't patched
line	ldb	<lx1
	subb	<lx0
	bcc	@a5
	ldd	<lx0		; x1 < x0: swap the ends (lx0,ly0 <-> lx1,ly1)
	ldx	<lx1
	stx	<lx0
	std	<lx1
	ldb	<lx1
	subb	<lx0
@a5	stb	<ldxv		; dx (>= 0)
	lda	<ly1
	suba	<ly0
	bcs	@up		; going up the screen
	sta	<ldyv		; dy (>= 0)
	cmpa	<ldxv
	bhi	@sR		; steep, going down-right
	cmpb	#SHORTL
	bhs	@ld
	ldu	#sDslots	; shallow down, short: unpatched copy
	jmp	shcom
@ld	jsr	sdpatch		; shallow down, long: write dx, dy into the code
	ldu	#sdslots
	jmp	shcom
@up	nega
	sta	<ldyv		; |dy|
	cmpa	<ldxv
	bhi	@sL		; steep, going up-right = down-left from the other end
	cmpb	#SHORTL
	bhs	@lu
	ldu	#sUslots	; shallow up, short
	jmp	shcom
@lu	jsr	supatch		; shallow up, long
	ldu	#suslots
	jmp	shcom
@sR	tst	<ldxv
	beq	@v0		; dx = 0: vertical
	jmp	[v_stR]
@sL	tst	<ldxv
	beq	@v1
	jmp	[v_stL]
@v0	lda	<ly0		; vertical, drawn from the top end
	ldb	<lx0
	bra	vert
@v1	lda	<ly1
	ldb	<lx1
	bra	vert

; vertical line: A = top y, B = x, <ldyv+1 rows
; vl_* (generated) is 192 copies of "set the bit at X, X += 32", 9 bytes
; each, ending at vl_end. Jumping in (rows x 9) bytes before vl_end runs
; exactly that many rows: no loop, no counter.
vert	pshs	b
	tfr	a,b
	ldx	#rowtab
	abx
	abx
	ldx	,x		; start of the top row
	ldb	,s
	lsrb
	lsrb
	lsrb
	abx			; + x / 8: the byte
	puls	b
	andb	#7
	ldu	#bittab
	lda	b,u		; x mod 8 -> bit mask ($80 is the leftmost pixel)
	sta	<vmask
; enter here with X and vmask already set
vertn	ldb	<ldyv
	incb
	lda	#9
	mul
	pshs	d
	ldd	#vl_end
	subd	,s++
	tfr	d,u
	jmp	,u

; X = address of (B=x, A=y)
addr	pshs	b
	tfr	a,b
	ldx	#rowtab
	abx
	abx
	ldx	,x
	puls	b
	lsrb
	lsrb
	lsrb
	abx
	rts

; shallow line common setup, U = slot table of the direction
; A slot table has an entry per bit position (0-7) of a byte: the code
; that plots that pixel. Drawing starts at the slot of x0's bit with the
; byte at X loaded into A; the slot after the last pixel gets "JMP
; lexit" written over its first 3 bytes (only once the line is in its
; last byte: lcnt counts the byte boundaries still to cross), so there's
; no per-pixel counter. lexit writes the last byte and puts the 3
; bytes back (kept in porig, at pptr).
shcom	ldx	#rowtab
	ldb	<ly0
	abx
	abx
	ldx	,x
	ldb	<lx0
	lsrb
	lsrb
	lsrb
	abx			; X = first byte of the line
	lda	<lx1
	lsra
	lsra
	lsra
	ldb	<lx0
	lsrb
	lsrb
	lsrb
	stb	<lcnt
	suba	<lcnt
	sta	<lcnt		; bytes from the first to the last
	ldb	<lx1
	andb	#7
	incb			; the slot after the last pixel ...
	lslb
	ldy	b,u
	sty	<pptr		; ... is the one to patch
	ldd	,y
	std	<porig		; keep its first 3 bytes
	lda	2,y
	sta	<porig+2
	tst	<lcnt
	bne	@np		; not in the last byte yet: the slot code
	lda	#$7E		; patches it when it gets there
	sta	,y		; JMP ...
	ldd	#lexit
	std	1,y		; ... lexit
@np	ldb	<lx0
	andb	#7
	lslb
	ldu	b,u		; slot of the first pixel
	ldb	<ldxv
	lsrb			; Bresenham error starts at dx / 2
	lda	,x		; the byte as it is (lines are ORed in)
	jmp	,u

; exit from a shallow line: store last byte, undo the patch
lexit	sta	,x
	ldu	<pptr
	ldd	<porig
	std	,u
	lda	<porig+2
	sta	2,u
	rts

; steep lines, 6809: from (x0,y0) down-right / from (x1,y1) down-left
; Always drawn downwards. The generated slots (one per bit position)
; each do "LDA ,X / ORA #bit / STA ,X", step 32 bytes down, and take dx
; from the error in B; when it goes below zero they move one pixel
; across, i.e. on to the next slot. Y counts the rows.
stR09	lda	<ly0
	ldb	<lx0
	ldu	#tRslots
	bra	stc09
stL09	lda	<ly1
	ldb	<lx1
	ldu	#tLslots
stc09	pshs	b
	jsr	addr
	puls	b
	andb	#7
	lslb
	ldu	b,u
	clra
	ldb	<ldyv
	addd	#1
	tfr	d,y
	ldb	<ldyv
	lsrb
	jmp	,u

; steep lines, 6309: the same, but each slot sets the bit with OIM (one
; instruction instead of LDA/ORA/STA) and W counts the rows (DECW).
stR309	lda	<ly0
	ldb	<lx0
	ldu	#qRslots
	bra	stc309
stL309	lda	<ly1
	ldb	<lx1
	ldu	#qLslots
stc309	pshs	b
	jsr	addr
	puls	b
	andb	#7
	lslb
	ldu	b,u
	clra
	ldb	<ldyv
	addd	#1
	tfr	d,w		; W = rows to draw
	ldb	<ldyv
	lsrb			; error starts at dy / 2
	jmp	,u

; full-height corner line at x = B: rows 10-182, the maze's 3D area
vfull	lda	#172		; rows 10-182: the maze's 3D area inside the fence
	sta	<ldyv
	lda	#10
	jmp	vert

; the five modes and the maze and objects code
	include	"modes.asm"

; The code must end below $5FF0: the frame buffer window starts at
; $6000, and a band clear can write a few bytes below a band (the 16
; bytes from $5FF0 are kept free as a guard).
ENDCODE	equ	*
	ifgt	ENDCODE-$5FF0
	error	"code overlaps the frame buffer window"
	endc

; ------------------------------------------------------- help pages
; Loaded at HELPLD (free BASIC RAM at load time) and copied at start-up
; to HELPRUN, the 2K above the grid pose tables in block $34; there is
; no room for them below the screen window.
HELPLD	equ	$6000
HELPRUN	equ	$B800
HOFS	equ	HELPRUN-HELPLD	; where things loaded at HELPLD are at run time
	org	HELPLD
; help pages (H or ENTER in each demo): row, text, 0 ... $FF
; 32 characters a row at most; row 23 is the footer
; Each entry is: text row (0-23), the text, a 0 byte. $FF ends a page.
; m4 (modes.asm) prints them; hpages lists the three pages.
hp1
	fcb	0
	fcc	"LINE TEST - KEYS"
	fcb	0
	fcb	2
	fcc	"DRAWS 32 LINES OF EACH KIND,"
	fcb	0
	fcb	3
	fcc	"64 TIMES OVER, AND SHOWS THE"
	fcb	0
	fcb	4
	fcc	"CYCLES PER PIXEL. THEN TIMES"
	fcb	0
	fcb	5
	fcc	"256 SCREEN CLEARS."
	fcb	0
	fcb	7
	fcc	"SPACE  RUN THE TEST AGAIN"
	fcb	0
	fcb	8
	fcc	"R      RASTER BARS IN THE BORDER"
	fcb	0
	fcb	9
	fcc	"C      LINE COLOUR"
	fcb	0
	fcb	10
	fcc	"1 2 3  ANOTHER DEMO"
	fcb	0
	fcb	11
	fcc	"BREAK  MAIN MENU"
	fcb	0
	fcb	23
	fcc	"PRESS ANY KEY TO GO BACK"
	fcb	0
	fcb	$FF
hp2
	fcb	0
	fcc	"OBJECTS - KEYS"
	fcb	0
	fcb	2
	fcc	"O      NEXT OBJECT"
	fcb	0
	fcb	3
	fcc	"ARROWS TURN IT: LEFT/RIGHT SPIN,"
	fcb	0
	fcb	4
	fcc	"       UP/DOWN TIP. STOPS THE"
	fcb	0
	fcb	5
	fcc	"       AUTOMATIC SPIN"
	fcb	0
	fcb	6
	fcc	"A      AUTOMATIC SPIN ON/OFF"
	fcb	0
	fcb	7
	fcc	"W      WIREFRAME / HIDDEN LINES"
	fcb	0
	fcb	8
	fcc	"E      ERASE THE WHOLE AREA OR"
	fcb	0
	fcb	9
	fcc	"       ONLY THE ROWS LAST DRAWN"
	fcb	0
	fcb	10
	fcc	"Z      ZOOM: 3 SIZES"
	fcb	0
	fcb	11
	fcc	"B      3 OR 2 BUFFERS"
	fcb	0
	fcb	12
	fcc	"F      FRAME RATE: FREE, 60, 30,"
	fcb	0
	fcb	13
	fcc	"       20 OR 15 FRAMES A SECOND"
	fcb	0
	fcb	14
	fcc	"T      TIME 64 FRAMES: CYCLES"
	fcb	0
	fcb	15
	fcc	"       PER FRAME, ABOVE THE KEYS"
	fcb	0
	fcb	16
	fcc	"P      TIME EACH STAGE: CLEAR,"
	fcb	0
	fcb	17
	fcc	"       LINES, REST (4 X 256)"
	fcb	0
	fcb	18
	fcc	"R      RASTER BARS IN THE BORDER"
	fcb	0
	fcb	19
	fcc	"C      LINE COLOUR"
	fcb	0
	fcb	20
	fcc	"1 2 3  ANOTHER DEMO"
	fcb	0
	fcb	21
	fcc	"BREAK  MAIN MENU"
	fcb	0
	fcb	23
	fcc	"PRESS ANY KEY TO GO BACK"
	fcb	0
	fcb	$FF
hp3
	fcb	0
	fcc	"MAZE - KEYS"
	fcb	0
	fcb	2
	fcc	"ARROWS SMOOTH: WALK AND TURN"
	fcb	0
	fcb	3
	fcc	"       GRID: STEP ONE CELL OR"
	fcb	0
	fcb	4
	fcc	"       TURN 90 DEGREES"
	fcb	0
	fcb	5
	fcc	"G      SMOOTH OR GRID STEPS"
	fcb	0
	fcb	6
	fcc	"V      VIEW DEPTH: 7, 5, 4 OR 3"
	fcb	0
	fcb	7
	fcc	"       CELLS (V7 ON LAST LINE)"
	fcb	0
	fcb	8
	fcc	"B      3 OR 2 BUFFERS"
	fcb	0
	fcb	9
	fcc	"F      FRAME RATE: FREE, 60, 30,"
	fcb	0
	fcb	10
	fcc	"       20 OR 15 FRAMES A SECOND"
	fcb	0
	fcb	11
	fcc	"T      TIME 64 FRAMES: CYCLES"
	fcb	0
	fcb	12
	fcc	"       PER FRAME ON LAST LINE"
	fcb	0
	fcb	13
	fcc	"P      TIME EACH STAGE: CLEAR,"
	fcb	0
	fcb	14
	fcc	"       LINES, REST (4 X 256)"
	fcb	0
	fcb	15
	fcc	"R      RASTER BARS IN THE BORDER"
	fcb	0
	fcb	16
	fcc	"C      LINE COLOUR"
	fcb	0
	fcb	17
	fcc	"1 2 3  ANOTHER DEMO"
	fcb	0
	fcb	18
	fcc	"BREAK  MAIN MENU"
	fcb	0
	fcb	23
	fcc	"PRESS ANY KEY TO GO BACK"
	fcb	0
	fcb	$FF
; Menu and line-test texts: used rarely, so they live up here with the
; help pages (copied to HELPRUN at start-up) rather than below the screen
; window, where RAM is short. Code refers to them as label+HOFS, the
; address they are copied to.
t_ti	fcc	/VECTOR3D-DEMO /
	fcb	0
t_cp	fcc	/CPU:/
	fcb	0
t_nat	fcc	/, NATIVE MODE/
	fcb	0
t_o1	fcc	/1   LINE TEST/
	fcb	0
t_o2	fcc	/2   OBJECTS/
	fcb	0
t_o3	fcc	/3   MAZE/
	fcb	0
t_oc	fcc	/C   LINE COLOUR/
	fcb	0
t_ob	fcc	/R   RASTER BARS/
	fcb	0
t_of	fcc	/F   FRAME RATE/
	fcb	0
t_okk	fcc	/IN A DEMO, H OR ENTER SHOWS HELP/
	fcb	0
t_ok	fcc	/BREAK GOES BACK TO THIS MENU/
	fcb	0
t_os	fcc	"3D VECTOR PROOF OF CONCEPT"
	fcb	0
t_m1	fcc	/LINE TEST, /
	fcb	0
t_m1h	fcc	/SET      TICKS  CYC.PX/
	fcb	0
t_m1c	fcc	/CLEAR 6144B /
	fcb	0
t_cyc	fcc	/ CYCLES/
	fcb	0
t_m1n	fcc	/64 PASSES X 32 LINES PER SET/
	fcb	0
t_m1n2	fcc	/CYC.PX INCLUDES PER-LINE SETUP/
	fcb	0
t_keys	fcc	/SPACE:RUN AGAIN, H:HELP/
	fcb	0
t_m1k	fcc	/BREAK:MENU/
	fcb	0
helpend	equ	*
	ifgt	helpend-HELPLD-$800
	error	"help pages don't fit in the 2K at HELPRUN"
	endc

; LOADM starts the program by itself: the last segment puts a jump in
; the hook BASIC calls when it is about to print OK (as in adventure-demo)
PRHOOK	equ	$0167
	org	PRHOOK
	jmp	start

	end	start

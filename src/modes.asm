; vector3d-demo - the three demo modes
; Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
; SPDX-License-Identifier: GPL-3.0-or-later
;
; Included by main.asm. Each mode is a routine (m0-m4) that runs its own
; loop and jumps back to mainlp when a key changes <mode>:
;   m0 menu, m1 line test, m2 objects, m3 maze, m4 help page.
; m2 and m3 follow the same frame pattern:
;   beginframe, clear, work out and draw the picture, text if needed,
;   endframe, scankeys, globkeys, the mode's own keys.
; The objects' maths (rotation, back faces, edges) follows m2; the
; maze's camera, grid mode, pose tables and portal renderer follow m3.

; screen address of text cell (column, row): a text row is 8 pixel rows
; of 32 bytes, so row r starts r * 256 bytes into the buffer
TXT	macro
	ldx	#BUF+(\2)*256+(\1)
	endm

; enter double-buffered drawing: clear all three buffers, show buffer 0
; Every mode starts here. It also ends any T or P run (a result belongs
; to the mode it was taken in), resets the FPS count and the fixed-rate
; timing, and asks for the text to be drawn into every buffer (txtd).
enterdb
	jsr	unpatch		; B (buffers) or a restart during a profile ends it
	clr	<prof
	clr	<pdone		; a result belongs to the mode it was taken in
	clr	<bench
	ldd	#0
	std	<fcyc
	std	<fcyc+2
@w	tst	<pend		; let a queued frame go up first
	bpl	@w
	lda	#BLKA+2		; clear blocks $32, $31, $30
@c	sta	$FFA3
	pshs	a
	jsr	clearall
	puls	a
	deca
	cmpa	#BLKA
	bhs	@c
	ldd	#$C000		; show buffer 0 (block $30) ...
	sta	$FF9D
	stb	$FF9E
	clr	<shown
	lda	#1
	sta	<back		; ... and draw into buffer 1 first
	ldd	#$FF00		; band erase: nothing drawn in any buffer yet
	std	<bbox		; ($FF = no rows; see boxclr / clearband)
	std	<bbox+2
	std	<bbox+4
	clr	<frames
	ldd	<tick
	std	<ftick
	std	<mtick		; motion time starts now
	clr	<fps10
	clr	<fps10+1
	clr	<fpsd
	clr	<dird
	lda	<nbuf
	sta	<txtd
	jmp	ratereset

; =========================================================== menu

; The menu is drawn once, straight into buffer 0 (on show), then waits
; for keys. globkeys does all the work: 1, 2, 3 choose a demo.
m0	jsr	enterdb
	lda	#BLKA
	sta	$FFA3
	TXT	0,1
	ldy	#t_ti+HOFS
	jsr	prt
	ldy	#verstr
	jsr	prt
	TXT	0,2
	ldy	#t_os+HOFS
	jsr	prt
	TXT	0,4
	ldy	#t_cp+HOFS
	jsr	prt
	ldy	#cpun
	tst	<cpu
	beq	@c
	ldy	#cpuh
@c	jsr	prt
	tst	<cpu
	beq	@m
	ldy	#t_nat+HOFS
	jsr	prt
@m	TXT	4,8
	ldy	#t_o1+HOFS
	jsr	prt
	TXT	4,10
	ldy	#t_o2+HOFS
	jsr	prt
	TXT	4,12
	ldy	#t_o3+HOFS
	jsr	prt
	TXT	4,16
	ldy	#t_oc+HOFS
	jsr	prt
	TXT	4,17
	ldy	#t_ob+HOFS
	jsr	prt
	TXT	4,18
	ldy	#t_of+HOFS
	jsr	prt
	TXT	0,20
	ldy	#t_okk+HOFS
	jsr	prt
	TXT	0,21
	ldy	#t_ok+HOFS
	jsr	prt
@wait	jsr	scankeys
	jsr	globkeys
	lbne	mainlp
	bra	@wait

; =========================================================== mode 1
; Line benchmark. Single buffer (buffer 0 shown and drawn).
; benchtab (generated) lists the line sets: shallow, steep, 45 degrees,
; vertical, short. Each set is 32 lines (x0,y0,x1,y1 per line, $FF at the
; end) and is drawn REP times; the fields it took go in res. Then 256
; whole-screen clears are timed. The results are only drawn at the end,
; so text costs nothing during the timing.
REP	equ	64		; passes per line set

m1	jsr	enterdb
	lda	#BLKA
	sta	$FFA3
; run each set, keep the tick counts
	ldx	#benchtab
	stx	<tmp2
	ldu	#res
	stu	<mvd
@set	ldd	<tick		; start of this set
	std	<ftick
	lda	#REP
	sta	<ti		; passes left
@rep	ldy	[tmp2]
@ln	lda	,y
	cmpa	#$FF
	beq	@nr
	ldd	,y++
	std	<lx0
	ldd	,y++
	std	<lx1
	pshs	y
	jsr	line
	puls	y
	bra	@ln
@nr	dec	<ti
	bne	@rep
	ldd	<tick
	subd	<ftick
	std	[mvd]		; fields for REP passes of this set
	ldd	<mvd
	addd	#2
	std	<mvd
	ldx	<tmp2
	leax	6,x		; next set (6 bytes: lines, name, pixel count)
	stx	<tmp2
	cmpx	#benchtab+6*NBENCH
	bne	@set
; full clear timing: 256 clears, cycles per clear = ticks*29868/256
	ldd	<tick
	std	<ftick
	clr	<ti
@cl	jsr	clearall
	dec	<ti
	bne	@cl
	ldd	<tick
	subd	<ftick
	std	<tmp
	std	<clrt
	lda	#1
	sta	<m1done
	bra	m1res

; back from the help page: show the last results again, don't re-run
m1show	jsr	enterdb
	lda	#BLKA
	sta	$FFA3
	ldd	<clrt
	std	<tmp
m1res
; results: name, ticks, cycles per pixel*10 = ticks*4667/pixels
	jsr	clearall
	TXT	0,0
	ldy	#t_m1+HOFS		; "LINE TEST, CPU:6809"
	jsr	prt
	jsr	pcpu
	TXT	0,2
	ldy	#t_m1h+HOFS
	jsr	prt
	ldx	#benchtab
	stx	<tmp2
	ldu	#res
	stu	<mvd
	lda	#3
	sta	<tj
@pr	lda	<tj
	clrb
	addd	#BUF
	tfr	d,x
	ldu	<tmp2
	ldy	2,u
	jsr	prt
	ldd	[mvd]
	jsr	pnum
	lda	#' '
	jsr	pchr
	ldd	[mvd]
	std	<ma
	ldd	#4667		; 29868 cycles a field x 10 / 64 passes
	std	<mb
	jsr	umul16		; / pixels in the set: cycles per pixel x 10
	ldu	<tmp2
	ldd	[4,u]
	std	<md
	jsr	udiv
	ldd	<mr+2
	jsr	pdec1
	inc	<tj
	ldd	<mvd
	addd	#2
	std	<mvd
	ldx	<tmp2
	leax	6,x
	stx	<tmp2
	cmpx	#benchtab+6*NBENCH
	bne	@pr
	ldd	<tmp		; fields for 256 clears
	std	<ma
	ldd	#29868
	std	<mb
	jsr	umul16		; x 29868 / 256 = cycles per clear: mr's middle
	TXT	0,9		; 2 bytes are the product >> 8
	ldy	#t_m1c+HOFS
	jsr	prt
	ldd	<mr+1
	jsr	pnum
	ldy	#t_cyc+HOFS
	jsr	prt
	TXT	0,11
	ldy	#t_m1n+HOFS
	jsr	prt
	TXT	0,12
	ldy	#t_m1n2+HOFS
	jsr	prt
	TXT	0,22
	ldy	#t_keys+HOFS
	jsr	prt
	TXT	0,23
	ldy	#t_m1k+HOFS
	jsr	prt
@wait	jsr	scankeys
	jsr	globkeys
	lbne	mainlp
	lda	<press+7
	bita	#$08		; SPACE
	lbne	m1
	bra	@wait

; =========================================================== mode 2
t_obj	fcc	/OBJ:/
	fcb	0
t_m2a	fcc	/ERASE:/
	fcb	0
t_full	fcc	/FULL/
	fcb	0
t_band	fcc	/BAND/
	fcb	0
t_hid	fcc	/, WIRE:/
	fcb	0
t_on	fcc	/ON/
	fcb	0
t_off	fcc	/OFF/
	fcb	0
t_spn	fcc	/, SPIN:/
	fcb	0
t_auto	fcc	/AUTO/
	fcb	0
t_hand	fcc	/MAN/
	fcb	0
t_zoom	fcc	/, ZOOM:/
	fcb	0
t_m2k	fcc	/ARROWS:TURN, A:SPIN, Z:ZOOM/
	fcb	0
t_m2l	fcc	/O:OBJ, H:HELP, BREAK:MENU/
	fcb	0

; Objects. Per frame: clear (the whole box, or only the rows drawn in
; this buffer last time), turn (spin or arrows, by dt fields of time),
; build the matrix and the product table, run the object's compiled vertex code to get the
; screen positions, find which faces face us, draw the edges, and keep
; the rows used for the next band erase of this buffer.
; bar calls mark the stages for the raster bars (key R): blue clear,
; red maths, green lines, white text.
m2	jsr	enterdb
	jsr	zsetup		; this zoom's box, fenced in all three buffers
	jsr	setobj
@lp	jsr	beginframe
	lda	#$09
	jsr	bar
	tst	<erase
	bne	@band
	lda	<bxtop	; full: the whole box
	ldb	<bxbot
	jsr	boxclr
	bra	@er
@band	ldb	<back
	lslb
	ldx	#bbox		; rows drawn into this buffer last time
	abx
	lda	,x
	ldb	1,x
	jsr	boxclr		; the rows drawn last time, inside the box
@er	lda	#$24
	jsr	bar
	tst	<spin
	beq	@hand
	lda	<dt		; spinning by itself: 2 and 1 steps a
	adda	<angb	; field, whatever the frame rate
	sta	<angb
	lda	<dt
	lsla
	adda	<anga
	sta	<anga
@hand	jsr	steer		; arrows (stop the spin)
	jsr	buildmat	; rotation matrix from the angles
	jsr	buildp		; matrix x the object's values (this zoom)
	ldu	#ptab+72	; registers the compiled vertex code expects:
	ldx	#recip8+128	; U = products, X = reciprocal table (signed
	ldy	#scr		; index), Y = where the screen x,y pairs go
	jsr	[oxf]
	lda	#$12
	jsr	bar
	jsr	vbox		; rows used, for the next band erase
	tst	<hidden
	beq	@nv
	jsr	faces		; which faces face us
@nv	jsr	edges
	ldb	<back
	lslb
	ldx	#bbox
	abx
	ldd	<ymin		; this buffer now has rows ymin-ymax drawn
	std	,x
	lda	#$3F
	jsr	bar
	tst	<bench		; no text during a timing run
	lbne	@nt
	tst	<txtd		; text only when it has changed
	bne	@tx
	jsr	fpsonly		; or just the FPS figure
	lbra	@nt
@tx	dec	<txtd
	jsr	cleartext
	ldx	#BUF
	ldy	#t_obj		; "OBJ:CUBE, BUF:3, FPS:58.1"
	jsr	prt
	ldy	<tmp2		; object name, padded with spaces
@n	lda	,y+
	beq	@n2
	cmpa	#' '
	beq	@n2
	jsr	pchr
	bra	@n
@n2	ldy	#t_sep
	jsr	prt
	jsr	status
	jsr	pfpsl
	TXT	0,1
	ldy	#t_m2a
	jsr	prt
	ldy	#t_full
	tst	<erase
	beq	@e1
	ldy	#t_band
@e1	jsr	prt
	ldy	#t_hid
	jsr	prt
	ldy	#t_on		; WIRE ON when hidden lines are not removed
	tst	<hidden
	beq	@h1
	ldy	#t_off
@h1	jsr	prt
	ldy	#t_spn
	jsr	prt
	ldy	#t_hand
	tst	<spin
	beq	@s1
	ldy	#t_auto
@s1	jsr	prt
	TXT	0,2		; "CPU:6809, ZOOM:1, RATE:FREE"
	jsr	pcpu
	ldy	#t_zoom
	jsr	prt
	lda	<zoom
	adda	#'1'
	jsr	pchr
	ldy	#t_sep
	jsr	prt
	jsr	prate
	jsr	timeline
	TXT	0,22
	ldy	#t_m2k
	jsr	prt
	TXT	0,23
	ldy	#t_m2l
	jsr	prt
@nt	jsr	endframe
	jsr	scankeys
	jsr	globkeys
	lbne	mainlp
	lda	<press+7
	bita	#$02		; 'O': next object
	beq	@k1
	lda	<objn
	inca
	cmpa	#NOBJ
	blo	@k0
	clra
@k0	sta	<objn
	jsr	setobj
	lda	<nbuf
	sta	<txtd
@k1	lda	<press+5
	bita	#$01		; 'E'
	beq	@k2
	com	<erase
	lda	<nbuf
	sta	<txtd
@k2	lda	<press+7
	bita	#$04		; 'W': wireframe or hidden lines removed
	beq	@k3
	lda	<hidden		; 0 <-> 1 (COM would turn 1 into $FE, still on)
	eora	#1
	sta	<hidden
	lda	<nbuf
	sta	<txtd
@k3	lda	<press+2
	bita	#$08		; 'Z': zoom level; the mode starts again with
	beq	@k7		; that zoom's box
	lda	<zoom
	inca
	cmpa	#NZOOM
	blo	@z
	clra
@z	sta	<zoom
	jmp	m2
@k7	jsr	keyT
	beq	@k6
	jsr	starttime
@k6	jsr	keyP
	beq	@k4
	jsr	startprof
@k4	lda	<press+1
	bita	#$01		; 'A'
	beq	@k5
	com	<spin
	lda	<nbuf
	sta	<txtd
@k5	jsr	keyB
	lbne	m2
	jmp	@lp

; arrows turn the object; steering stops the automatic spin
; Uses keys[] (held), not press[], so a held arrow keeps turning.
; B counts arrows down; if any, the spin stops.
; STEP is per field: this frame's step is STEP * dt (kept in <tt).
STEP	equ	3
steer	lda	#STEP
	ldb	<dt
	mul
	stb	<tt
	clrb
	lda	<keys+5
	bita	#$08		; LEFT
	beq	@r
	lda	<anga
	suba	<tt
	sta	<anga
	incb
@r	lda	<keys+6
	bita	#$08		; RIGHT
	beq	@u
	lda	<anga
	adda	<tt
	sta	<anga
	incb
@u	lda	<keys+3
	bita	#$08		; UP
	beq	@d
	lda	<angb
	suba	<tt
	sta	<angb
	incb
@d	lda	<keys+4
	bita	#$08		; DOWN
	beq	@x
	lda	<angb
	adda	<tt
	sta	<angb
	incb
@x	tstb
	beq	@n
	tst	<spin
	beq	@n
	clr	<spin
	lda	<nbuf
	sta	<txtd
@n	rts

; rows used by this frame's object: min and max of the vertices' y
; scr holds x,y pairs, so the y values are every second byte from scr+1.
; Edges are straight lines between vertices, so the vertices' rows
; bound every pixel drawn.
vbox	ldx	#scr+1
	lda	#$FF
	clrb
	pshs	d
	lda	<onvert
@l	ldb	,x++
	cmpb	,s
	bhs	@a
	stb	,s
@a	cmpb	1,s
	bls	@b
	stb	1,s
@b	deca
	bne	@l
	puls	d
	std	<ymin
	rts

; pointers for the current object, from objtab (generated):
; +0 value tables (one per zoom, onval bytes each), +2 compiled vertex
; code, +4 edges, +6 faces, +8 counts (values, faces, vertices),
; +12 the name, padded with spaces, ending with a 0 byte
setobj	ldx	#objtab
	ldb	<objn
	lslb
	ldx	b,x
	ldd	,x
	std	<ovals
	ldd	2,x
	std	<oxf
	lda	<zoom		; this zoom's value table
	ldb	8,x
	mul
	addd	<ovals
	std	<ovals
	ldd	4,x
	std	<oedg
	ldd	6,x
	std	<ofac
	lda	8,x
	sta	<onval
	lda	9,x
	sta	<onfac
	lda	10,x
	sta	<onvert
	leax	12,x
	stx	<tmp2
	rts

; rotation matrix Rx(b)*Ry(a), signed 1.7 entries
; Turn about the upright axis by anga, then tip by angb:
;   [ ca      0    sa    ]
;   [ sb*sa   cb  -sb*ca ]
;   [-cb*sa   sb   cb*ca ]
; Products of two 1.7 values are 2.14; ASLB/ROLA and taking A gives 1.7.
buildmat
	lda	<anga
	jsr	sincos
	lda	<sn
	sta	<sa
	lda	<cs
	sta	<ca
	lda	<angb
	jsr	sincos
	lda	<sn
	sta	<sb
	lda	<cs
	sta	<cb
	lda	<ca
	sta	<mat
	clr	<mat+1
	lda	<sa
	sta	<mat+2
	lda	<sb
	ldb	<sa
	jsr	smul8
	aslb
	rola
	sta	<mat+3
	lda	<cb
	sta	<mat+4
	lda	<sb
	ldb	<ca
	jsr	smul8
	aslb
	rola
	nega
	sta	<mat+5
	lda	<cb
	ldb	<sa
	jsr	smul8
	aslb
	rola
	nega
	sta	<mat+6
	lda	<sb
	sta	<mat+7
	lda	<cb
	ldb	<ca
	jsr	smul8
	aslb
	rola
	sta	<mat+8
	rts

; product table: ptab[m*8+v] = mat[m] * vals[v]
; This is the only multiplying the objects do per frame: 9 x (number of
; distinct coordinate values), e.g. 18 for the cube. The compiled vertex
; code then turns every vertex with additions from this table only.
; Rows are 16 bytes apart (up to 8 values of 2 bytes).
buildp	ldy	#ptab
	ldx	#mat
@m	lda	,x+
	sta	<rr
	pshs	x,y
	ldx	<ovals
	lda	<onval
	sta	<dcnt
@v	lda	<rr
	ldb	,x+
	jsr	smul8
	std	,y++
	dec	<dcnt
	bne	@v
	puls	x,y
	leay	16,y
	cmpx	#mat+9
	bne	@m
	rts

; back-face test per face: visible if screen cross product > 0
; Each face lists three of its corners in order (offsets into scr). The
; z part of the cross product of two edges on screen says which way the
; face winds: one way = facing us. Edges are halved first so the
; products fit smul8's 8-bit inputs. vis[face] = 1 if visible.
faces	ldy	<ofac
	ldu	#vis
	lda	<onfac
	sta	<dcnt
@f	ldx	#scr
	ldb	,y
	abx
	ldd	,x
	std	<pax
	ldx	#scr
	ldb	1,y
	abx
	ldd	,x
	std	<pbx
	ldx	#scr
	ldb	2,y
	abx
	ldd	,x
	std	<ptx
	clra
	ldb	<pbx
	subb	<pax
	sbca	#0
	asra
	rorb
	stb	<tt		; e1x/2
	clra
	ldb	<pbx+1
	subb	<pax+1
	sbca	#0
	asra
	rorb
	stb	<rr		; e1y/2
	clra
	ldb	<ptx
	subb	<pax
	sbca	#0
	asra
	rorb
	stb	<ti		; e2x/2
	clra
	ldb	<ptx+1
	subb	<pax+1
	sbca	#0
	asra
	rorb
	stb	<tj		; e2y/2
	lda	<tt
	ldb	<tj
	jsr	smul8
	std	<tmp
	lda	<rr
	ldb	<ti
	jsr	smul8
	std	<mvd
	ldd	<tmp
	subd	<mvd		; e1x*e2y - e1y*e2x
	bgt	@vis
	clr	,u+
	bra	@nx
@vis	lda	#1
	sta	,u+
@nx	leay	3,y
	dec	<dcnt
	bne	@f
	rts

; draw the object's edges (all, or only those next to a visible face)
; Each edge: two vertex offsets into scr, then its two faces. With hidden
; lines removed, an edge is drawn if either face is visible (exact for
; convex objects like these). $FF ends the list.
edges	ldy	<oedg
@e	lda	,y
	cmpa	#$FF
	beq	@x
	tst	<hidden
	beq	@d
	ldx	#vis
	ldb	2,y
	lda	b,x
	ldb	3,y
	ora	b,x
	beq	@s
@d	ldx	#scr
	ldb	,y
	abx
	ldd	,x
	std	<lx0
	ldx	#scr
	ldb	1,y
	abx
	ldd	,x
	std	<lx1
	pshs	y
	jsr	line
	puls	y
@s	leay	4,y
	bra	@e
@x	rts

; =========================================================== mode 3

; ---------------------------------------------------------- grid steps
; In grid mode the camera stands in a cell centre facing along an axis.
; UP / DOWN step one cell forward / back in GSTEPS sub-steps, LEFT / RIGHT
; turn 90 degrees in GTSTEPS sub-steps, each sub-step GFLD fields of time
; (a step 8 fields, 0.13 s; a turn 16 fields, 0.27 s). Yaw 0 faces +z,
; 64 +x, 128 -z, 192 -x. Turns take twice as many sub-steps as steps: a turn moves nearly
; every line on the screen, and in 4 steps of 22.5 degrees consecutive
; pictures differ so much that the eye (and a camera, and an LCD) sees
; two at once, like lines left behind. 8 steps of 11.25 degrees look
; like movement. Every angle a turn passes through has a pose table.
GSTEPS	equ	4
GTSTEPS	equ	8
GFLD	equ	2		; fields of time per sub-step
GMOVE	equ	64*16/GSTEPS	; per sub-step, 12.4 units
GTURN	equ	64/GTSTEPS
gfwd	fcb	0,1,1,0,0,-1,-1,0	; facing -> (di, dj)

; snap to the centre of the camera's cell and the nearest axis
gsnap	ldd	<pxf
	jsr	gcen
	std	<pxf
	ldd	<pzf
	jsr	gcen
	std	<pzf
	lda	<yaw
	adda	#32
	anda	#$C0
	sta	<yaw
	clr	<ganim
	clr	<gacc
	rts
; D (12.4) -> centre of its 64-unit cell: (D & ~$3FF) + 32*16
gcen	anda	#$FC
	clrb
	addd	#32*16
	rts

; grid mode movement, once a frame. A step or turn is made of sub-steps
; (GSTEPS for a step, GTSTEPS for a turn), each landing on a pose that
; has a pose table, and each taking GFLD fields of time: a step always
; takes GSTEPS*GFLD fields and a turn GTSTEPS*GFLD, whatever the frame
; rate. gacc collects this frame's fields (dt); every GFLD of them makes
; one sub-step, so a frame may make 0, 1 or more. When a step or turn
; ends and an arrow is still held, the next one starts at once from the
; time left over; with no arrow held the left-over time is dropped.
; Starting: from the arrow held (a step only if the cell it leads to is
; open) set the per-sub-step change of x, z and yaw (gdx, gdz, gdy).
gridcam	lda	<gacc
	adda	<dt
	sta	<gacc
@lp	tst	<ganim
	bne	@go		; a step or turn is under way
	clr	<gdy
	ldd	#0
	std	<gdx
	std	<gdz
	lda	<keys+5
	bita	#$08		; LEFT
	beq	@r
	lda	#-GTURN
	bra	@t
@r	lda	<keys+6
	bita	#$08		; RIGHT
	beq	@f
	lda	#GTURN
@t	sta	<gdy
	lda	#GTSTEPS	; a turn is GTSTEPS sub-steps
	sta	<ganim
	bra	@go
@f	lda	<keys+3
	bita	#$08		; UP
	beq	@b
	clrb			; forward
	bra	@mv
@b	lda	<keys+4
	bita	#$08		; DOWN
	beq	@x
	ldb	#2		; back = the facing opposite
@mv	lda	<yaw
	lsra			; facing 0-3 in bits 7-6
	lsra
	lsra
	lsra
	lsra
	lsra
	pshs	b
	adda	,s+
	anda	#3
	lsla
	ldx	#gfwd
	leax	a,x
	lda	<ci		; the cell in that direction must be open
	adda	,x
	ldb	<cj
	addb	1,x
	pshs	x
	jsr	cellat
	puls	x
	tsta
	bne	@x
	ldb	,x		; di * GMOVE
	bsr	@m
	std	<gdx
	ldb	1,x
	bsr	@m
	std	<gdz
	lda	#GSTEPS		; a step is GSTEPS sub-steps
	sta	<ganim
@go	lda	<gacc		; time for a sub-step?
	cmpa	#GFLD
	blo	@w		; not yet: carry on next frame
	suba	#GFLD
	sta	<gacc
	ldd	<pxf
	addd	<gdx
	std	<pxf
	ldd	<pzf
	addd	<gdz
	std	<pzf
	lda	<yaw
	adda	<gdy
	sta	<yaw
	dec	<ganim
	lbra	@lp
@x	clr	<gacc		; standing still: no time saved up
@w	rts
@m	tstb			; B = -1, 0, 1 -> D = B * GMOVE
	beq	@z
	bmi	@n
	ldd	#GMOVE
	rts
@n	ldd	#-GMOVE
	rts
@z	clra
	rts

; direction records: ddi,ddj, ai,aj, bi,bj, ti,tj, axis(0=i,1=j), sign
; One per side of a cell (east, west, north, south):
;   ddi,ddj  the neighbouring cell across that side
;   ai,aj / bi,bj  the side's two lattice corners, relative to the cell
;   ti,tj  the cells next to each end, for the corner flags (dowall)
;   axis, sign  which way the side faces: visit draws a side only if
;               the camera is on the side it faces (i >= camera's i ...)
dirtab	fcb	1,0,1,0,1,1,0,1,0,1		; east  +x
	fcb	-1,0,0,0,0,1,0,1,0,-1	; west  -x
	fcb	0,1,0,1,1,1,1,0,1,1		; north +z
	fcb	0,-1,0,0,1,0,1,0,1,-1	; south -z
DIREND	equ	*

; Maze. Per frame: clear the 3D rows, set up the camera (campre), check
; for a grid pose (gclass), then draw everything visible by walking the
; portals from the camera's cell with the whole width as the window
; (visit, recursive). Then text if needed, and the keys and movement.
m3	jsr	enterdb
	lda	#8		; fence on rows 8 and 183
	ldb	#183
	jsr	fence
	clr	<ganim
	ldd	<pxf
	bne	@g
	ldd	#96*16		; start in cell (1,1), facing +z
	std	<pxf
	std	<pzf
	clr	<yaw
@g	tst	<gmode
	beq	@lp
	jsr	gsnap
@lp	jsr	beginframe
	lda	#$09
	jsr	bar
	lda	#10		; 3D view is rows 10-182 (the clear's spill lands
	ldb	#182		; in row 9, not the fence on row 8)
	jsr	clearband
	lda	#$24
	jsr	bar
	jsr	campre	; trig, camera cell, lattice origin and tables
	jsr	gclass		; a grid pose? then use the pose tables
	lda	<ci		; start in the camera's own cell ...
	sta	<vi
	lda	<cj
	sta	<vj
	clr	<wl		; ... seeing the whole width (columns 0-255) ...
	lda	#255
	sta	<wr
	clr	<dep		; ... at depth 0
	jsr	visit
	lda	#$3F
	jsr	bar
	tst	<bench		; no text during a timing run
	bne	@nt
	tst	<txtd
	bne	@tx
	jsr	dironly		; or just the compass ...
	jsr	fpsonly		; ... and the FPS figure
	bra	@nt
@tx	dec	<txtd
	clra
	ldb	#7
	jsr	clearband
	lda	#184
	ldb	#191
	jsr	clearband
	ldb	#183		; that clear zeroed the end of this fence row
	jsr	dotrow
	ldx	#BUF		; "BUF:3, FPS:31.4, DIR:NE", with "RATE:30, "
	jsr	status		; before FPS when the rate is fixed (there's no
	tst	<frate		; room for "RATE:FREE" as well as the compass)
	beq	@nr
	ldy	#t_sep
	jsr	prt
	jsr	prate
@nr	jsr	pfpsl
	leax	4,x		; pfpsl leaves X at the figure: step over it
	ldy	#t_sep
	jsr	prt
	jsr	pdir
	jsr	mzline
@nt	jsr	endframe
	jsr	scankeys
	jsr	globkeys
	lbne	mainlp
	jsr	keyT
	beq	@mp
	jsr	starttime
@mp	jsr	keyP
	beq	@mv
	jsr	startprof
@mv	jsr	keyB
	lbne	m3
	lda	<press+7
	bita	#$01		; 'G': smooth or grid steps
	beq	@ng
	tst	<ganim		; not in the middle of a step
	bne	@ng
	com	<gmode
	lda	<nbuf
	sta	<txtd
	tst	<gmode
	beq	@ng
	jsr	gsnap
@ng	lda	<press+6
	bita	#$04		; 'V': view depth 7, 5, 4, 3
	beq	@nv
	ldx	#@dt		; find the depth now in use ...
@d	lda	,x+
	cmpa	<maxd
	bne	@d
	lda	,x		; ... and take the next one
	sta	<maxd
	lda	<nbuf
	sta	<txtd
	bra	@nv
@dt	fcb	7,5,4,3,7
@nv	tst	<bench		; no moving during a timing run
	bne	@nm
	tst	<gmode
	bne	@gr
	jsr	movecam
	bra	@nm
@gr	jsr	gridcam
@nm	jmp	@lp

; per-frame camera set-up: trig, camera cell, lattice origin and tables
; The map is a 16 x 16 grid of 64-unit cells. Camera space has the
; camera at (0,0) looking along +Z. Because the camera only turns about
; the upright axis, every lattice point (cell corner) i,j cells away is
; at  origin + i*U + j*V  where U and V are one cell along each map axis,
; turned. tabC/tabS hold the multiples of 8*cos and 8*sin for -7..+8
; cells, so getpt can make any corner with four additions and no
; multiplication. X0, Z0 is the camera-space position of the corner of
; the camera's own cell. Positions are 12.4 fixed point (units x 16).
campre	lda	<yaw
	jsr	sincos
	ldd	<pxf
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	std	<camx		; whole units
	andb	#63
	stb	<ti		; fx: position inside the cell, 0-63
	ldd	<camx
	jsr	shr6		; / 64: the cell
	stb	<ci
	ldd	<pzf
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	std	<camz
	andb	#63
	stb	<tj		; fz
	ldd	<camz
	jsr	shr6
	stb	<cj
; X0 = (fz*S - fx*C)/8, Z0 = -(fx*S + fz*C)/8   (12.4 units)
	lda	<ti
	ldb	<cs
	jsr	smul8
	std	<tmp
	lda	<tj
	ldb	<sn
	jsr	smul8
	subd	<tmp
	asra
	rorb
	asra
	rorb
	asra
	rorb
	std	<X0
	lda	<ti
	ldb	<sn
	jsr	smul8
	std	<tmp
	lda	<tj
	ldb	<cs
	jsr	smul8
	addd	<tmp
	coma
	comb
	addd	#1
	asra
	rorb
	asra
	rorb
	asra
	rorb
	std	<Z0
; tabC[k] = (k-7)*8C, tabS[k] = (k-7)*8S
	ldb	<cs
	ldx	#tabC
	bsr	filltab
	ldb	<sn
	ldx	#tabS
; table at X of (k-7) * 8 * B for k = 0-15 (B signed 1.7, so 8 * B is
; one 64-unit cell in 12.4 units: 64 * 16 / 128 = 8)
filltab	sex
	aslb
	rola
	aslb
	rola
	aslb
	rola
	std	<tmp		; 8 * B
	lda	#16
	sta	<dcnt
	ldd	#0		; start at -7 * 8B
	subd	<tmp
	subd	<tmp
	subd	<tmp
	subd	<tmp
	subd	<tmp
	subd	<tmp
	subd	<tmp
@l	std	,x++
	addd	<tmp
	dec	<dcnt
	bne	@l
	rts

; D >> 6 (unsigned)
shr6	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	rts

; ------------------------------------------------- grid pose tables
; In grid mode the camera is only ever in one of a few poses relative
; to its cell: at the centre facing 0, 16, 32 or 48 (0-3 below), or 1-3
; quarters of a step along +z facing 0 (4-6), or at the centre facing
; 8, 24, 40 or 56 (7-10, the in-between angles of a turn); any other
; facing is one of these turned by 90, 180 or 270 degrees. For each, the
; program works out every lattice point it can ask for (16 x 16) with
; its own getpt and projx at start-up, and keeps
;   X, Z (camera space), screen x, RZ   (8 bytes)
; in RAM blocks $33-$35, mapped at $8000-$B7FF and $C000-$DFFF (gbase).
; Then in grid mode:
; - getpt looks the point up instead of working it out;
; - projx gives the stored answer when asked for exactly a stored X, Z
;   (the last two points looked up), and works it out otherwise (a
;   clipped end, say). Same inputs, same routine: the same pixels.
; Smooth mode doesn't use any of it: the calls are re-pointed (gpatch)
; only while a frame is in a table pose.
GTAB	equ	$8000
gcanon	fdb	(8*64+32)*16,(8*64+32)*16	; x, z (12.4); yaw below
	fcb	0
	fdb	(8*64+32)*16,(8*64+32)*16
	fcb	16
	fdb	(8*64+32)*16,(8*64+32)*16
	fcb	32
	fdb	(8*64+32)*16,(8*64+32)*16
	fcb	48
	fdb	(8*64+32)*16,(8*64+32)*16+256
	fcb	0
	fdb	(8*64+32)*16,(8*64+32)*16+512
	fcb	0
	fdb	(8*64+32)*16,(8*64+32)*16+768
	fcb	0
	fdb	(8*64+32)*16,(8*64+32)*16	; 7-10: centre, turned 8, 24, 40,
	fcb	8				; 56 (the in-between angles of
	fdb	(8*64+32)*16,(8*64+32)*16	; an 8-frame turn)
	fcb	24
	fdb	(8*64+32)*16,(8*64+32)*16
	fcb	40
	fdb	(8*64+32)*16,(8*64+32)*16
	fcb	56
NGPOSE	equ	11

; A = pose -> A = high byte of its table: poses 0-6 at $8000 + pose * $800
; (blocks $33-$34; $B800 up holds the help pages), 7-10 at $C000 +
; (pose - 7) * $800 (block $35)
gbase	cmpa	#7
	blo	@l
	suba	#7
	lsla
	lsla
	lsla
	adda	#$C0
	rts
@l	lsla
	lsla
	lsla
	adda	#GTAB/256
	rts
; build the tables (at start-up, after the CPU is known)
; For each of the 11 poses: put the camera there (gcanon), run campre,
; and store every one of the 16 x 16 lattice points with its projection.
; Built with the same getpc and projc the program uses for every frame,
; on this CPU, so the stored answers are exactly what they would compute.
; 8 bytes x 256 points = 2K per pose, where gbase says.
gbuild	clra
@p	pshs	a
	ldb	#5
	mul
	ldx	#gcanon
	abx
	ldd	,x
	std	<pxf
	ldd	2,x
	std	<pzf
	lda	4,x
	sta	<yaw
	jsr	campre
	lda	,s
	jsr	gbase		; table base
	clrb
	tfr	d,x
	clr	<gu
@u	clr	<gv
@v	pshs	x
	lda	<gu
	ldb	<gv
	jsr	getpc
	puls	x
	ldd	<ptx
	std	,x
	ldd	<ptz
	std	2,x
	std	<tmp
	ldd	<ptx
	pshs	x
	jsr	projc
	puls	x
	std	4,x
	ldd	<mb
	std	6,x
	leax	8,x
	inc	<gv
	lda	<gv
	cmpa	#16
	blo	@v
	inc	<gu
	lda	<gu
	cmpa	#16
	blo	@u
	puls	a
	inca
	cmpa	#NGPOSE
	blo	@p
	ldd	#0		; leave the maze to start from scratch
	std	<pxf
	std	<pzf
	clr	<yaw
	inc	<gready
	rts

; classify this frame's pose (after campre: ti, tj = fraction in cell)
; In a table pose only if: grid mode is on, the tables are built, x and
; z are whole units, and yaw is a multiple of 16; then the position in
; the cell must be the centre (turned poses 1-3) or the centre across
; and 1-3 quarter steps along (poses 4-6). If the pose changed since
; last frame, gpatch re-points the calls. gtab = 0 means "compute".
gclass	clr	<gpa		; no looked-up points yet
	clr	<gpa+1
	clr	<gpb
	clr	<gpb+1
	tst	<gmode
	lbeq	@off
	tst	<gready
	lbeq	@off
	lda	<pxf+1		; whole units only
	ora	<pzf+1
	anda	#$0F
	lbne	@off
	lda	<yaw
	bita	#7
	lbne	@off
	anda	#$38		; turned 8-56 past an axis: poses 1-3 for 16, 32,
	beq	@ax		; 48; poses 7-10 for 8, 24, 40, 56
	bita	#8
	beq	@ev
	lsra
	lsra
	lsra
	lsra
	adda	#7
	bra	@cc
@ev	lsra
	lsra
	lsra
	lsra
@cc	ldb	<ti
	cmpb	#32
	lbne	@off
	ldb	<tj
	cmpb	#32
	lbne	@off
	bra	@ok
@ax	lda	<yaw		; on an axis: pose 0, or 4-6 part way along a step
	lsla
	rola
	rola
	anda	#3		; facing
	ldx	#@al
	ldb	a,x		; which fraction is along, which across
	beq	@z
	ldb	<tj		; facing x: across = z, along = x
	cmpb	#32
	lbne	@off
	ldb	<ti
	bra	@k
@z	ldb	<ti		; facing z: across = x, along = z
	cmpb	#32
	lbne	@off
	ldb	<tj
@k	bitb	#15
	lbne	@off
	cmpa	#2		; facing -z or -x: along runs the other way
	blo	@f
	negb
	addb	#64
@f	subb	#32		; quarters past the centre, 0-3
	andb	#63
	lsrb
	lsrb
	lsrb
	lsrb
	tfr	b,a
	tsta
	beq	@ok
	adda	#3
@ok	sta	<gpose		; A = pose
	jsr	gbase		; table base
	sta	<gpbase
	clr	<gpbase+1
	lda	<yaw		; facing -> which lookup routine (1-4), and
	lsla			; 5-6 for half a step facing -z or -x
	rola
	rola
	anda	#3
	inca
	ldb	<gpose
	cmpb	#5
	bne	@set
	cmpa	#3
	blo	@set
	adda	#2
	bra	@set
@off	clra
@set	cmpa	<gtab
	beq	@x
	sta	<gtab
	jmp	gpatch
@x	rts
@al	fcb	0,1,0,1		; facing +z, +x, -z, -x: along is z (0) or x (1)

; point the getpt / projx calls at the table versions (gtab) or back
; Self-modifying: gps1-2 and pjs1-5 are labels on "JSR getpt" and
; "JSR projx" instructions in the renderer, and this rewrites their
; target addresses (the 2 bytes after the JSR opcode). Changing the
; calls once per pose change is cheaper than testing on every call.
gpsite	fdb	gps1,gps2
pjsite	fdb	pjs1,pjs2,pjs3,pjs4,pjs5
gproc	fdb	getpc,gt0,gt1,gt2,gt3,gt2h,gt3h
gpatch	ldb	<gtab		; getpt calls -> gproc[gtab]
	lslb
	ldx	#gproc
	ldd	b,x
	ldx	gpsite
	std	1,x
	ldx	gpsite+2
	std	1,x
	ldd	#projc		; projx calls -> gtpj while on a table
	tst	<gtab
	beq	@a
	ldd	#gtpj
@a	ldx	#pjsite
	ldy	#5
@b	ldu	,x++
	std	1,u
	leay	-1,y
	bne	@b
	rts

; getpt from the table, one routine per facing: A = a (di+7), B = b
; (dj+7) -> stored point (u, v) of this frame's pose:
;   facing +z (u, v) = (a, b)        -x (b, 15-a)
;          +x         (15-b, a)      -z (15-a, 15-b)
; Half a step facing -z or -x, v is one less (14-...), and the one row
; that falls off the table is worked out instead.
gt1	exg	a,b
	coma
	anda	#15
	bra	gt0
gt2	coma
	anda	#15
	comb
	andb	#15
	bra	gt0
gt3	exg	a,b
	comb
	andb	#15
	bra	gt0
gt2h	cmpb	#15
	lbeq	getpc
	coma
	anda	#15
	comb
	andb	#15
	decb
	bra	gt0
gt3h	cmpa	#15
	lbeq	getpc
	exg	a,b
	comb
	andb	#15
	decb
gt0	lslb			; entry = base + u * 128 + v * 8
	lslb
	lslb			; B = v * 8 (v < 16: fits)
	lsra			; A = u / 2, u's low bit into carry ...
	bcc	@e
	orb	#$80		; ... which is the 128 of u * 128
@e	adda	<gpbase
	tfr	d,x
	ldd	,x
	std	<ptx
	ldd	2,x
	std	<ptz
	ldd	<gpa		; remember the last two points looked up
	std	<gpb
	stx	<gpa
	rts

; projx from the table when X, Z is exactly a looked-up point. The
; first end of an edge was looked up first, so it is usually in gpb.
; In: D = X, tmp = Z (as projx). Out: D = screen x, mb = RZ. A clipped
; end has a different X, Z, so it misses and is computed by projc.
gtpj	ldx	<gpb
	beq	@b
	cmpd	,x
	bne	@b
	ldy	<tmp
	cmpy	2,x
	beq	@hit
@b	ldx	<gpa
	beq	@no
	cmpd	,x
	bne	@no
	ldy	<tmp
	cmpy	2,x
	bne	@no
@hit	ldd	6,x
	std	<mb
	ldd	4,x
	rts
@no	jmp	projc

; lattice point: A = di+7, B = dj+7 (0..15) -> ptx, ptz
; di, dj = cells from the camera's cell (-7..+8). Camera space:
;   X = X0 + di*8C - dj*8S,   Z = Z0 + di*8S + dj*8C
; (four table look-ups and additions). getpt is the name the renderer
; calls; in grid poses gpatch points those calls at gt0-gt3h instead.
getpt
getpc	lsla			; table entries are 2 bytes
	lslb
	sta	<ti
	stb	<tj
	ldx	#tabC
	ldu	#tabS
	ldb	<ti
	ldd	b,x
	addd	<X0
	std	<ptx
	ldb	<tj
	ldd	b,u
	std	<tmp
	ldd	<ptx
	subd	<tmp
	std	<ptx
	ldb	<ti
	ldd	b,u
	addd	<Z0
	std	<ptz
	ldb	<tj
	ldd	b,x
	addd	<ptz
	std	<ptz
	rts

; A = i, B = j -> A = 1 if solid (outside the map counts as solid)
; maze (generated) is 16 rows of 16 bytes, row j, column i: 0 open,
; 1 wall. Unsigned compares also catch "negative" i, j (>= 128).
cellat	cmpa	#16
	bhs	@s
	cmpb	#16
	bhs	@s
	pshs	a
	lda	#16
	mul
	addb	,s+
	ldx	#maze
	abx
	lda	,x
	rts
@s	lda	#1
	rts

; edge end points of direction record U for cell (vi,vj) -> pa, pb
; The side's two corners (record's ai,aj and bi,bj), as lattice points
; relative to the camera's cell (+7 to index the tables).
edgepts	lda	<vi
	adda	2,u
	suba	<ci
	adda	#7
	ldb	<vj
	addb	3,u
	subb	<cj
	addb	#7
gps1	jsr	getpt
	ldd	<ptx
	std	<pax
	ldd	<ptz
	std	<paz
	ldu	<dirp
	lda	<vi
	adda	4,u
	suba	<ci
	adda	#7
	ldb	<vj
	addb	5,u
	subb	<cj
	addb	#7
gps2	jsr	getpt
	ldd	<ptx
	std	<pbx
	ldd	<ptz
	std	<pbz
	rts

; portal renderer: visit cell (vi,vj) seen through window wl..wr
; The window is the range of screen columns through which this cell can
; be seen (at first the whole screen). For each of the cell's four
; sides (dirtab) that faces the camera:
;   - next cell solid: draw that wall, clipped to the window (dowall);
;   - next cell open: narrow the window to the opening and visit the
;     next cell through it (doport), unless the view depth is reached.
; Nothing behind a wall is ever looked at, and walls drawn through
; nested windows can't overlap, so no sorting or depth buffer is needed.
; Recursive: doport saves and restores vi, vj, wl, wr, dep and dirp.
visit	ldu	#dirtab
@d	stu	<dirp
	lda	8,u
	bne	@tj
	lda	<vi
	ldb	<ci
	bra	@tt
@tj	lda	<vj
	ldb	<cj
@tt	pshs	b
	tst	9,u
	bmi	@le
	cmpa	,s+
	blo	@next		; facing away: need cell >= camera
	bra	@ok
@le	cmpa	,s+
	bhi	@next		; need cell <= camera
@ok	lda	<vi		; the cell across this side
	adda	,u
	sta	<ni
	ldb	<vj
	addb	1,u
	stb	<nj
	jsr	cellat
	tsta
	beq	@port
	jsr	dowall		; solid: a wall
	bra	@next
@port	lda	<dep		; open: look through, if not too deep
	cmpa	<maxd
	bhs	@next
	jsr	doport
@next	ldu	<dirp
	leau	10,u
	cmpu	#DIREND
	bne	@d
	rts

; wall between (vi,vj) and solid (ni,nj)
; First the corner flags for the wall's two ends: a vertical corner line
; is drawn at an end only where the wall changes direction. If the cell
; beyond that end is solid and the cell beside it on our side is open,
; the wall carries straight on there, so no line (cornerf). Then the
; ends (edgepts) and the drawing (wall).
dowall	ldu	<dirp
	lda	<ni
	suba	6,u
	ldb	<nj
	subb	7,u
	jsr	cellat
	sta	<tt
	ldu	<dirp
	lda	<vi
	suba	6,u
	ldb	<vj
	subb	7,u
	jsr	cellat
	jsr	cornerf
	sta	<ca_
	ldu	<dirp
	lda	<ni
	adda	6,u
	ldb	<nj
	addb	7,u
	jsr	cellat
	sta	<tt
	ldu	<dirp
	lda	<vi
	adda	6,u
	ldb	<vj
	addb	7,u
	jsr	cellat
	jsr	cornerf
	sta	<cb_
	ldu	<dirp
	jsr	edgepts
	jmp	wall

; corner flag: straight continuation (solid tt, open A) -> 0, else 1
cornerf	tsta
	bne	@c
	tst	<tt
	beq	@c
	clra
	rts
@c	lda	#1
	rts

; near clip of segment pa-pb against Z = <md (threshold in tmp2)
; An end closer than the threshold is moved along the segment to the
; threshold depth (similar triangles: X moves by dX * dZ needed / dZ),
; so the projection never divides by a tiny or negative depth.
; returns A = 0 none clipped, 1 a clipped, 2 b clipped, 3 both behind
nclip	ldd	<paz
	cmpd	<tmp2
	bge	@ag
	ldd	<pbz
	cmpd	<tmp2
	bge	@cla
	lda	#3
	rts
@ag	ldd	<pbz
	cmpd	<tmp2
	bge	@none
; b behind: Xb = Xa + (Xb-Xa)*(T-Za)/(Zb-Za)
	ldd	<pbx
	subd	<pax
	std	<ma
	ldd	<tmp2
	subd	<paz
	std	<mb
	ldd	<pbz
	subd	<paz
	std	<md
	jsr	[v_mdiv]
	addd	<pax
	std	<pbx
	ldd	<tmp2
	std	<pbz
	lda	#2
	rts
@cla	ldd	<pax
	subd	<pbx
	std	<ma
	ldd	<tmp2
	subd	<pbz
	std	<mb
	ldd	<paz
	subd	<pbz
	std	<md
	jsr	[v_mdiv]
	addd	<pbx
	std	<pax
	ldd	<tmp2
	std	<paz
	lda	#1
	rts
@none	clra
	rts

; project: D = X, tmp = Z -> D = screen x (16 bit), mb = RZ
; RZ = rztab[Z >> 3] = 131072 / (Z / 8) (capped): a reciprocal of the
; depth, so projecting is a multiply (v_proj) rather than a divide.
; Screen x = 128 + X * RZ >> 13. The result is 16 bits because points
; off the sides of the screen give x < 0 or > 255; clipping handles it.
; RZ >> 4 is also the wall's half-height in pixels at that depth (walls
; are as far above the eye as below it, so one number gives both).
projx
projc	pshs	d
	ldd	<tmp
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	cmpd	#1023
	bls	@k
	ldd	#1023
@k	aslb
	rola
	addd	#rztab
	tfr	d,x
	ldd	,x
	std	<mb
	puls	d
	jsr	[v_proj]
	addd	#128
	rts

; Is D (screen x) inside the window? C clear = yes, B = x
inwin	tsta
	bne	@no
	cmpb	<wl
	blo	@no
	cmpb	<wr
	bhi	@no
	andcc	#$FE
	rts
@no	orcc	#1
	rts

; full-height corner line for an end nearer than ZNEAR
; D = X, tmp = Z
nearcorner
	pshs	d
	ldd	<tmp
	cmpd	#ZPORT
	puls	d
	blt	@x
pjs1	jsr	projx
	jsr	inwin
	bcs	@x
	jmp	vfull
@x	rts

; draw a wall face pa-pb inside window wl..wr
; 1. Ends nearer than ZNEAR are clipped to it (nclip); if a corner end
;    is that near, its corner line is drawn full height (nearcorner).
; 2. Project both ends: screen x (sxa, sxb) and half-height (ta, tb).
; 3. Order them left to right, then clip to the window: an end moved to
;    wl or wr gets its height interpolated, and loses its corner line
;    (cla/clb: the corner is outside the window).
; 4. Draw the top and bottom lines (96 - t and 96 + t: the eye is half
;    way up the wall, row 96), then the corner lines that are wanted.
wall	clr	<cla
	clr	<clb
	ldd	<paz
	cmpd	#ZNEAR
	bge	@a
	inc	<cla
	tst	<ca_
	beq	@a
	std	<tmp
	ldd	<pax
	jsr	nearcorner
@a	ldd	<pbz
	cmpd	#ZNEAR
	bge	@b
	inc	<clb
	tst	<cb_
	beq	@b
	std	<tmp
	ldd	<pbx
	jsr	nearcorner
@b	ldd	#ZNEAR
	std	<tmp2
	jsr	nclip
	cmpa	#3
	lbeq	@x
; project both ends
	ldd	<paz
	std	<tmp
	ldd	<pax
pjs2	jsr	projx
	std	<sxa
	ldd	<mb
	jsr	shr4
	std	<ta_
	ldd	<pbz
	std	<tmp
	ldd	<pbx
pjs3	jsr	projx
	std	<sxb
	ldd	<mb
	jsr	shr4
	std	<tb_
; order so that sxa <= sxb
	ldd	<sxa
	cmpd	<sxb
	lbeq	@o		; edge-on (no width): still draw its corners
	blt	@o		; (before v1.0.0 it was skipped, corners and all;
				; this also covers a wall end at exactly ZNEAR,
				; which clips the wall to no width)
	ldx	<sxb
	stx	<sxa
	std	<sxb
	ldd	<ta_
	ldx	<tb_
	stx	<ta_
	std	<tb_
	lda	<cla
	ldb	<clb
	sta	<clb
	stb	<cla
	lda	<ca_
	ldb	<cb_
	sta	<cb_
	stb	<ca_
@o	clra
	ldb	<wr
	cmpd	<sxa
	lblt	@x		; starts right of window
	ldb	<wl
	cmpd	<sxb
	lbgt	@x		; ends left of window
; clip left: ta += (tb-ta)*(wl-sxa)/(sxb-sxa)
	cmpd	<sxa
	ble	@cr
	subd	<sxa
	std	<mb
	ldd	<tb_
	subd	<ta_
	std	<ma
	ldd	<sxb
	subd	<sxa
	std	<md
	jsr	[v_mdiv]
	addd	<ta_
	std	<ta_
	clra
	ldb	<wl
	std	<sxa
	lda	#1
	sta	<cla
; clip right: tb = ta + (tb-ta)*(wr-sxa)/(sxb-sxa)
@cr	clra
	ldb	<wr
	cmpd	<sxb
	bge	@dr
	subd	<sxa
	std	<mb
	ldd	<tb_
	subd	<ta_
	std	<ma
	ldd	<sxb
	subd	<sxa
	std	<md
	jsr	[v_mdiv]
	addd	<ta_
	std	<tb_
	clra
	ldb	<wr
	std	<sxb
	lda	#1
	sta	<clb
; top and bottom edges
@dr	lda	<sxa+1
	sta	<lx0
	lda	#96
	suba	<ta_+1
	sta	<ly0
	lda	<sxb+1
	sta	<lx1
	lda	#96
	suba	<tb_+1
	sta	<ly1
	jsr	line
	lda	<sxa+1
	sta	<lx0
	lda	#96
	adda	<ta_+1
	sta	<ly0
	lda	<sxb+1
	sta	<lx1
	lda	#96
	adda	<tb_+1
	sta	<ly1
	jsr	line
; corner lines
	tst	<cla
	bne	@c2
	tst	<ca_
	beq	@c2
	lda	<ta_+1
	lsla
	sta	<ldyv
	lda	#96
	suba	<ta_+1
	ldb	<sxa+1
	jsr	vert
@c2	tst	<clb
	bne	@x
	tst	<cb_
	beq	@x
	lda	<tb_+1
	lsla
	sta	<ldyv
	lda	#96
	suba	<tb_+1
	ldb	<sxb+1
	jsr	vert
@x	rts

shr4	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	lsra
	rorb
	rts

; portal to (ni,nj): narrow the window, then recurse
; The opening's ends are near-clipped (at ZPORT, much nearer than walls:
; an opening right beside the camera must still be looked through) and
; projected; the new window is the part of the current one between
; them. If that is empty, the cell beyond can't be seen. Otherwise this
; cell's state is pushed, the next cell visited one level deeper, and
; the state pulled back.
doport	ldu	<dirp
	jsr	edgepts
	ldd	#ZPORT
	std	<tmp2
	jsr	nclip		; (leaves pa, pb alone if it returns 3)
	cmpa	#3
	bne	@p
; Both ends nearer than ZPORT: the camera is all but standing in the
; opening. In the camera's own cell, look through it with the whole of
; the current window; deeper, it can't be in view. (Not "skip it when
; both ends are behind": the camera's position is taken in whole units,
; so standing in a doorway can put both ends at exactly Z = 0, and the
; doorway must still be looked through.)
	tst	<dep
	lbne	@x
	ldd	<wl
	std	<nl		; nl,nr as bytes in nl+0/nl+1
	lbra	@go
@p	pshs	a		; which end nclip moved: 1 = a, 2 = b
	ldd	<paz
	std	<tmp
	ldd	<pax
pjs4	jsr	projx
	std	<sxa
	ldd	<pbz
	std	<tmp
	ldd	<pbx
pjs5	jsr	projx
	std	<sxb
; One end was nearer than ZPORT and nclip moved it to ZPORT. The part of
; the opening between ZPORT and the camera is still in view, and as it
; comes nearer its screen x runs off to the screen edge on the side where
; the opening's line crosses the camera's own plane (Z = 0). So the
; clipped end's screen x is that edge (+-32000), not where the point at
; ZPORT lands. Before v1.0.0 the point at ZPORT was used: with the camera
; within a unit or so of an opening, at an angle, both ends could land
; off the same side of the screen, the opening was judged invisible, and
; nothing beyond it was drawn - a blank frame while walking (a blink).
; Where the line crosses Z = 0 (v = the end in front, c = the clipped one,
; both as they were before clipping, from edgepts again):
;   X0 = Xv + (Xc - Xv) * (0 - Zv) / (Zc - Zv)
; If X0 is within a unit of the camera, the line passes (all but)
; through the eye and its side can't be trusted: then the camera is
; standing in the doorway, and as in the case above it looks through
; with the whole window in its own cell, and not at all deeper down
; (a line through the eye is seen edge-on). If the clipped end was in
; front of the camera after all (0 < Z < ZPORT), its own X gives the side.
	puls	a
	tsta
	lbeq	@o		; 0: nothing was clipped
	pshs	a
	ldu	<dirp
	jsr	edgepts		; the ends again, unclipped
	puls	a
	cmpa	#1
	bne	@cb
	ldd	<paz		; a clipped: was it in front all the same?
	ble	@a0
	ldd	<pax		; yes: Xa gives the side
	bra	@a1
@a0	ldd	<pax		; X0 = Xb + (Xa - Xb) * -Zb / (Za - Zb)
	subd	<pbx
	std	<ma
	ldd	#0
	subd	<pbz
	std	<mb
	ldd	<paz
	subd	<pbz
	std	<md
	jsr	[v_mdiv]
	addd	<pbx
	lbsr	@near
@a1	lbsr	@edge
	std	<sxa
	bra	@o
@cb	ldd	<pbz		; b clipped: in front all the same?
	ble	@b0
	ldd	<pbx		; yes: Xb gives the side
	bra	@b1
@b0	ldd	<pbx		; X0 = Xa + (Xb - Xa) * -Za / (Zb - Za)
	subd	<pax
	std	<ma
	ldd	#0
	subd	<paz
	std	<mb
	ldd	<pbz
	subd	<paz
	std	<md
	jsr	[v_mdiv]
	addd	<pax
	lbsr	@near
@b1	lbsr	@edge
	std	<sxb
@o	ldd	<sxb
	cmpd	<sxa
	bge	@s
	ldx	<sxa
	stx	<sxb
	std	<sxa
; new window = [max(wl, sxa), min(wr, sxb)]: exactly the opening, so
; what is seen through it ends on the corner lines, not a pixel past them
@s	ldd	<sxa
	pshs	d
	clra
	ldb	<wl
	cmpd	,s
	bge	@l1
	ldd	,s
@l1	leas	2,s
	std	<tmp
	ldd	<sxb
	pshs	d
	clra
	ldb	<wr
	cmpd	,s
	ble	@r1
	ldd	,s
@r1	leas	2,s
	cmpd	<tmp
	blt	@x		; empty
	stb	<nl+1
	lda	<tmp+1
	sta	<nl
@go	ldd	<vi
	pshs	d
	ldd	<wl
	pshs	d
	lda	<dep
	pshs	a
	ldd	<dirp
	pshs	d
	ldd	<ni
	std	<vi
	ldd	<nl
	std	<wl
	inc	<dep
	jsr	visit
	puls	d
	std	<dirp
	puls	a
	sta	<dep
	puls	d
	std	<wl
	puls	d
	std	<vi
@x	rts
; D = X -> D = the screen edge on that side, well past the screen
@edge	tsta
	bmi	@em
	ldd	#32000
	rts
@em	ldd	#-32000
	rts
; D = X0: if the line passes within a unit (16) of the eye, don't return
; here but finish doport: whole window in the camera's own cell, else
; nothing. (Called with LBSR from doport's own level, so the return
; address is the only thing on the stack to drop.)
@near	cmpd	#16
	bge	@nf
	cmpd	#-16
	ble	@nf
	leas	2,s		; drop our return address
	tst	<dep
	lbne	@x		; deeper: edge-on, not seen
	ldd	<wl
	std	<nl
	lbra	@go
@nf	rts

; camera movement with collision (12 unit radius)
; Smooth mode, per field of time (dt fields this frame), so the speed is
; the same at any frame rate. Arrows held (keys[]):
;   LEFT/RIGHT turn 1.5 steps a field (yaw:yawf += 384 * dt; 90 steps a
;   second, a full turn in 2.8 s);
;   UP/DOWN move along the facing by sin and cos * 4*dt >> 5 in 12.4
;   (with the bits shifted out carried to the next frame, mrx, mrz)
;   units: about 1 unit a field (60 units a second, a cell in about a
;   second), at most 8 units in one frame (dt 8), inside the 12-unit
;   collision radius.
; x and z are tried separately (tryx, tryz), so the camera slides along
; a wall instead of stopping dead.
movecam	lda	#3		; D = 3 * dt * 128 (yaw is the high byte)
	ldb	<dt
	mul
	tfr	b,a
	clrb
	lsra
	rorb
	std	<tmp
	lda	<keys+5
	bita	#$08		; LEFT
	beq	@r
	ldd	<yaw
	subd	<tmp
	std	<yaw
@r	lda	<keys+6
	bita	#$08		; RIGHT
	beq	@f
	ldd	<yaw
	addd	<tmp
	std	<yaw
@f	ldb	<dt		; k = 4 * dt (at most 32)
	lslb
	lslb
	lda	<keys+3
	bita	#$08		; UP
	bne	@fw
	lda	<keys+4
	bita	#$08		; DOWN
	bne	@bk
	rts
@bk	negb			; back: k = -4 * dt
@fw	stb	<tt
	lda	<sn		; x step = (sin * k + remainder) >> 5
	jsr	smul8
	ldx	#mrx
	bsr	@sh
	jsr	tryx
	lda	<cs		; z step = (cos * k + remainder) >> 5
	ldb	<tt
	jsr	smul8
	ldx	#mrz
	bsr	@sh
	jmp	tryz
; D = product -> mvd = (D + ,X) >> 5 (keeping the sign), ,X = the 5 bits
; shifted out. Carrying them makes the average exact: dropped, they would
; cost up to 1/16 of the speed at 1 field a frame, 1/64 at 4.
@sh	addb	,x
	adca	#0
	std	<mvd
	andb	#31
	stb	,x
	ldd	<mvd
	asra
	rorb
	asra
	rorb
	asra
	rorb
	asra
	rorb
	asra
	rorb
	std	<mvd
	rts

; try moving x by mvd (12.4)
; Allowed if the cell 12 units ahead in x is open at both z +-11 (the
; camera's width); otherwise x stays.
tryx	ldd	<pxf
	addd	<mvd
	std	<tmp
	jsr	shr4
	tst	<mvd
	bmi	@n
	addd	#12
	bra	@c
@n	subd	#12
@c	jsr	shr6
	stb	<ti
	ldd	<camz
	subd	#11
	jsr	shr6
	lda	<ti
	jsr	cellat
	bne	@x
	ldd	<camz
	addd	#11
	jsr	shr6
	lda	<ti
	jsr	cellat
	bne	@x
	ldd	<tmp
	std	<pxf
@x	rts

; the same for z
tryz	ldd	<pzf
	addd	<mvd
	std	<tmp
	jsr	shr4
	tst	<mvd
	bmi	@n
	addd	#12
	bra	@c
@n	subd	#12
@c	jsr	shr6
	stb	<tj
	ldd	<camx
	subd	#11
	jsr	shr6
	lda	<tj
	exg	a,b
	jsr	cellat
	bne	@x
	ldd	<camx
	addd	#11
	jsr	shr6
	lda	<tj
	exg	a,b
	jsr	cellat
	bne	@x
	ldd	<tmp
	std	<pzf
@x	rts

; ---------------------------------------------------------------- RAM
ptab	rmb	144		; objects: matrix x values, 9 rows of 8 words
scr	rmb	64		; objects: screen x,y of each vertex (up to 32)
vis	rmb	32		; objects: 1 per face if it faces us
tabC	rmb	32		; maze: (k-7) * 8cos, k = 0-15 (campre)
tabS	rmb	32		; maze: (k-7) * 8sin

; =========================================================== mode 4
; Help: the keys of the demo it was opened from (H or ENTER). Any key,
; BREAK included, goes back to that demo.
; The page is drawn once into buffer 0 (on show), then it waits for any
; key: the whole of press[] is checked. Going back sets <mode> to the
; demo, which then starts as from the menu (its settings are kept);
; the line test shows its last results instead of running again.
m4	jsr	enterdb
	lda	#BLKA
	sta	$FFA3
	ldx	#hpages
	lda	<helpfor
	deca
	lsla
	ldy	a,x
	leay	HELPRUN-HELPLD,y	; the pages are copied there at start-up
@r	lda	,y+		; row, text, 0 ... $FF
	cmpa	#$FF
	beq	@w
	adda	#BUF/256
	clrb
	tfr	d,x
	jsr	prt
	bra	@r
@w	jsr	scankeys
	ldx	#press		; any key: back
	ldb	#8
@o	lda	,x+
	bne	@b
	decb
	bne	@o
	bra	@w
@b	lda	<helpfor
	sta	<mode
	cmpa	#1
	lbne	mainlp
	tst	<m1done		; line test: show its results again
	lbeq	mainlp
	jmp	m1show
hpages	fdb	hp1,hp2,hp3

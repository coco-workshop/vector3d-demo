; vector3d-demo - the three demo modes
; Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
; SPDX-License-Identifier: GPL-3.0-or-later

; screen address of text cell (column, row)
TXT	macro
	ldx	#BUF+(\2)*256+(\1)
	endm

; enter double-buffered drawing: clear both buffers, show buffer 0
enterdb
	jsr	unpatch		; B (buffers) or a restart during a profile ends it
	clr	<prof
	clr	<pdone		; a result belongs to the mode it was taken in
	clr	<bench
	ldd	#0
	std	<fcyc
	std	<fcyc+2
@w	tst	<pend
	bpl	@w
	lda	#BLKA+2
@c	sta	$FFA3
	pshs	a
	jsr	clearall
	puls	a
	deca
	cmpa	#BLKA
	bhs	@c
	ldd	#$C000
	sta	$FF9D
	stb	$FF9E
	clr	<shown
	lda	#1
	sta	<back
	ldd	#$FF00
	std	<bbox
	std	<bbox+2
	std	<bbox+4
	clr	<frames
	ldd	<tick
	std	<ftick
	clr	<fps10
	clr	<fps10+1
	clr	<fpsd
	lda	<nbuf
	sta	<txtd
	jmp	ratereset

; =========================================================== menu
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

m0	jsr	enterdb
	lda	#BLKA
	sta	$FFA3
	TXT	0,1
	ldy	#t_ti
	jsr	prt
	ldy	#verstr
	jsr	prt
	TXT	0,2
	ldy	#t_os
	jsr	prt
	TXT	0,4
	ldy	#t_cp
	jsr	prt
	ldy	#cpun
	tst	<cpu
	beq	@c
	ldy	#cpuh
@c	jsr	prt
	tst	<cpu
	beq	@m
	ldy	#t_nat
	jsr	prt
@m	TXT	4,8
	ldy	#t_o1
	jsr	prt
	TXT	4,10
	ldy	#t_o2
	jsr	prt
	TXT	4,12
	ldy	#t_o3
	jsr	prt
	TXT	4,16
	ldy	#t_oc
	jsr	prt
	TXT	4,17
	ldy	#t_ob
	jsr	prt
	TXT	4,18
	ldy	#t_of
	jsr	prt
	TXT	0,20
	ldy	#t_okk
	jsr	prt
	TXT	0,21
	ldy	#t_ok
	jsr	prt
@wait	jsr	scankeys
	jsr	globkeys
	lbne	mainlp
	bra	@wait

; =========================================================== mode 1
; Line benchmark. Single buffer (buffer 0 shown and drawn).
REP	equ	64		; passes per line set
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

m1	jsr	enterdb
	lda	#BLKA
	sta	$FFA3
; run each set, keep the tick counts
	ldx	#benchtab
	stx	<tmp2
	ldu	#res
	stu	<mvd
@set	ldd	<tick
	std	<ftick
	lda	#REP
	sta	<ti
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
	std	[mvd]
	ldd	<mvd
	addd	#2
	std	<mvd
	ldx	<tmp2
	leax	6,x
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
	ldy	#t_m1		; "LINE TEST, CPU:6809"
	jsr	prt
	jsr	pcpu
	TXT	0,2
	ldy	#t_m1h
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
	ldd	#4667
	std	<mb
	jsr	umul16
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
	ldd	<tmp
	std	<ma
	ldd	#29868
	std	<mb
	jsr	umul16
	TXT	0,9
	ldy	#t_m1c
	jsr	prt
	ldd	<mr+1
	jsr	pnum
	ldy	#t_cyc
	jsr	prt
	TXT	0,11
	ldy	#t_m1n
	jsr	prt
	TXT	0,12
	ldy	#t_m1n2
	jsr	prt
	TXT	0,22
	ldy	#t_keys
	jsr	prt
	TXT	0,23
	ldy	#t_m1k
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
	ldx	#bbox
	abx
	lda	,x
	ldb	1,x
	jsr	boxclr		; the rows drawn last time, inside the box
@er	lda	#$24
	jsr	bar
	tst	<spin
	beq	@hand
	lda	<anga
	adda	#2
	sta	<anga
	inc	<angb
@hand	jsr	steer
	jsr	buildmat
	jsr	buildp
	ldu	#ptab+72
	ldx	#recip8+128
	ldy	#scr
	jsr	[oxf]
	lda	#$12
	jsr	bar
	jsr	vbox
	tst	<hidden
	beq	@nv
	jsr	faces
@nv	jsr	edges
	ldb	<back
	lslb
	ldx	#bbox
	abx
	ldd	<ymin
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
STEP	equ	3
steer	clrb
	lda	<keys+5
	bita	#$08		; LEFT
	beq	@r
	lda	<anga
	suba	#STEP
	sta	<anga
	incb
@r	lda	<keys+6
	bita	#$08		; RIGHT
	beq	@u
	lda	<anga
	adda	#STEP
	sta	<anga
	incb
@u	lda	<keys+3
	bita	#$08		; UP
	beq	@d
	lda	<angb
	suba	#STEP
	sta	<angb
	incb
@d	lda	<keys+4
	bita	#$08		; DOWN
	beq	@x
	lda	<angb
	adda	#STEP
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
	subd	<mvd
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
; UP / DOWN step one cell forward / back, LEFT / RIGHT turn 90 degrees,
; each over GSTEPS frames. Yaw 0 faces +z, 64 +x, 128 -z, 192 -x.
GSTEPS	equ	4
GMOVE	equ	64*16/GSTEPS	; per frame, 12.4 units
GTURN	equ	64/GSTEPS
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
	rts
; D (12.4) -> centre of its 64-unit cell: (D & ~$3FF) + 32*16
gcen	anda	#$FC
	clrb
	addd	#32*16
	rts

gridcam	tst	<ganim
	bne	@go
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
	bra	@st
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
@st	lda	#GSTEPS
	sta	<ganim
@go	ldd	<pxf
	addd	<gdx
	std	<pxf
	ldd	<pzf
	addd	<gdz
	std	<pzf
	lda	<yaw
	adda	<gdy
	sta	<yaw
	dec	<ganim
@x	rts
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
dirtab	fcb	1,0,1,0,1,1,0,1,0,1		; east  +x
	fcb	-1,0,0,0,0,1,0,1,0,-1	; west  -x
	fcb	0,1,0,1,1,1,1,0,1,1		; north +z
	fcb	0,-1,0,0,1,0,1,0,1,-1	; south -z
DIREND	equ	*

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
	jsr	campre
	jsr	gclass
	lda	<ci
	sta	<vi
	lda	<cj
	sta	<vj
	clr	<wl
	lda	#255
	sta	<wr
	clr	<dep
	jsr	visit
	lda	#$3F
	jsr	bar
	tst	<bench		; no text during a timing run
	bne	@nt
	tst	<txtd
	bne	@tx
	jsr	fpsonly		; or just the FPS figure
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
	ldx	#BUF		; "BUF:3, RATE:FREE, FPS:31.4"
	jsr	status
	ldy	#t_sep
	jsr	prt
	jsr	prate
	jsr	pfpsl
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
	ldx	#@dt
@d	lda	,x+
	cmpa	<maxd
	bne	@d
	lda	,x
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
	std	<camx
	andb	#63
	stb	<ti		; fx
	ldd	<camx
	jsr	shr6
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
filltab	sex
	aslb
	rola
	aslb
	rola
	aslb
	rola
	std	<tmp
	lda	#16
	sta	<dcnt
	ldd	#0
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
; quarters of a step along +z facing 0 (4-6); any other facing is one
; of these turned by 90, 180 or 270 degrees. For each of the seven, the
; program works out every lattice point it can ask for (16 x 16) with
; its own getpt and projx at start-up, and keeps
;   X, Z (camera space), screen x, RZ   (8 bytes)
; in RAM blocks $33-$34, mapped at $8000-$B7FF. Then in grid mode:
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
NGPOSE	equ	7
; build the tables (at start-up, after the CPU is known)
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
	lsla			; table base: GTAB + pose * $800
	lsla
	lsla
	adda	#GTAB/256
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
	bita	#15
	lbne	@off
	anda	#$30		; turn: 16, 32, 48 past an axis -> pose 1-3
	beq	@ax
	lsra
	lsra
	lsra
	lsra
	ldb	<ti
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
	lsla			; table base
	lsla
	lsla
	adda	#GTAB/256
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
	lslb
	lsra
	bcc	@e
	orb	#$80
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
getpt
getpc	lsla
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
@ok	lda	<vi
	adda	,u
	sta	<ni
	ldb	<vj
	addb	1,u
	stb	<nj
	jsr	cellat
	tsta
	beq	@port
	jsr	dowall
	bra	@next
@port	lda	<dep
	cmpa	<maxd
	bhs	@next
	jsr	doport
@next	ldu	<dirp
	leau	10,u
	cmpu	#DIREND
	bne	@d
	rts

; wall between (vi,vj) and solid (ni,nj)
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
	lbeq	@x
	blt	@o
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
doport	ldu	<dirp
	jsr	edgepts
	ldd	#ZPORT
	std	<tmp2
	jsr	nclip
	cmpa	#3
	bne	@p
	tst	<dep
	lbne	@x
	ldd	<wl
	std	<nl		; nl,nr as bytes in nl+0/nl+1
	bra	@go
@p	ldd	<paz
	std	<tmp
	ldd	<pax
pjs4	jsr	projx
	std	<sxa
	ldd	<pbz
	std	<tmp
	ldd	<pbx
pjs5	jsr	projx
	std	<sxb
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

; camera movement with collision (12 unit radius)
movecam	lda	<keys+5
	bita	#$08		; LEFT
	beq	@r
	lda	<yaw
	suba	#3
	sta	<yaw
@r	lda	<keys+6
	bita	#$08		; RIGHT
	beq	@f
	lda	<yaw
	adda	#3
	sta	<yaw
@f	lda	<keys+3
	bita	#$08		; UP
	bne	@fw
	lda	<keys+4
	bita	#$08		; DOWN
	bne	@bk
	rts
@fw	ldb	<sn
	sex
	asra
	rorb
	asra
	rorb
	std	<mvd
	jsr	tryx
	ldb	<cs
	sex
	asra
	rorb
	asra
	rorb
	std	<mvd
	jmp	tryz
@bk	ldb	<sn
	sex
	asra
	rorb
	asra
	rorb
	coma
	comb
	addd	#1
	std	<mvd
	jsr	tryx
	ldb	<cs
	sex
	asra
	rorb
	asra
	rorb
	coma
	comb
	addd	#1
	std	<mvd
	jmp	tryz

; try moving x by mvd (12.4)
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
ptab	rmb	144
scr	rmb	64
vis	rmb	32
tabC	rmb	32
tabS	rmb	32

; =========================================================== mode 4
; Help: the keys of the demo it was opened from (H or ENTER). Any key,
; BREAK included, goes back to that demo.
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

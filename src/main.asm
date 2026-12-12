; vector3d-demo - optimised 3D vector rendering proof of concept
; for the Tandy Color Computer 3 (6809 and 6309)
;
; Copyright (C) 2026 Daniel Spears (BlueTip) and contributors
; SPDX-License-Identifier: GPL-3.0-or-later
;
; Screen: GIME 256x192, 1 bit per pixel, 32 bytes per row, 6144 bytes.
; Two frame buffers in physical 8K blocks $30 and $31. The back buffer
; is always mapped at logical $6000-$7FFF (MMU task 0, slot 3).
; The program runs with DP = $00 and never returns to BASIC.

	pragma	6309

BUF	equ	$6000		; back buffer window
BUFEND	equ	BUF+6144
BLKA	equ	$30		; physical block of buffer 0 (1 and 2 follow)
ZNEAR	equ	752		; maze wall near plane (47 units, 12.4 fixed)
ZPORT	equ	32		; maze portal near plane (2 units)
MAXD	equ	7		; maze portal recursion depth

; ---------------------------------------------------------------- DP vars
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
vmask	rmb	1
lx0	rmb	1		; line endpoints: keep this order
ly0	rmb	1
lx1	rmb	1
ly1	rmb	1
ldxv	rmb	1
ldyv	rmb	1
lcnt	rmb	1
pptr	rmb	2
porig	rmb	3
ymin	rmb	1
ymax	rmb	1
bbox	rmb	6		; ymin,ymax drawn into buffers 0, 1, 2
s8a	rmb	1
s8b	rmb	1
ma	rmb	2
mb	rmb	2
mr	rmb	4
md	rmb	2
msign	rmb	1
dcnt	rmb	1
rr	rmb	1
tt	rmb	1
lead	rmb	1
dig	rmb	1
v_tRp	rmb	2		; CPU specific: steep slot tables (p patched,
v_tRP	rmb	2		; P not), patch routines, start routine
v_tLp	rmb	2
v_tLP	rmb	2
v_pR	rmb	2
v_pL	rmb	2
v_stc	rmb	2
v_proj	rmb	2
v_mdiv	rmb	2
frames	rmb	1
ftick	rmb	2
fps10	rmb	2
tmp	rmb	2
tmp2	rmb	2
; objects
erase	rmb	1		; 0 full clear, 1 band clear
hidden	rmb	1		; 1 = hidden lines removed
objn	rmb	1
anga	rmb	1
angb	rmb	1
sn	rmb	1
cs	rmb	1
sa	rmb	1
ca	rmb	1
sb	rmb	1
cb	rmb	1
mat	rmb	9
ovals	rmb	2
oxf	rmb	2
oedg	rmb	2
ofac	rmb	2
onval	rmb	1
onfac	rmb	1
onvert	rmb	1
; maze
pxf	rmb	2		; camera x, z in 12.4 world units
pzf	rmb	2
yaw	rmb	1
camx	rmb	2		; integer units
camz	rmb	2
ci	rmb	1
cj	rmb	1
X0	rmb	2
Z0	rmb	2
ptx	rmb	2
ptz	rmb	2
pax	rmb	2
paz	rmb	2
pbx	rmb	2
pbz	rmb	2
ti	rmb	1
tj	rmb	1
vi	rmb	1		; visit: cell, window, depth
vj	rmb	1
wl	rmb	1
wr	rmb	1
dep	rmb	1
dirp	rmb	2		; current direction record
ni	rmb	1
nj	rmb	1
ca_	rmb	1		; corner flags for ends a and b
cb_	rmb	1
sxa	rmb	2
sxb	rmb	2
ta_	rmb	2
tb_	rmb	2
cla	rmb	1		; end a / b moved by clipping
clb	rmb	1
nl	rmb	2
nr	rmb	2
mvd	rmb	2
	rmb	5		; spare
bench	rmb	1		; frames left in an unlocked timing run
btick	rmb	2
fcyc	rmb	4		; last timing run: cycles per frame
res	rmb	10		; line test: ticks per set
txtd	rmb	1		; text rows need redrawing in this many buffers
spin	rmb	1		; objects: $FF = turn by themselves
nbuf	rmb	1		; 2 or 3 buffers
DPEND	equ	*

; ---------------------------------------------------------------- code
	org	$0E00
	setdp	0
	include	"gen.asm"
GENEND	equ	*
	ifgt	GENEND-$4600
	error	"generated code overlaps $4600"
	endc

	org	$4600
start	orcc	#$50
	lds	#$0E00
	clra
	tfr	a,dp
	ldx	#0
@c	clr	,x+
	cmpx	#DPEND
	blo	@c
; CPU detection: $10 $43 is COMD on a 6309; a 6809 ignores the
; page-2 prefix and executes COMA.
	ldd	#$0001
	fcb	$10,$43
	cmpb	#$01
	beq	@m09
	lda	#1
	sta	<cpu
	ldmd	#1		; 6309 native mode
	ldx	#vec309
	bra	@vec
@m09	ldx	#vec09
@vec	ldu	#v_tRp
	ldb	#7
@vl	ldy	,x++
	sty	,u++
	decb
	bne	@vl
	ldd	#mdv09
	ldy	#prj09
	tst	<cpu
	beq	@v1
	ldd	#mdv309
	ldy	#prj309
@v1	std	<v_mdiv
	sty	<v_proj
; GIME: CoCo 3 mode, MMU on, constant $FExx, 256x192x2 graphics
	sta	$FFD9		; 1.79 MHz
	lda	#$4C
	sta	$FF90
	clr	$FF91
	clr	$FF92
	clr	$FF93
	lda	#$80
	sta	$FF98
	lda	#$08
	sta	$FF99
	clr	$FF9A
	clr	$FF9B
	clr	$FF9C
	clr	$FF9F
	clr	$FFB0
	jsr	setcol
	ldd	#$C000		; show buffer 0
	sta	$FF9D
	stb	$FF9E
	lda	#$FF
	sta	<pend
	lda	#3
	sta	<nbuf
; IRQ: PIA0 field sync (60 Hz). Both the $010C RAM vector and the
; $FEF7 secondary vector are pointed at our handler.
	lda	#$7E
	sta	$010C
	sta	$FEF7
	ldx	#irq
	stx	$010D
	stx	$FEF8
	lda	$FF01
	anda	#$FE
	sta	$FF01
	lda	$FF03
	ora	#$01
	sta	$FF03
	lda	$FF02
	andcc	#$EF
	clr	$FF20
	lda	#1
	sta	<hidden
	lda	#$FF
	sta	<spin
	clr	<mode		; start at the menu
mainlp	lda	<mode
	lbeq	m0
	cmpa	#1
	lbeq	m1
	cmpa	#2
	lbeq	m2
	jmp	m3

vec09	fdb	tRpslots,tRPslots,tLpslots,tLPslots,tRppatch,tLppatch,stc09
vec309	fdb	qRpslots,qRPslots,qLpslots,qLPslots,qRppatch,qLppatch,stc309

; ---------------------------------------------------------------- IRQ
irq	lda	$FF02
	lda	<pend		; a buffer waiting? show it now
	bmi	@n
	sta	<shown
	lsla
	ldx	#vidtab
	ldd	a,x
	sta	$FF9D
	stb	$FF9E
	lda	#$FF
	sta	<pend
@n	ldd	<tick
	addd	#1
	std	<tick
	rti

; ---------------------------------------------------------------- palette
pals	fcb	$12,$3F,$36,$1B
setcol	ldx	#pals
	ldb	<colix
	andb	#3
	lda	b,x
	sta	$FFB1
	rts

; ---------------------------------------------------------------- keys
; Scan all 8 columns. keys[c] bit r = key down; press[c] = new presses.
scankeys
	ldx	#0
	ldb	#$FE
@l	stb	$FF02
	lda	$FF00
	coma
	anda	#$7F
	pshs	a
	lda	keys,x
	coma
	anda	,s
	sta	press,x
	puls	a
	sta	keys,x
	leax	1,x
	orcc	#1
	rolb
	cmpx	#8
	bne	@l
	lda	#$FF
	sta	$FF02
	rts

; global keys: 1/2/3 mode, BREAK menu, B raster bars, C colour.
; Z = no mode change.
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
@c	lda	<press+2
	bita	#$01		; 'B'
	beq	@d
	com	<rbars
	clr	$FF9A
@d	lda	<press+3
	bita	#$01		; 'C'
	beq	@e
	inc	<colix
	jsr	setcol
@e	orcc	#$04		; Z set = stay
	rts

; ---------------------------------------------------------------- frames
; Wait until the last flip happened, then map the new back buffer.
beginframe
	tst	<bench
	bne	@m
	lda	<nbuf		; two buffers: wait until the last one is on show
	cmpa	#3
	beq	@m
@w	tst	<pend
	bpl	@w
@m	lda	<back
	adda	#BLKA
	sta	$FFA3
	lda	#$02
	sta	$FF20		; logic analyser marker high: frame work
	rts

vidtab	fdb	$C000,$C400,$C800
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
	subd	<btick
	std	<ma
	ldd	#29868
	std	<mb
	jsr	umul16
	ldb	#6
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
@nb
@w	tst	<pend
	bpl	@w
	orcc	#$10
	lda	<back
	sta	<pend
	ldb	<nbuf
	cmpb	#3
	beq	@t
	eora	#1		; two buffers: the other one
	bra	@s
@t	lda	#3		; three: the one neither shown nor waiting
	suba	<shown
	suba	<pend
@s	sta	<back
	andcc	#$EF
	clr	$FF9A
; frame rate: every 32 frames, fps*10 = 32*59.92*10 / ticks
	inc	<frames
	lda	<frames
	anda	#31
	bne	@x
	ldd	<tick
	subd	<ftick
	std	<md
	ldd	<tick
	std	<ftick
	clr	<mr
	clr	<mr+1
	ldd	#19174
	std	<mr+2
	jsr	udiv
	ldd	<mr+2
	std	<fps10
	lda	<nbuf
	sta	<txtd
@x	rts

; start an unlocked 64-frame timing run (key T)
NBENCHF	equ	64
starttime
@w	tst	<pend
	bpl	@w
	lda	#NBENCHF
	sta	<bench
	lda	<nbuf
	sta	<txtd
	ldd	<tick
	std	<btick
	rts

; mr (32 bit) / 10 -> mr, remainder in B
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
p32	pshs	x
	lda	#7
	sta	<dig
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
@p	puls	x
	ldy	#numbuf
	jmp	prt
numbuf	rmb	7
	fcb	0

; timing line on text row 2
t_tim	fcc	/T TIMING /
	fcb	0
t_cpf	fcc	/ CYC.FRAME/
	fcb	0
t_run	fcc	/T TIMING RUN.../
	fcb	0
timeline
	ldx	#BUF+2*256
	tst	<bench
	beq	@a
	ldy	#t_run
	jmp	prt
@a	ldy	#t_tim
	jsr	prt
	ldd	<fcyc
	std	<mr
	ldd	<fcyc+2
	std	<mr+2
	jsr	p32
	ldy	#t_cpf
	jmp	prt

; maze bottom row: timing result and keys
t_mt	fcc	/T/
	fcb	0
t_mk	fcc	/ CYC D BUFS BREAK MENU/
	fcb	0
mzline	ldx	#BUF+23*256
	ldy	#t_mt
	jsr	prt
	ldd	<fcyc
	std	<mr
	ldd	<fcyc+2
	std	<mr+2
	jsr	p32
	ldy	#t_mk
	jmp	prt

; clear the objects mode's text rows (0-23 and 176-191)
cleartext
	clra
	ldb	#23
	jsr	clearband
	lda	#176
	ldb	#191
	jmp	clearband

; key D: switch between 2 and 3 buffers (Z clear = switched; the mode
; then starts again, which clears all three buffers)
keyD	lda	<press+4
	bita	#$01
	beq	@x
	lda	<nbuf
	eora	#1		; 2 <-> 3
	sta	<nbuf
	andcc	#$FB
@x	rts

; key T pressed? (Z clear = yes)
keyT	lda	<press+4
	bita	#$04
	rts

; raster bar colour (border) if enabled
bar	tst	<rbars
	beq	@x
	sta	$FF9A
@x	rts

; ---------------------------------------------------------------- clear
clearall
	ldu	#BUFEND
	clra
	clrb
	tfr	d,x
	tfr	d,y
	jmp	clr_full

; general band clear (any row count): A = top, B = bottom
clearband
	cmpa	#$FF
	beq	@x
	pshs	a
	incb
	pshs	b
	lda	#32
	mul
	addd	#BUF
	tfr	d,u
	puls	b
	subb	,s+		; rows
	ldx	#bandent
	abx
	abx
	ldx	,x
	pshs	x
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
pchr	pshs	u
	suba	#32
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

; status line: mode name, CPU, FPS on text row 0
cpun	fcc	/6809/
	fcb	0
cpuh	fcc	/6309/
	fcb	0
fpst	fcc	/ FPS/
	fcb	0
status	ldx	#BUF
	jsr	prt
	ldy	#cpun
	tst	<cpu
	beq	@a
	ldy	#cpuh
@a	jsr	prt
	ldy	#fpst
	jsr	prt
	ldd	<fps10
	jsr	pdec1
	lda	#' '
	jsr	pchr
	lda	<nbuf
	adda	#'0'
	jsr	pchr
	ldy	#t_buf
	jmp	prt
t_buf	fcc	/BUF/
	fcb	0

; ---------------------------------------------------------------- maths
; signed 8x8: A * B -> D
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
	muld	<mb
	divq	<md
	tfr	w,d
	rts

; projection: D = X (signed), mb = RZ  ->  D = (X * RZ) >> 13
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

prj309	muld	<mb
	addr	w,w
	rold
	addr	w,w
	rold
	addr	w,w
	rold
	rts

; A = angle -> <sn, <cs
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
SHORTL	equ	48		; shallow lines shorter than this aren't patched
line	ldb	<lx1
	subb	<lx0
	bcc	@a5
	ldd	<lx0
	ldx	<lx1
	stx	<lx0
	std	<lx1
	ldb	<lx1
	subb	<lx0
@a5	stb	<ldxv
	lda	<ly1
	suba	<ly0
	bcs	@up
	sta	<ldyv
	cmpa	<ldxv
	bhi	@sR
	cmpb	#SHORTL
	bhs	@ld
	ldu	#sDslots
	jmp	shcom
@ld	jsr	sdpatch
	ldu	#sdslots
	jmp	shcom
@up	nega
	sta	<ldyv
	cmpa	<ldxv
	bhi	@sL
	cmpb	#SHORTL
	bhs	@lu
	ldu	#sUslots
	jmp	shcom
@lu	jsr	supatch
	ldu	#suslots
	jmp	shcom
@sR	tst	<ldxv
	beq	@v0
	lda	<ldyv		; long steep lines: patch dx/dy into the code
	cmpa	#SHORTL
	blo	@rs
	jsr	[v_pR]
	ldu	<v_tRp
	bra	@rg
@rs	ldu	<v_tRP
@rg	lda	<ly0
	ldb	<lx0
	jmp	[v_stc]
@sL	tst	<ldxv
	beq	@v1
	lda	<ldyv
	cmpa	#SHORTL
	blo	@ls
	jsr	[v_pL]
	ldu	<v_tLp
	bra	@lg
@ls	ldu	<v_tLP
@lg	lda	<ly1
	ldb	<lx1
	jmp	[v_stc]
@v0	lda	<ly0
	ldb	<lx0
	bra	vert
@v1	lda	<ly1
	ldb	<lx1
	bra	vert

; vertical line: A = top y, B = x, <ldyv+1 rows
vert	pshs	b
	tfr	a,b
	ldx	#rowtab
	abx
	abx
	ldx	,x
	ldb	,s
	lsrb
	lsrb
	lsrb
	abx
	puls	b
	andb	#7
	ldu	#bittab
	lda	b,u
	sta	<vmask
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
shcom	ldx	#rowtab
	ldb	<ly0
	abx
	abx
	ldx	,x
	ldb	<lx0
	lsrb
	lsrb
	lsrb
	abx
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
	sta	<lcnt
	ldb	<lx1
	andb	#7
	incb
	lslb
	ldy	b,u
	sty	<pptr
	ldd	,y
	std	<porig
	lda	2,y
	sta	<porig+2
	tst	<lcnt
	bne	@np
	lda	#$7E
	sta	,y
	ldd	#lexit
	std	1,y
@np	ldb	<lx0
	andb	#7
	lslb
	ldu	b,u
	ldb	<ldxv
	lsrb
	lda	,x
	jmp	,u

; exit from a shallow line: store last byte, undo the patch
lexit	sta	,x
	ldu	<pptr
	ldd	<porig
	std	,u
	lda	<porig+2
	sta	2,u
	rts

; steep lines: A = top y, B = its x, U = slot table. 6809 counts rows
; in Y, 6309 in W.
stc09	ldx	#rowtab
	pshs	b
	tfr	a,b
	abx
	abx
	ldx	,x
	ldb	,s
	lsrb
	lsrb
	lsrb
	abx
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

stc309	ldx	#rowtab
	pshs	b
	tfr	a,b
	abx
	abx
	ldx	,x
	ldb	,s
	lsrb
	lsrb
	lsrb
	abx
	puls	b
	andb	#7
	lslb
	ldu	b,u
	clra
	ldb	<ldyv
	addd	#1
	tfr	d,w
	ldb	<ldyv
	lsrb
	jmp	,u

; full-height vertical line at x = B (rows 0..191)
vfull	lda	#175
	sta	<ldyv
	lda	#8
	jmp	vert

	include	"modes.asm"

ENDCODE	equ	*
	ifgt	ENDCODE-$5FF0
	error	"code overlaps the frame buffer window"
	endc

; LOADM starts the program by itself: the last segment puts a jump in
; the hook BASIC calls when it is about to print OK (as in adventure-demo)
PRHOOK	equ	$0167
	org	PRHOOK
	jmp	start

	end	start

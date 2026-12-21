; lcdprobe: a tiny DMG test ROM for sameboy_tester's --screenshot-frames
; (docs/tads/tester-frame-screenshots.md, Step 1 checks).
;
; - The background map is cleared to tile 0, which is blank after the boot
;   ROM, so the whole screen is one colour: BGP's colour 0.
; - Each frame, at the start of vblank, it reads the buttons:
;   - A held: BGP = $FF, so the next frame is all black; otherwise $00, white.
;   - B pressed (once per press): the LCD goes off for about 10 frames'
;     worth of cycles, then back on.
; - It never touches the timer, so TAC stays as the boot ROM leaves it,
;   with the timer stopped.
; - WRAM $C000 counts frames.
;
; Build with RGBDS 1.0 or later:
;   rgbasm -o lcdprobe.o lcdprobe.asm
;   rgblink -o lcdprobe.gb lcdprobe.o
;   rgbfix -v -p 0 -t LCDPROBE lcdprobe.gb

DEF rP1   EQU $FF00
DEF rLCDC EQU $FF40
DEF rLY   EQU $FF44
DEF rBGP  EQU $FF47

DEF LCDC_ON EQU $91        ; LCD on, BG tiles at $8000, BG on
DEF OFF_LOOPS EQU 25080    ; 10 frames: 702,240 T-cycles / 28 per loop

SECTION "Header", ROM0[$100]
    nop
    jp Start
    ds $150 - @, 0

SECTION "Main", ROM0[$150]
Start:
    di
    ld sp, $DFFF
    call WaitVBlank
    xor a
    ldh [rLCDC], a         ; LCD off, in vblank
    ld hl, $9800
    ld bc, $400
.clear:
    xor a
    ld [hl+], a
    dec bc
    ld a, b
    or c
    jr nz, .clear
    xor a
    ldh [rBGP], a          ; white
    ld [wFrames], a
    ld [wBHeld], a
    ld a, LCDC_ON
    ldh [rLCDC], a

MainLoop:
    call WaitVBlank
    ld hl, wFrames
    inc [hl]
    ld a, $10              ; select the buttons (A, B, Select, Start)
    ldh [rP1], a
    ldh a, [rP1]
    ldh a, [rP1]
    ld b, a                ; bit 0: A, bit 1: B; 0 means pressed
    ld a, $30
    ldh [rP1], a

    bit 0, b
    ld a, $00
    jr nz, .setPalette
    ld a, $FF
.setPalette:
    ldh [rBGP], a

    bit 1, b
    jr nz, .bReleased
    ld a, [wBHeld]
    and a
    jr nz, MainLoop        ; still the same press
    ld a, 1
    ld [wBHeld], a
    xor a
    ldh [rLCDC], a         ; LCD off, in vblank
    ld bc, OFF_LOOPS
.offDelay:
    dec bc                 ; 2 + 1 + 1 + 3 = 7 M-cycles, 28 T-cycles a loop
    ld a, b
    or c
    jr nz, .offDelay
    ld a, LCDC_ON
    ldh [rLCDC], a
    jr MainLoop
.bReleased:
    xor a
    ld [wBHeld], a
    jr MainLoop

; Waits for the start of vblank: LY leaving 144, then reaching it again,
; so it returns once per frame.
WaitVBlank:
.leave:
    ldh a, [rLY]
    cp 144
    jr z, .leave
.reach:
    ldh a, [rLY]
    cp 144
    jr nz, .reach
    ret

SECTION "Variables", WRAM0[$C000]
wFrames: ds 1
wBHeld:  ds 1

; joyprobe: once per frame, latch both joypad groups into WRAM.
;   C000 = d-pad nibble (P1 bits 0-3 with P14 selected), 0 = pressed
;   C001 = button nibble (P1 bits 0-3 with P15 selected), 0 = pressed
;   C002 = frame counter (wraps)
; Used to validate the remote-control port's KEYS timing.

SECTION "Header", ROM0[$100]
    nop
    jp Start
    ds $150 - @, 0

SECTION "Main", ROM0[$150]
Start:
    di
    ld sp, $DFFF
    xor a
    ld [$C000], a
    ld [$C001], a
    ld [$C002], a
    ldh [$FFFF], a        ; IE = 0: poll LY instead of interrupts
.loop
    ; wait for LY == 144 (start of vblank)
.waitNotVblank
    ldh a, [$FF44]
    cp 144
    jr z, .waitNotVblank
.waitVblank
    ldh a, [$FF44]
    cp 144
    jr nz, .waitVblank

    ld a, $20           ; select d-pad (P14 low)
    ldh [$FF00], a
    ldh a, [$FF00]
    ldh a, [$FF00]
    ldh a, [$FF00]
    and $0F
    ld [$C000], a

    ld a, $10           ; select buttons (P15 low)
    ldh [$FF00], a
    ldh a, [$FF00]
    ldh a, [$FF00]
    ldh a, [$FF00]
    and $0F
    ld [$C001], a

    ld a, $30
    ldh [$FF00], a

    ld a, [$C002]
    inc a
    ld [$C002], a

    ; Second latch late in the frame (LY == 100), well after any key bounce settles:
    ;   C010 = d-pad nibble, C011 = button nibble
.waitLate
    ldh a, [$FF44]
    cp 100
    jr nz, .waitLate
    ld a, $20
    ldh [$FF00], a
    ldh a, [$FF00]
    ldh a, [$FF00]
    ldh a, [$FF00]
    and $0F
    ld [$C010], a
    ld a, $10
    ldh [$FF00], a
    ldh a, [$FF00]
    ldh a, [$FF00]
    ldh a, [$FF00]
    and $0F
    ld [$C011], a
    ld a, $30
    ldh [$FF00], a
    jr .loop

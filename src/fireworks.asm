;=======================================================================================
; fireworks.asm - RRB fireworks over the final score screen (stats.asm final_open /
; gs_final / final_draw). Rockets rise from the bottom and burst into sparks that spread,
; fall and fade out; FW_BURSTS of them at a time, each with FW_SPARKS sparks.
;
; Each burst has two palette entries of its own (core, glow) in the field's range, which
; nothing uses while a page shows (the field's palette comes back with field_start); the
; burst fades by fading them. Its two frames (a spark, an ember) are drawn in those
; entries: FW_FRAMES frames of 5 characters (a 16 x 8 RRB object: blank, column 0, blank,
; column 1, blank) in the overlay area after the helmets and decals. The sparks are
; plain RRB objects: drawn after the helmets, they get the slots the helmets leave.
; Positions are in 1/16 pixels (signed 16 bits), speeds in 1/16 pixels a frame (signed
; 8 bits); x pixels are half as tall as y pixels, so x speeds are doubled for round bursts.
;=======================================================================================

FW_BURSTS       = 7
FW_SPARKS       = 16                    ; 12 outer, 4 inner at half speed
FW_N            = FW_BURSTS * FW_SPARKS
FW_LIFE         = 90                    ; frames a burst lasts (full brightness until 63 left)
FW_PAL          = 24                    ; burst b: core FW_PAL + 2b, glow FW_PAL + 2b + 1
FW_FRAMES       = FW_BURSTS * 2         ; frame b * 2 + shape (0 spark, 1 ember)
FW_CHAR0        = DECAL_CHAR0 + 2 * DECAL_CHARS
; a 16 x 8 object reads only 4 of its 5 characters (blank, column 0, blank, column 1: the
; last blank is never shown for one row), so the frames overlap: frame f at FW_CHAR0 + 3f,
; its 4th character the next frame's first (blank)
FW_CHARS        = FW_FRAMES * 3 + 1
FW_CHIP         = FW_CHAR0 * 64
FW_PAGES        = (FW_CHARS * 64 + 255) / 256       ; cleared in whole pages
FW_NCOL         = 8
        .cerror FW_CHIP + FW_PAGES * 256 > OVL_CHIP + OVL_CHARS * 64, "fireworks don't fit the overlay area"
        .cerror FW_PAL < 24 || FW_PAL + 2 * FW_BURSTS > 184, "fireworks need field palette entries"

fw_state:       .fill FW_BURSTS         ; 0 waiting (fw_t), 1 rocket rising, 2 bursting
fw_t:           .fill FW_BURSTS
fw_col:         .fill FW_BURSTS         ; its colour (fw_rgb)
fw_rxl:         .fill FW_BURSTS         ; the rocket
fw_rxh:         .fill FW_BURSTS
fw_ryl:         .fill FW_BURSTS
fw_ryh:         .fill FW_BURSTS
fw_rvx:         .fill FW_BURSTS
fw_rvy:         .fill FW_BURSTS
fp_xl:          .fill FW_N              ; the sparks: burst b's are b * FW_SPARKS ..
fp_xh:          .fill FW_N
fp_yl:          .fill FW_N
fp_yh:          .fill FW_N
fp_vx:          .fill FW_N
fp_vy:          .fill FW_N
fw_b:           .byte 0
fw_i:           .byte 0
fw_k:           .byte 0
fw_n:           .byte 0
fw_l:           .byte 0
fw_g:           .byte 0
fw_tmp:         .word 0

;---------------------------------------------------------------------------------------
; the frames into the overlay area, the bursts staggered (after stage_helmets)
fw_init:
        #SET_PTR2 FW_CHIP               ; clear the characters
        lda #0
        ldx #FW_PAGES
        ldz #0
-       sta [ptr2],z
        inz
        bne -
        inc ptr2+1
        dex
        bne -
        ldx #0                          ; each frame's pixels (in its column 0 character)
_f:     stx fw_k
        #SET_PTR2 FW_CHIP
        clc
        lda ptr2
        adc fw_foff_lo,x
        sta ptr2
        lda ptr2+1
        adc fw_foff_hi,x
        sta ptr2+1
        bcc +
        inc ptr2+2
+       txa                             ; the burst's entries: FW_PAL + (frame & ~1)
        and #$fe
        clc
        adc #FW_PAL
        sta fw_g
        txa
        and #1
        tax
        lda fw_pat_n,x
        sta fw_n
        lda fw_pat_at,x
        tay
_p:     lda fw_pat,y                    ; bit 7: glow, else core; bits 0-5: row * 8 + column
        pha
        and #$3f
        taz
        pla
        asl a
        lda #0
        rol a
        clc
        adc fw_g
        sta [ptr2],z
        iny
        dec fw_n
        bne _p
        ldx fw_k
        inx
        cpx #FW_FRAMES
        bne _f
        ldz #0
        ldx #FW_BURSTS - 1              ; the first rockets go up one after another
-       lda #0
        sta fw_state,x
        lda fw_wait0,x
        sta fw_t,x
        dex
        bpl -
        rts
fw_wait0:       .byte 8, 20, 34, 46, 60, 74, 88
        .cerror * - fw_wait0 != FW_BURSTS, "a first wait for each burst"
; the shapes (H640 pixels are narrow: wide shapes look round): a spark (8 x 3, a white
; core in its glow) and an ember (4 x 2)
fw_pat:         .byte $82, $83, $84, $85
                .byte $88, $89, 10, 11, 12, 13, $8e, $8f
                .byte $92, $93, $94, $95
                .byte $80, 1, 2, $83, $89, $8a
fw_pat_at:      .byte 0, 16
fw_pat_n:       .byte 16, 6
fw_foff_lo:
        .for f in range(FW_FRAMES)
        .byte <(f * 3 * 64 + 64)
        .endfor
fw_foff_hi:
        .for f in range(FW_FRAMES)
        .byte >(f * 3 * 64 + 64)
        .endfor

;---------------------------------------------------------------------------------------
; once a game tick (gs_final): rockets, bursts, sparks, the bursts' colours
fw_update:
        ldx #0
_b:     stx fw_b
        lda fw_state,x
        beq _wait
        cmp #1
        beq _rock
        jmp _burst
_next:  ldx fw_b
        inx
        cpx #FW_BURSTS
        bne _b
        rts

_wait:  dec fw_t,x
        bne _next
        lda #1                          ; launch: from the bottom, somewhere along it
        sta fw_state,x
        lda #130
        jsr rand_below                  ; x = 60 + 4 * (0..129) pixels
        sta fw_tmp
        lda #0
        sta fw_tmp+1
        ldy #6                          ; * 64 (1/16 pixels)
-       asl fw_tmp
        rol fw_tmp+1
        dey
        bne -
        ldx fw_b
        clc
        lda fw_tmp
        adc #<(60 * 16)
        sta fw_rxl,x
        lda fw_tmp+1
        adc #>(60 * 16)
        sta fw_rxh,x
        lda #<(184 * 16)
        sta fw_ryl,x
        lda #>(184 * 16)
        sta fw_ryh,x
        lda #16                         ; up 50..65 (slowing 1 a frame): bursts 78..132
        jsr rand_below                  ; pixels up, a second or so later
        clc
        adc #50
        eor #$ff
        inc a
        ldx fw_b
        sta fw_rvy,x
        lda #9
        jsr rand_below
        sec
        sbc #4
        ldx fw_b
        sta fw_rvx,x
        lda #FW_NCOL
        jsr rand_below
        ldx fw_b
        sta fw_col,x
        lda #<fw_rocket_rgb             ; a warm rocket
        ldy #>fw_rocket_rgb
        jsr fw_set_both
        jmp _next

_rock:  lda fw_rvx,x                    ; up it goes, slowing down
        jsr fw_sext
        clc
        lda fw_rxl,x
        adc fw_tmp
        sta fw_rxl,x
        lda fw_rxh,x
        adc fw_tmp+1
        sta fw_rxh,x
        lda fw_rvy,x
        jsr fw_sext
        clc
        lda fw_ryl,x
        adc fw_tmp
        sta fw_ryl,x
        lda fw_ryh,x
        adc fw_tmp+1
        sta fw_ryh,x
        inc fw_rvy,x
        lda fw_rvy,x
        bpl +
        jmp _next
+       ; the top: it bursts
        lda #2
        sta fw_state,x
        lda #FW_LIFE
        sta fw_t,x
        lda fw_b                        ; the bang: on one SID voice or the other
        and #1
        clc
        adc #SFX_POP
        jsr sfx_play
        lda #3                          ; one of three sizes
        jsr rand_below
        asl a                           ; * FW_SPARKS (16)
        asl a
        asl a
        asl a
        sta fw_k                        ; the first of its directions
        .cerror FW_SPARKS != 16, "the directions are 16 a size"
        ldx fw_b
        lda fw_first,x
        tay
        lda #FW_SPARKS
        sta fw_n
-       ldx fw_b
        lda fw_rxl,x
        sta fp_xl,y
        lda fw_rxh,x
        sta fp_xh,y
        lda fw_ryl,x
        sta fp_yl,y
        lda fw_ryh,x
        sta fp_yh,y
        ldx fw_k
        lda fw_dx,x
        sta fp_vx,y
        lda fw_dy,x
        sta fp_vy,y
        inc fw_k
        iny
        dec fw_n
        bne -
        ldx fw_b
        jsr fw_fade
        jmp _next

_burst: dec fw_t,x
        bne +
        lda #0                          ; burnt out: the next rocket soon
        sta fw_state,x
        lda #30
        jsr rand_below
        clc
        adc #6
        ldx fw_b
        sta fw_t,x
        jmp _next
+       jsr fw_fade
        ldx fw_b
        lda fw_first,x
        tay
        lda #FW_SPARKS
        sta fw_n
_s:     lda fp_vx,y                     ; move
        jsr fw_sext
        clc
        lda fp_xl,y
        adc fw_tmp
        sta fp_xl,y
        lda fp_xh,y
        adc fw_tmp+1
        sta fp_xh,y
        lda fp_vy,y
        jsr fw_sext
        clc
        lda fp_yl,y
        adc fw_tmp
        sta fp_yl,y
        lda fp_yh,y
        adc fw_tmp+1
        sta fp_yh,y
        lda frame_count                 ; gravity, every other frame
        and #1
        beq +
        lda fp_vy,y
        clc
        adc #1
        bvs +
        sta fp_vy,y
+       lda frame_count                 ; air drag, every 4th frame: v -= v / 8
        and #3
        bne _sn
        lda fp_vx,y
        jsr fw_drag
        sta fp_vx,y
        lda fp_vy,y
        bpl _sn                         ; (only while rising: falling stays falling)
        jsr fw_drag
        sta fp_vy,y
_sn:    iny
        dec fw_n
        bne _s
        jmp _next

; A = v - v / 8 (signed)
fw_drag:
        sta fw_g
        cmp #$80
        ror a
        cmp #$80
        ror a
        cmp #$80
        ror a
        eor #$ff
        sec
        adc fw_g
        rts

; fw_tmp = A sign-extended
fw_sext:
        sta fw_tmp
        lda #0
        bit fw_tmp
        bpl +
        lda #$ff
+       sta fw_tmp+1
        rts

; burst X's colours from its life: the glow its colour * L, the core from white down to
; the glow (L = fw_t * 4 / 256)
fw_fade:
        lda fw_t,x
        cmp #64
        lda #255
        bcs +
        lda fw_t,x
        asl a
        asl a
+       sta fw_l
        lda fw_col,x                    ; its colour: fw_rgb + 3 * fw_col
        sta fw_k
        asl a
        adc fw_k
        tay
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        ldx #0
_c:     lda fw_rgb,y                    ; glow: the board's colour + (colour - board) * L
        sec                             ; (so a spark fades into the board, not to black)
        sbc fw_board,x
        sta MULTINA
        lda fw_l
        sta MULTINB
        lda MULTOUT+1
        clc
        adc fw_board,x
        sta fw_glow,x
        sta fw_g
        eor #$ff                        ; core: glow + (255 - glow) * L
        sta MULTINA
        lda MULTOUT+1
        clc
        adc fw_g
        sta fw_core,x
        iny
        inx
        cpx #3
        bne _c
        lda #<fw_core
        ldy #>fw_core
        jsr fw_set_core
        lda #<fw_glow
        ldy #>fw_glow
        jmp fw_set_glow
fw_core:        .fill 3
fw_glow:        .fill 3

; burst fw_b's core / glow (or both) entries from the 3 bytes at A/Y
fw_set_both:
        pha
        phy
        jsr fw_set_core
        ply
        pla
fw_set_glow:
        sec
        bra fw_set
fw_set_core:
        clc
fw_set: sta gp0
        sty gp0+1
        lda fw_b
        rol a                           ; FW_PAL + 2b (+ 1: the glow)
        clc
        adc #FW_PAL
        pha
        ldy #2
-       lda (gp0),y
        sta pal_rgb,y
        dey
        bpl -
        ply
        jmp pal_put

;---------------------------------------------------------------------------------------
; the rockets and sparks as RRB objects (final_draw, after the helmets: they take the
; slots that are left; a spark that finds none is not drawn)
fw_draw:
        lda #1
        sta obj_h
        lda #0
        sta obj_flip
        sta obj_force
        ldx #0
_b:     stx fw_b
        lda fw_state,x
        beq _next
        cmp #1
        bne _sp
        lda fw_rxl,x                    ; the rocket: an ember
        sta fw_tmp
        lda fw_rxh,x
        sta fw_tmp+1
        lda fw_ryl,x
        ldy fw_ryh,x
        jsr fw_at
        txa
        asl a
        ora #1
        jsr fw_obj
        bra _next
_sp:    lda fw_first,x
        sta fw_i
        lda #FW_SPARKS
        sta fw_n
_s:     ldy fw_i
        ldx fw_b
        lda fw_t,x                      ; at the end they twinkle
        cmp #20
        bcs +
        tya
        eor frame_count
        and #1
        bne _sn
+       lda fp_xl,y
        sta fw_tmp
        lda fp_xh,y
        sta fw_tmp+1
        lda fp_yl,y
        pha
        lda fp_yh,y
        tay
        pla
        jsr fw_at
        ldx fw_b
        txa                             ; a spark while young, then an ember
        asl a
        ldy fw_t,x
        cpy #FW_LIFE - 36
        bcs +
        ora #1
+       jsr fw_obj
_sn:    inc fw_i
        dec fw_n
        bne _s
_next:  ldx fw_b
        inx
        cpx #FW_BURSTS
        bne _b
        rts

; obj_x = fw_tmp / 16, obj_y = A/Y / 16 (signed)
fw_at:
        sta obj_y
        sty obj_y+1
        ldy #4
-       lda fw_tmp+1
        cmp #$80
        ror fw_tmp+1
        ror fw_tmp
        lda obj_y+1
        cmp #$80
        ror obj_y+1
        ror obj_y
        dey
        bne -
        lda fw_tmp
        sta obj_x
        lda fw_tmp+1
        sta obj_x+1
        rts

; draw frame A at obj_x / obj_y
fw_obj:
        sta fw_k                        ; FW_CHAR0 + frame * 3
        asl a
        adc fw_k
        clc
        adc #<FW_CHAR0
        sta obj_char
        lda #>FW_CHAR0
        adc #0
        sta obj_char+1
        jmp vid_obj

fw_first:
        .for b in range(FW_BURSTS)
        .byte b * FW_SPARKS
        .endfor

; directions: three sizes (outer speed s), 12 outer sparks every 30 degrees, 4 inner ones
; at half speed in between
FW_SIZES        = [24, 30, 36]
fw_dx:
        .for s in FW_SIZES
        .for k in range(12)
        .char round(cos(rad(k * 30.0)) * s * 2)
        .endfor
        .for k in range(4)
        .char round(cos(rad(45.0 + k * 90.0)) * s)
        .endfor
        .endfor
fw_dy:
        .for s in FW_SIZES
        .for k in range(12)
        .char round(sin(rad(k * 30.0)) * s)
        .endfor
        .for k in range(4)
        .char round(sin(rad(45.0 + k * 90.0)) * s / 2)
        .endfor
        .endfor

fw_board:       .byte 14, 20, 44        ; the board (fixed colour 2): every colour is above it
fw_rocket_rgb:  .byte 255, 200, 130
fw_rgb:         .byte 255, 70, 50       ; red
                .byte 255, 210, 60      ; gold
                .byte 90, 255, 100      ; green
                .byte 80, 220, 255      ; cyan
                .byte 100, 130, 255     ; blue
                .byte 220, 100, 255     ; purple
                .byte 255, 255, 255     ; white
                .byte 255, 140, 50      ; orange

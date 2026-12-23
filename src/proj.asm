;=======================================================================================
; proj.asm - world (1/16 yard) to screen, the same projection tools/art.py draws the field
; with:
;   line  = 30 + (Y * 45) >> 8
;   scale = (236 + (Y * 6) >> 8) / 256
;   x     = 1056 + (X - 960) * scale            (field picture x)
;
;   proj      pj_x, pj_y (signed words) -> pj_px (picture x), pj_line (field line),
;             pj_sx = pj_px - cam_x (screen x), all signed words
;=======================================================================================
pj_x:           .word 0
pj_y:           .word 0
pj_px:          .word 0
pj_line:        .word 0
pj_sx:          .word 0

proj:
        ; line = 30 + (Y * 45) >> 8
        lda pj_y
        sta tmp4
        lda pj_y+1
        sta tmp4+1
        lda #45
        sta tmp5
        lda #0
        sta tmp5+1
        jsr smul16
        clc
        lda MULTOUT+1
        adc #30
        sta pj_line
        lda MULTOUT+2
        adc #0
        sta pj_line+1
        ; s = 236 + (Y * 6) >> 8
        lda #6
        sta tmp5
        jsr smul16
        clc
        lda MULTOUT+1
        adc #236
        sta tmp5
        lda MULTOUT+2
        adc #0
        sta tmp5+1
        ; (X - 960) * s >> 8
        sec
        lda pj_x
        sbc #<960
        sta tmp4
        lda pj_x+1
        sbc #>960
        sta tmp4+1
        jsr smul16
        clc
        lda MULTOUT+1
        adc #<1056
        sta pj_px
        lda MULTOUT+2
        adc #>1056
        sta pj_px+1
        sec
        lda pj_px
        sbc cam_x
        sta pj_sx
        lda pj_px+1
        sbc cam_x+1
        sta pj_sx+1
        rts

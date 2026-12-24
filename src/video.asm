;=======================================================================================
; video.asm - 640x200, 256 colours, RRB: a sideways-scrolling full-colour field under any
; number of software sprites drawn by the VIC-IV, plus a 2-row scoreboard.
;
; Screen: 25 rows of ROW_CELLS 16-bit cells (H640, CHR16 + FCLRHI). Each row:
;   field rows (0..22):  81 field characters (one more than the screen, for the scroll)
;   HUD rows (23, 24):   GOTOX fine + 80 glyph characters (the GOTOX undoes the scroll)
;   then SLOTS slots:    GOTOX x + 2 characters (a sprite row 16 px wide), or empty
;                        (GOTOX 640 and blank characters)
;   then the terminator: GOTOX 640 + a blank character. The VIC-IV shows each raster line
;                        only up to the last pixel painted, then the background colour, so
;                        a full row (last slot a sprite mid-screen) went black from there
;                        to the right edge on hardware.
; The field is a map of character numbers (gen FMAP, 264 x 23, row by row) in chip RAM;
; each frame 23 DMA copies put the visible 81 columns of each row into the back buffer.
; The fine scroll is the text start (TEXTXPOS = $50 - (cam_x & 7)), changed in the same
; frame IRQ as the buffer flip.
;
; Sprites: a frame is stored column by column with a blank character above and below each
; column (gen/assets.asm), so an object at any pixel Y is GOTOX + the GOTOX Y-offset
; (screen byte 1 bits 5-7) on each of the (h + 1) rows it touches: the VIC-IV reads the
; character's lower lines and carries on into the next character in memory.
;
;   vid_init        mode, palette, glyphs, templates, tiles + map into chip RAM
;   vid_begin       start a frame in the back buffer for cam_x
;   vid_obj         one sprite: obj_x (signed screen x of its left edge), obj_y (signed
;                   screen line of its top), obj_char (first character of the frame),
;                   obj_h (character rows: 1-3), obj_flip ($40 = mirrored), obj_force (1 =
;                   take the row's last slot when it is full)
;   vid_flip        show the back buffer at the next frame IRQ
;   vid_irq         frame IRQ hook part: the requested flip and fine scroll
;   hud_at / hud_putc / hud_puts / hud_fill / hud_clear_row   scoreboard text
;=======================================================================================

PF_ROWS         = FIELD_ROWS            ; 23 field rows on screen
HUD_ROWS        = 2
SCR_ROWS        = PF_ROWS + HUD_ROWS
        .cerror SCR_ROWS != 25, "25 rows expected"
SLOTS           = 24
BG_CELLS        = 81
TERM_CELLS      = 2                     ; GOTOX 640 + blank at the end of every row
ROW_CELLS       = BG_CELLS + SLOTS * 3 + TERM_CELLS
ROW_BYTES       = ROW_CELLS * 2
SLOT0_OFF       = BG_CELLS * 2
MAP_ROW_BYTES   = FIELD_COLS * 2
CAM_MAX         = FIELD_COLS * 8 - 640
        .cerror ROW_CELLS > 255, "CHRCOUNT is set from 8 bits"
        .cerror SLOTS * 6 + TERM_CELLS * 2 > 255, "the slots of a row are written with Z indexing"
        .cerror SCR_ROWS * ROW_BYTES > $2000, "a screen buffer is 8 KB"

SCR0            = $10000                ; screen buffers (bank 1)
SCR1            = $12000
TPL             = $14000                ; screen template (25 rows)
TPLC            = $16000                ; colour template (25 rows)
SPR_CHIP        = $18000                ; sprite characters: the home kit, the away kit (gen KITS),
MISC_CHIP       = SPR_CHIP + 2 * KIT_BYTES ; then the misc frames (gen SPRCHR)
GLYPH_CHIP      = MISC_CHIP + SPRCHR_BYTES ; 96 HUD glyphs ($FF pixels take the cell colour)
MAP_CHIP        = $5C000                ; field map (character numbers)
        .cerror GLYPH_CHIP & 63, "glyphs must be 64-byte aligned"
        .cerror GLYPH_CHIP + 96 * 64 > $1F800, "sprite chars + glyphs run into colour RAM"
        .cerror TILE_CHIP + TILE_BYTES > MAP_CHIP, "field tiles run into the map"
        .cerror MAP_CHIP + MAP_BYTES > $60000, "map past chip RAM"
COL0            = $1000                 ; colour RAM offsets of the two buffers
COL1            = $3000
SPR_CHAR0       = SPR_CHIP / 64
GLYPH_CHAR0     = GLYPH_CHIP / 64
BLANK_CHAR      = SPR_CHAR0             ; the first character of frame 0 is blank
MISC_CHAR0      = MISC_CHIP / 64
OVL_CHAR0       = OVL_CHIP / 64           ; banner tiles / staged referee frames
        .cerror MISC_CHIP & 63, "misc frames must be 64-byte aligned"
HUD_PAPER       = 2                     ; panel colour of the glyphs

obj_x:          .word 0
obj_y:          .word 0
obj_char:       .word 0
obj_h:          .byte 3
obj_flip:       .byte 0
obj_force:      .byte 0
cam_x:          .word 0
vid_back:       .byte 1                 ; buffer being drawn
vid_fine:       .byte 0                 ; cam_x & 7 of the frame being drawn
l_vid_req:      .byte 0                 ; 0 none, 1 show 0, 2 show 1
l_vid_tx:       .byte $50               ; text start to show with it
l_vid_used:     .fill PF_ROWS
hud_col:        .byte 0
hud_row:        .byte 0
hud_ink:        .byte 1

l_row_lo:       .byte <(range(SCR_ROWS) * ROW_BYTES)
l_row_hi:       .byte >(range(SCR_ROWS) * ROW_BYTES)
l_map_lo:       .fill PF_ROWS           ; each field row's start in the map (vid_set_map)
l_map_hi:       .fill PF_ROWS
l_map_bk:       .fill PF_ROWS
l_slot_lo:      .byte <(range(SLOTS) * 6 + SLOT0_OFF)
l_slot_hi:      .byte >(range(SLOTS) * 6 + SLOT0_OFF)
l_scr_bank:     .byte `SCR0, `SCR1
l_scr_hi:       .byte >SCR0, >SCR1
l_col_hi:       .byte >COL0, >COL1

; DMA job for the templates and map rows (F018B, enhanced)
vdma:
        .byte DMAOPT_F018B
        .byte DMAOPT_SRC_MB
vdma_smb:
        .byte 0
        .byte DMAOPT_DST_MB
vdma_dmb:
        .byte 0
        .byte DMAOPT_END
vdma_cmd:
        .byte DMACMD_COPY
vdma_cnt:
        .word 0
vdma_src:
        .word 0
vdma_sbk:
        .byte 0
vdma_dst:
        .word 0
vdma_dbk:
        .byte 0
        .byte 0
        .word 0

vdma_go:
        #DMA_RUN vdma
        rts

;---------------------------------------------------------------------------------------
vid_init:
        lda #$47
        sta VIC4_KEY
        lda #$53
        sta VIC4_KEY
        lda #$80
        trb VIC4_HOTREG
        lda #0
        sta BORDERCOL
        sta BACKCOL
        sta $D070                       ; palette bank 0 edited and shown
        jsr vid_palette
        jsr vid_glyphs
        jsr vid_templates
        lda VIC3_CTRL                   ; H640, keep 40 MHz; no V400, no attributes
        and #%01000000
        ora #%10000000
        sta VIC3_CTRL
        lda VIC4_CTRL                   ; CHR16 + FCLRHI (keep VFAST)
        and #%01000000
        ora #%00000101
        sta VIC4_CTRL
        lda #<ROW_BYTES
        sta VIC4_LINESTEP
        lda #>ROW_BYTES
        sta VIC4_LINESTEP+1
        lda #ROW_CELLS
        sta VIC4_CHRCOUNT
        lda VIC4_TEXTYPOS               ; the text start as the ROM left it
        sta vid_ty0
        lda VIC4_TEXTYPOS+1
        and #$0f
        sta vid_ty0+1
        jsr vid_apply_mode
        lda #SCR_ROWS
        sta VIC4_DISPROWS
        lda #$50
        sta VIC4_TEXTXPOS
        sta VIC4_SDBDRWD
        jsr vid_map_field
        lda #0
        sta vid_back
        jsr vid_begin
        lda #0
        jsr l_vid_show
        lda #1
        sta vid_back
        rts

;---------------------------------------------------------------------------------------
; Raster time. A row of 153 tokens takes ~2450 of the 2592 cycles the VIC-IV has to draw a
; raster line, and the first line of each text row also copies its 306 screen bytes: that line
; overran, and real hardware showed a black line across each text row (mode 0). DBLRR ($D051
; bit 6) fills the raster buffer on every 2nd physical line only, giving each render 2 lines
; of time; CHRYSCL ($D05B) must then be 0, because the core moves to a character's next pixel
; row once every CHRYSCL + 1 fetches (with the usual 1 the rows came out stretched on hardware).
; V200 + DBLRR + CHRYSCL 0 (mode 1) repeated one text row on hardware, where the core's 200-line
; pixel-row count starts partway down the screen. NORRDEL ($D051 bit 7, set at reset) must be
; clear: with it the render writes the buffer half the next line is showing, from xcounter 719,
; and the beam passes the left part of the screen before the RRB slots (painted after the 81
; field characters) get there, so the first line of each DBLRR pair lost those sprite pixels
; and the players had stripes on hardware. Clear, the render goes into the other half, shown one
; fetch (2 lines) later. The other modes are candidates still to be tried on hardware: F7 steps
; through them (vid_mode_key; the border stays black, the names are the marker colours they
; had during the hardware tests):
;   0 black   V200                          (one black line a row)
;   1 white   V200 + DBLRR + CHRYSCL 0       (one row repeated)
;   2 red     as 1, text start 1 line lower
;   3 cyan    V400 + DBLRR + CHRYSCL 0       (Xemu takes this combination for V200)
;   4 yellow  as 3, text start 1 line lower
; Hot registers are off, so none of these registers is recalculated.
        .weak
VID_MODE_DEFAULT = 3
        .endweak
VID_MODES       = 5
vid_mode:       .byte VID_MODE_DEFAULT
vid_ty0:        .word 0
l_vm_v400:      .byte 0, 0, 0, 8, 8         ; $D031 bit 3
l_vm_d051:      .byte $80, $40, $40, $40, $40 ; NORRDEL as reset; DBLRR, NORRDEL clear
l_vm_chry:      .byte 1, 0, 0, 0, 0
l_vm_ty:        .byte 0, 0, 1, 0, 1
l_vm_border:    .byte 0, 0, 0, 0, 0           ; black in every mode (was the mode's marker colour)

vid_apply_mode:
        ldx vid_mode
        lda VIC3_CTRL
        and #%11110111
        ora l_vm_v400,x
        sta VIC3_CTRL
        lda l_vm_d051,x
        sta VIC4_RRBCTRL
        lda l_vm_chry,x
        sta VIC4_CHRYSCL
        clc
        lda vid_ty0
        adc l_vm_ty,x
        sta VIC4_TEXTYPOS
        lda vid_ty0+1
        adc #0
        sta tmp0
        lda VIC4_TEXTYPOS+1
        and #$f0
        ora tmp0
        sta VIC4_TEXTYPOS+1
        lda l_vm_border,x
        sta BORDERCOL
        rts

; once a frame: F7 steps to the next video mode
vid_mode_key:
        lda key_new
        and #KEY_F7
        beq l_vmk_out
        ldx vid_mode
        inx
        cpx #VID_MODES
        bcc l_vmk_set
        ldx #0
l_vmk_set:
        stx vid_mode
        jmp vid_apply_mode
l_vmk_out:
        rts

; the palette from gen/palette.asm (nibble-swapped for the VIC-IV)
vid_palette:
        ldx #0
-       lda palette_rgb,x
        jsr l_nswap
        sta $D100,x
        lda palette_rgb+256,x
        jsr l_nswap
        sta $D200,x
        lda palette_rgb+512,x
        jsr l_nswap
        sta $D300,x
        inx
        bne -
        rts
l_nswap:                                ; each asl/adc/rol rotates left by 2 bits
        asl a
        adc #$80
        rol a
        asl a
        adc #$80
        rol a
        rts

; HUD glyphs from font8: ink pixels $FF (the cell's colour-RAM colour), paper HUD_PAPER
vid_glyphs:
        lda #<GLYPH_CHIP
        sta vptr0
        lda #>GLYPH_CHIP
        sta vptr0+1
        lda #`GLYPH_CHIP
        sta vptr0+2
        lda #0
        sta vptr0+3
        lda #<font8
        sta gp0
        lda #>font8
        sta gp0+1
l_vg_byte:
        ldy #0
        lda (gp0),y
        sta tmp0
        ldz #0
-       asl tmp0
        lda #HUD_PAPER
        bcc +
        lda #$ff
+       sta [vptr0],z
        inz
        cpz #8
        bne -
        ldz #0
        clc
        lda vptr0
        adc #8
        sta vptr0
        bcc +
        inc vptr0+1
+       inw gp0
        lda gp0
        cmp #<(font8 + 768)
        bne l_vg_byte
        lda gp0+1
        cmp #>(font8 + 768)
        bne l_vg_byte
        rts

; build the screen and colour templates
vid_templates:
        lda #<TPL
        sta vptr0
        lda #>TPL
        sta vptr0+1
        lda #`TPL
        sta vptr0+2
        lda #0
        sta vptr0+3
        lda #<TPLC
        sta vptr1
        lda #>TPLC
        sta vptr1+1
        lda #`TPLC
        sta vptr1+2
        lda #0
        sta vptr1+3
        sta gp1                         ; row
l_vt_row:
        ldz #0
        lda gp1
        cmp #PF_ROWS
        bcc l_vt_field
        ; HUD row: GOTOX 0 (fine scroll patched per frame), 80 spaces in white
        lda #0
        sta [vptr0],z
        lda #$10
        sta [vptr1],z
        inz
        lda #0
        sta [vptr0],z
        sta [vptr1],z
        inz
        ldx #80
-       lda #<GLYPH_CHAR0
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda #>GLYPH_CHAR0
        sta [vptr0],z
        lda #1
        sta [vptr1],z
        inz
        dex
        bne -
        bra l_vt_slots
l_vt_field:
        ; field row: blank characters (the map is copied over them each frame)
        ldx #BG_CELLS
-       lda #<BLANK_CHAR
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda #>BLANK_CHAR
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        dex
        bne -
l_vt_slots:
        jsr l_vt_step                   ; (past the 162 background bytes: Z starts again)
        ldx #SLOTS
-       lda #<640
        sta [vptr0],z
        lda #$90
        sta [vptr1],z
        inz
        lda #>640
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        ldy #2
l_vt_blank:
        lda #<BLANK_CHAR
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda #>BLANK_CHAR
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        dey
        bne l_vt_blank
        dex
        bne -
        ; the terminator: GOTOX 640 + a blank character, so the last pixel painted is always
        ; off the right edge (the VIC-IV shows each line only up to the last pixel painted)
        lda #<640
        sta [vptr0],z
        lda #$90
        sta [vptr1],z
        inz
        lda #>640
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda #<BLANK_CHAR
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda #>BLANK_CHAR
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        jsr l_vt_step
        inc gp1
        lda gp1
        cmp #SCR_ROWS
        beq +
        jmp l_vt_row
+       rts
        .cerror (TPL & $ff) || (TPLC & $ff), "templates must be page aligned"

;---------------------------------------------------------------------------------------
; vid_begin: the back buffer for cam_x
vid_begin:
        lda cam_x
        and #7
        sta vid_fine
        lda cam_x+1                     ; c0 * 2 = (cam_x >> 3) * 2 = (cam_x & ~7) >> 2
        sta tmp1
        lda cam_x
        and #$f8
        lsr tmp1
        ror a
        lsr tmp1
        ror a
        sta tmp0                        ; tmp0/tmp1 = column byte offset in a map row
        lda #0
        sta vdma_smb
        sta vdma_dmb
        ; whole screen from the template
        lda #<TPL
        sta vdma_src
        lda #>TPL
        sta vdma_src+1
        lda #`TPL
        sta vdma_sbk
        ldx vid_back
        lda #0
        sta vdma_dst
        lda l_scr_hi,x
        sta vdma_dst+1
        lda l_scr_bank,x
        sta vdma_dbk
        lda #<(SCR_ROWS * ROW_BYTES)
        sta vdma_cnt
        lda #>(SCR_ROWS * ROW_BYTES)
        sta vdma_cnt+1
        jsr vdma_go
        ; field rows from the map
        lda #<(BG_CELLS * 2)
        sta vdma_cnt
        lda #0
        sta vdma_cnt+1
        ldy #0
l_vb_row:
        clc
        lda l_map_lo,y
        adc tmp0
        sta vdma_src
        lda l_map_hi,y
        adc tmp1
        sta vdma_src+1
        lda l_map_bk,y
        adc #0
        sta vdma_sbk
        ldx vid_back
        clc
        lda l_row_lo,y
        sta vdma_dst
        lda l_row_hi,y
        adc l_scr_hi,x
        sta vdma_dst+1
        lda l_scr_bank,x
        sta vdma_dbk
        jsr vdma_go
        iny
        cpy #PF_ROWS
        bne l_vb_row
        ; colour RAM
        lda #<TPLC
        sta vdma_src
        lda #>TPLC
        sta vdma_src+1
        lda #`TPLC
        sta vdma_sbk
        lda #$ff
        sta vdma_dmb
        ldx vid_back
        lda #0
        sta vdma_dst
        lda l_col_hi,x
        sta vdma_dst+1
        lda #$08
        sta vdma_dbk
        lda #<(SCR_ROWS * ROW_BYTES)
        sta vdma_cnt
        lda #>(SCR_ROWS * ROW_BYTES)
        sta vdma_cnt+1
        jsr vdma_go
        lda #0
        sta vdma_dmb
        ; HUD rows: GOTOX fine keeps them still while the field scrolls
        ldx vid_back
        ldy #PF_ROWS
-       lda l_row_lo,y
        sta vptr0
        lda l_row_hi,y
        clc
        adc l_scr_hi,x
        sta vptr0+1
        lda l_scr_bank,x
        sta vptr0+2
        lda #0
        sta vptr0+3
        ldz #0
        lda vid_fine
        sta [vptr0],z
        iny
        cpy #SCR_ROWS
        bne -
        ; no slots used, no overlay text lifted over the sprites
        lda #0
        ldx #PF_ROWS - 1
-       sta l_vid_used,x
        sta ovt_off,x
        dex
        bpl -
        rts

; the template pointers vptr0 / vptr1 += Z; Z = 0
l_vt_step:
        tza
        clc
        adc vptr0
        sta vptr0
        sta vptr1
        lda vptr0+1
        adc #0
        sta vptr0+1
        clc                             ; the colour template is TPLC - TPL further on
        adc #>(TPLC - TPL)
        sta vptr1+1
        ldz #0
        rts

;---------------------------------------------------------------------------------------
; vid_obj: one sprite (see the header)
vid_obj:
        clc                             ; GOTOX = x + fine, 0..647
        lda obj_x
        adc vid_fine
        sta gp3+1
        lda obj_x+1
        adc #0
        bmi l_vo_out                    ; off the left edge
        sta tmp4+1
        cmp #>648
        bcc +
        bne l_vo_out
        lda gp3+1
        cmp #<648
        bcs l_vo_out
+       lda gp3+1
        sta tmp4
        lda obj_y
        and #7
        sta tmp0                        ; f
        lda obj_y+1                     ; R = y >> 3 (signed)
        sta tmp2
        lda obj_y
        sta tmp1
        ldx #3
-       lda tmp2
        cmp #$80
        ror tmp2
        ror tmp1
        dex
        bne -
        lda tmp0
        beq l_vo_even
        lda obj_h
        inc a
        sta tmp3                        ; rows = h + 1
        lda #0
        sta gp2                         ; character offset in the column
        lda #8
        sec
        sbc tmp0
        asl a
        asl a
        asl a
        asl a
        asl a
        sta gp2+1                       ; Y-offset bits
        bra l_vo_rows
l_vo_even:
        lda obj_h
        sta tmp3
        lda #1
        sta gp2
        lda #0
        sta gp2+1
l_vo_rows:
        lda obj_h                       ; column stride = h + 1
        inc a
        sta gp3
l_vo_row:
        lda tmp2                        ; a field row of the screen?
        bne l_vo_next
        lda tmp1
        cmp #PF_ROWS
        bcs l_vo_next
        jsr l_vo_put
l_vo_next:
        inc gp2
        inc tmp1
        bne +
        inc tmp2
+       dec tmp3
        bne l_vo_row
l_vo_out:
        rts

; one slot in row tmp1: GOTOX tmp4 | Y-offset, then the two column characters
l_vo_put:
        ldx tmp1
        ldy l_vid_used,x
        cpy #SLOTS
        bcc +
        lda obj_force
        beq l_vp_out
        ldy #SLOTS - 1
        bra ++
+       inc l_vid_used,x
+       clc
        lda l_row_lo,x
        adc l_slot_lo,y
        sta vptr0
        sta vptr1
        lda l_row_hi,x
        adc l_slot_hi,y
        sta tmp5                        ; offset high byte
        ldx vid_back
        clc
        adc l_scr_hi,x
        sta vptr0+1
        lda l_scr_bank,x
        sta vptr0+2
        lda #0
        sta vptr0+3
        lda tmp5
        clc
        adc l_col_hi,x
        sta vptr1+1
        lda #$f8
        sta vptr1+2
        lda #$0f
        sta vptr1+3
        ldz #0
        lda tmp4
        sta [vptr0],z
        lda #$90
        sta [vptr1],z
        inz
        lda tmp4+1
        and #3
        ora gp2+1
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        ; characters: left column first (right first when mirrored)
        clc
        lda obj_char
        adc gp2
        sta tmp6
        lda obj_char+1
        adc #0
        sta tmp6+1
        clc
        lda tmp6
        adc gp3
        sta tmp7
        lda tmp6+1
        adc #0
        sta tmp7+1
        lda obj_flip
        beq +
        lda tmp6                        ; swap
        ldx tmp7
        sta tmp7
        stx tmp6
        lda tmp6+1
        ldx tmp7+1
        sta tmp7+1
        stx tmp6+1
+       lda tmp6
        sta [vptr0],z
        lda obj_flip
        sta [vptr1],z
        inz
        lda tmp6+1
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda tmp7
        sta [vptr0],z
        lda obj_flip
        sta [vptr1],z
        inz
        lda tmp7+1
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        ldz #0
l_vp_out:
        rts

;---------------------------------------------------------------------------------------
vid_flip:
        lda #$50
        sec
        sbc vid_fine
        sta l_vid_tx
        lda vid_back
        inc a
        sta l_vid_req
        lda vid_back
        eor #1
        sta vid_back
        rts

vid_irq:
        lda l_vid_req
        beq +
        dec a
        jsr l_vid_show
        lda l_vid_tx
        sta VIC4_TEXTXPOS
        lda #0
        sta l_vid_req
+       rts

; A = buffer to show
l_vid_show:
        tax
        lda #0
        sta VIC4_COLPTR
        lda l_col_hi,x
        sta VIC4_COLPTR+1
        lda #0
        sta VIC4_SCRNPTR
        lda l_scr_hi,x
        sta VIC4_SCRNPTR+1
        lda l_scr_bank,x
        sta VIC4_SCRNPTR+2
        lda #0
        sta VIC4_SCRNPTR+3
        rts

;---------------------------------------------------------------------------------------
; the map the field rows are copied from (at MAP_CHIP): the field (264 columns) or the
; title picture (81 columns)
vid_map_field:
        lda #<MAP_ROW_BYTES
        ldx #>MAP_ROW_BYTES
        bra vid_set_map
vid_map_title:
        lda #<TMAP_ROW_BYTES
        ldx #>TMAP_ROW_BYTES
vid_set_map:
        sta gp0
        stx gp0+1
        lda #<MAP_CHIP
        sta tmp0
        lda #>MAP_CHIP
        sta tmp1
        lda #`MAP_CHIP
        sta tmp2
        ldy #0
-       lda tmp0
        sta l_map_lo,y
        lda tmp1
        sta l_map_hi,y
        lda tmp2
        sta l_map_bk,y
        clc
        lda tmp0
        adc gp0
        sta tmp0
        lda tmp1
        adc gp0+1
        sta tmp1
        bcc +
        inc tmp2
+       iny
        cpy #PF_ROWS
        bne -
        rts

;---------------------------------------------------------------------------------------
; overlay text: HUD glyphs written over the field rows of the back buffer, after vid_begin
; (and after the sprites, which still draw over it unless ovt_lift moved the row's text
; columns above them). ovt_at (X = column 0..80, Y = row 0..22), ovt_ink, ovt_putc
; (A = ASCII), ovt_puts (A/Y), ovt_fill (A = char, X = count)
ovt_col:        .byte 0
ovt_row:        .byte 0
ovt_ink:        .byte 1
ovt_off:        .fill PF_ROWS           ; per row: cell = column + this (ovt_lift)
ol_col:         .byte 0
ol_w:           .byte 0
ol_row:         .byte 0
ol_k:           .byte 0
ol_j:           .byte 0
ol_x0:          .word 0
ol_x1:          .word 0

; ovt_lift: after the sprites, before writing the text: field row Y's overlay columns
; X .. X+A-1 are drawn over the sprites. The row's sprite slots wholly behind those columns
; are dropped and the rest packed; then GOTOX (column * 8: a background column's place)
; and the A text cells follow them in the slot area, and ovt_putc writes there. Old slots
; past the text become GOTOX 640 (nothing). A row still too full loses its last slots.
ovt_lift:
        cpy #PF_ROWS
        bcc +
        rts
+       sty ol_row
        stx ol_col
        sta ol_w
        lda #0
        sta ol_x0+1
        sta ol_x1+1
        stx ol_x0
        clc
        txa
        adc ol_w
        sta ol_x1
        ldx #3
-       asl ol_x0
        rol ol_x0+1
        asl ol_x1
        rol ol_x1+1
        dex
        bne -
        clc                             ; the row's slot 0
        lda l_row_lo,y
        adc #<SLOT0_OFF
        sta vptr0
        sta vptr1
        lda l_row_hi,y
        adc #>SLOT0_OFF
        sta tmp4
        jsr l_ovl_ptrs
        lda #0
        sta ol_k
        sta ol_j
_pk:    ldx ol_row
        lda ol_j
        cmp l_vid_used,x
        bcs _packed
        asl a                           ; Z = j * 6
        sta tmp0
        asl a
        clc
        adc tmp0
        sta tmp0
        taz
        lda [vptr0],z                   ; x = GOTOX bits 0-9
        sta tmp2
        inz
        lda [vptr0],z
        and #3
        sta tmp2+1
        cmp ol_x0+1                     ; behind the text: x >= x0 and x + 16 <= x1
        bcc _keep
        bne +
        lda tmp2
        cmp ol_x0
        bcc _keep
+       clc
        lda tmp2
        adc #16
        sta tmp2
        lda tmp2+1
        adc #0
        cmp ol_x1+1
        bcc _drop
        bne _keep
        lda ol_x1
        cmp tmp2
        bcs _drop
_keep:  lda ol_k                        ; slot j -> slot k (k <= j)
        asl a
        sta tmp1
        asl a
        clc
        adc tmp1
        sta tmp1
        ldx #6
-       ldz tmp0
        lda [vptr0],z
        pha
        lda [vptr1],z
        ldz tmp1
        sta [vptr1],z
        pla
        sta [vptr0],z
        inc tmp0
        inc tmp1
        dex
        bne -
        inc ol_k
_drop:  inc ol_j
        bra _pk
_packed:
        lda ol_k                        ; s = k * 3 cells, or the row's last cells
        sta tmp0
        asl a
        clc
        adc tmp0
        sta tmp0
        clc
        adc ol_w
        cmp #SLOTS * 3                  ; (s + w + 1 <= SLOTS * 3)
        bcc +
        sec
        lda #SLOTS * 3 - 1
        sbc ol_w
        sta tmp0
+       lda tmp0                        ; GOTOX at cell s
        asl a
        taz
        lda ol_x0
        sta [vptr0],z
        lda #$90
        sta [vptr1],z
        inz
        lda ol_x0+1
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        ldx ol_row                      ; old slot cells past the text: GOTOX 640
        lda l_vid_used,x
        sta tmp1
        asl a
        clc
        adc tmp1
        sta tmp1
        lda tmp0
        sec
        adc ol_w
        sta tmp2
-       lda tmp2
        cmp tmp1
        bcs +
        asl a
        taz
        lda #<640
        sta [vptr0],z
        lda #$90
        sta [vptr1],z
        inz
        lda #>640
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inc tmp2
        bra -
+       ldx ol_row                      ; column c -> cell BG_CELLS + s + 1 + (c - col)
        clc
        lda tmp0
        adc #BG_CELLS + 1
        sec
        sbc ol_col
        sta ovt_off,x
        lda #SLOTS                      ; no more sprites in this row
        sta l_vid_used,x
        ldz #0
        rts

ovt_at:
        stx ovt_col
        sty ovt_row
        rts

ovt_puts:
        sta gp0
        sty gp0+1
        ldy #0
-       lda (gp0),y
        beq +
        phy
        jsr ovt_putc
        ply
        iny
        bne -
+       rts

ovt_fill:
        stx tmp3
-       pha
        jsr ovt_putc
        pla
        dec tmp3
        bne -
        rts

ovt_putc:
        ldx ovt_col
        cpx #BG_CELLS
        bcs _out
        ldy ovt_row
        cpy #PF_ROWS
        bcs _out
        sec
        sbc #32
        bcs +
        lda #0
+       cmp #96
        bcc +
        lda #0
+       clc
        adc #<GLYPH_CHAR0
        sta tmp0
        lda #>GLYPH_CHAR0
        adc #0
        sta tmp1
        txa
        clc
        adc ovt_off,y                   ; (lifted over the sprites: ovt_lift)
        asl a
        sta tmp2
        lda #0
        rol a
        sta tmp4
        clc
        lda tmp2
        adc l_row_lo,y
        sta vptr0
        sta vptr1
        lda tmp4
        adc l_row_hi,y
        sta tmp4
        jsr l_ovl_ptrs
        lda tmp0
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda tmp1
        sta [vptr0],z
        lda ovt_ink
        sta [vptr1],z
        ldz #0
        inc ovt_col
_out:   rts

; vptr0 / vptr1 = the back buffer's screen / colour RAM at offset (vptr0 low, tmp4 high); Z = 0
l_ovl_ptrs:
        ldx vid_back
        clc
        lda tmp4
        adc l_scr_hi,x
        sta vptr0+1
        lda l_scr_bank,x
        sta vptr0+2
        lda #0
        sta vptr0+3
        clc
        lda tmp4
        adc l_col_hi,x
        sta vptr1+1
        lda #$f8
        sta vptr1+2
        lda #$0f
        sta vptr1+3
        ldz #0
        rts

;---------------------------------------------------------------------------------------
; the big banner (TOUCHDOWN! and so on): rows ovb_row.. of BANNER_ROWS, drawn in the sprite
; slots of those rows after everything else (the sprites of those rows give way to it):
; GOTOX to OVB_X, then BANNER_COLS characters with see-through 0 pixels over the field.
; The banner's tiles are at OVL_CHAR0 and its map in ovb_map (screens.asm loads them).
OVB_X           = (640 - BANNER_COLS * 8) / 2
        .cerror BANNER_COLS + 1 != SLOTS * 3, "the banner fills a row's sprite slots"
ovb_row:        .byte 8
ovb_map:        .fill BANNER_COLS * BANNER_ROWS

ovl_banner:
        lda #<ovb_map
        sta gp0
        lda #>ovb_map
        sta gp0+1
        lda ovb_row
        sta gp1
        lda #BANNER_ROWS
        sta gp1+1
_row:   ldy gp1
        clc
        lda l_row_lo,y
        adc #<SLOT0_OFF
        sta vptr0
        sta vptr1
        lda l_row_hi,y
        adc #>SLOT0_OFF
        sta tmp4
        jsr l_ovl_ptrs
        clc                             ; GOTOX (screen x + fine), see-through
        lda #<OVB_X
        adc vid_fine
        sta [vptr0],z
        lda #$90
        sta [vptr1],z
        inz
        lda #>OVB_X
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        ldy #0
-       lda (gp0),y
        clc
        adc #<OVL_CHAR0
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        lda #>OVL_CHAR0
        adc #0
        sta [vptr0],z
        lda #0
        sta [vptr1],z
        inz
        bne +                           ; (Z wraps after 128 cells: move the pointers on)
        inc vptr0+1
        inc vptr1+1
+       iny
        cpy #BANNER_COLS
        bne -
        ldz #0
        clc
        lda gp0
        adc #BANNER_COLS
        sta gp0
        bcc +
        inc gp0+1
+       inc gp1
        dec gp1+1
        bne _row
        rts

;---------------------------------------------------------------------------------------
; big_copy: bc_len (24-bit) bytes from ptr1 to ptr2 (28-bit), in 32 KB pieces
bc_len:         .fill 3

big_copy:
_l:     lda bc_len+2
        bne _piece
        lda bc_len+1
        cmp #$80
        bcs _piece
        sta tmp5+1                      ; the rest
        lda bc_len
        sta tmp5
        ora tmp5+1
        beq +
        jmp dma_copy_far
+       rts
_piece: lda #0
        sta tmp5
        lda #$80
        sta tmp5+1
        jsr dma_copy_far
        clc                             ; (dma_copy_far moves the pointers only when it
        lda ptr1+1                      ; splits)
        adc #$80
        sta ptr1+1
        bcc +
        inc ptr1+2
+       clc
        lda ptr2+1
        adc #$80
        sta ptr2+1
        bcc +
        inc ptr2+2
+       sec
        lda bc_len+1
        sbc #$80
        sta bc_len+1
        bcs _l
        dec bc_len+2
        bra _l

; attic ATTIC_x -> chip: macros keep the address splitting right
SET_PTR1 .macro addr
        lda #<\addr
        sta ptr1
        lda #>\addr
        sta ptr1+1
        lda #(\addr >> 16) & $ff
        sta ptr1+2
        lda #\addr >> 24
        sta ptr1+3
        .endm
SET_PTR2 .macro addr
        lda #<\addr
        sta ptr2
        lda #>\addr
        sta ptr2+1
        lda #(\addr >> 16) & $ff
        sta ptr2+2
        lda #\addr >> 24
        sta ptr2+3
        .endm
SET_LEN .macro n
        lda #<\n
        sta bc_len
        lda #>\n
        sta bc_len+1
        lda #(\n >> 16) & $ff
        sta bc_len+2
        .endm

; the field tiles and map (again, after the title picture used their space)
vid_load_field:
        #SET_PTR1 ATTIC_TILES
        #SET_PTR2 TILE_CHIP
        #SET_LEN TILE_BYTES
        jsr big_copy
        #SET_PTR1 ATTIC_MAP
        #SET_PTR2 MAP_CHIP
        #SET_LEN MAP_BYTES
        jsr big_copy
        jmp vid_map_field

; the title picture's tiles and map over the field's
vid_load_title:
        #SET_PTR1 ATTIC_TTILES
        #SET_PTR2 TILE_CHIP
        #SET_LEN TTILE_BYTES
        jsr big_copy
        #SET_PTR1 ATTIC_TMAP
        #SET_PTR2 MAP_CHIP
        #SET_LEN TMAP_BYTES
        jsr big_copy
        jmp vid_map_title

; playbook page A's tiles and map over the field's (ATTIC_BOOK + A * BOOK_STRIDE: the
; map, then the tiles at BOOK_MAP_SPACE); vid_load_field puts the field back
vid_load_book:
        .cerror BOOK_STRIDE != $20000, "vid_load_book steps the bank byte by 2"
        tax
        asl a
        sta gp0                         ; the page's bank offset
        lda book_tbytes_lo,x
        sta bc_len
        lda book_tbytes_hi,x
        sta bc_len+1
        lda book_tbytes_bk,x
        sta bc_len+2
        jsr _base
        lda #>BOOK_MAP_SPACE
        sta ptr1+1
        #SET_PTR2 TILE_CHIP
        jsr big_copy
        jsr _base
        #SET_PTR2 MAP_CHIP
        #SET_LEN TMAP_BYTES
        jsr big_copy
        jmp vid_map_title
_base:  #SET_PTR1 ATTIC_BOOK
        clc
        lda ptr1+2
        adc gp0
        sta ptr1+2
        rts

;---------------------------------------------------------------------------------------
; vid_load_assets: field tiles, map and sprite characters from attic into chip RAM
; (after rom_unprotect: the tiles start at $20000)
vid_load_assets:
        jsr vid_load_field
        #SET_PTR1 ATTIC_SPRCHR
        #SET_PTR2 MISC_CHIP
        #SET_LEN SPRCHR_BYTES
        jmp big_copy

;---------------------------------------------------------------------------------------
; scoreboard text: hud_at (X = column, Y = HUD row 0..1), hud_ink = colour,
; hud_putc (A = ASCII), hud_puts (A/Y = zero-terminated string), hud_fill (A = char,
; X = count), hud_clear_row (Y = HUD row)
hud_at:
        stx hud_col
        sty hud_row
        rts

hud_puts:
        sta gp0
        sty gp0+1
        ldy #0
-       lda (gp0),y
        beq +
        phy
        jsr hud_putc
        ply
        iny
        bne -
+       rts

hud_fill:
        stx tmp3
-       pha
        jsr hud_putc
        pla
        dec tmp3
        bne -
        rts

hud_clear_row:
        ldx #0
        jsr hud_at
        lda #' '
        ldx #80
        jmp hud_fill

hud_putc:
        ldx hud_col
        cpx #80
        bcs l_hp_out
        sec
        sbc #32
        bcs +
        lda #0
+       cmp #96
        bcc +
        lda #0
+       clc
        adc #<GLYPH_CHAR0
        sta tmp0
        lda #>GLYPH_CHAR0
        adc #0
        sta tmp1
        ; offset = (PF_ROWS + row) * ROW_BYTES + 2 + col * 2
        txa
        asl a
        sta tmp2
        lda #0
        rol a
        sta tmp4
        lda hud_row
        clc
        adc #PF_ROWS
        tay
        clc
        lda tmp2
        adc #2
        sta tmp2
        lda tmp4
        adc #0
        sta tmp4
        clc
        lda tmp2
        adc l_row_lo,y
        sta tmp2
        lda tmp4
        adc l_row_hi,y
        sta tmp4
        lda tmp2
        sta vptr0
        sta vptr1
        clc
        lda tmp4
        adc #>TPL
        sta vptr0+1
        lda #`TPL
        adc #0
        sta vptr0+2
        clc
        lda tmp4
        adc #>TPLC
        sta vptr1+1
        lda #`TPLC
        adc #0
        sta vptr1+2
        lda #0
        sta vptr0+3
        sta vptr1+3
        ldz #0
        lda tmp0
        sta [vptr0],z
        inz
        lda tmp1
        sta [vptr0],z
        lda hud_ink
        sta [vptr1],z
        ldz #0
        inc hud_col
l_hp_out:
        rts

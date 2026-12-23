;=======================================================================================
; screens.asm - the title picture, the options screen, team names and kits, palettes.
;
; The title is a picture (gen TTILE / TMAP) shown through the field's own RRB rows: its
; tiles and map are copied over the field's, and the field's are copied back when a game
; starts. The options are a panel of HUD glyphs over the dimmed picture, with a player of
; each chosen kit beside it. A team is a name (from team_names, or typed) and a kit (the
; colours: gen KITS). Left alone on the title for 30 seconds, a demo game starts.
;=======================================================================================

TEAMS_N         = 15
NAME_MAX        = 10
MR_PLAYERS      = 0                     ; the options, top to bottom
MR_HOME         = 1
MR_HOMEKIT      = 2
MR_AWAY         = 3
MR_AWAYKIT      = 4
MR_QLEN         = 5
MR_DIFF         = 6
MR_PEN          = 7
MR_FUMBLE       = 8
MR_CROWD        = 9
MR_START        = 10
MR_N            = 11
ATTRACT_FRAMES  = 1500                  ; the title's wait before the demo

team_sel:       .byte 0, 1              ; team_names index, or TEAMS_N = typed
team_kit:       .byte 0, 1
team_name:      .fill 2 * (NAME_MAX + 1)
team_abbr:      .fill 2 * 4
opt_diff:       .byte 1                 ; 0 rookie, 1 pro, 2 all-pro
opt_pen:        .byte 1
opt_fumble:     .byte 1
opt_crowd:      .byte 1
opt_row:        .byte MR_START
typ_team:       .byte $ff               ; team whose name is being typed ($ff none)
typ_len:        .byte 0
typ_armed:      .byte 0                 ; RETURN counts once fire has been let go
attract:        .byte 0                 ; 1: the demo from the title is running
att_save:       .byte 0, 0              ; (nplayers, qlen_i to put back after it)
title_t:        .word 0
kits_shown:     .byte $ff, $ff          ; kits now in sprite RAM

; team X's name / abbreviation -> A/Y
team_name_ptr:
        lda tn_off,x
        clc
        adc #<team_name
        pha
        lda #>team_name
        adc #0
        tay
        pla
        rts
team_abbr_ptr:
        txa
        asl a
        asl a
        clc
        adc #<team_abbr
        pha
        lda #>team_abbr
        adc #0
        tay
        pla
        rts
tn_off:         .byte 0, NAME_MAX + 1

; team X takes list name A (and that team's usual kit)
set_team:
        sta team_sel,x
        tay
        lda team_kit_def,y
        sta team_kit,x
        jsr kit_clash
        ldy team_sel,x
        lda team_names_lo,y
        sta gp0
        lda team_names_hi,y
        sta gp0+1
        ldy tn_off,x
        sty gp1
        ldy #0
-       lda (gp0),y
        phy
        pha
        tya
        clc
        adc gp1
        tay
        pla
        sta team_name,y
        ply
        iny
        cmp #0
        bne -
        jmp make_abbr

; the other team keeps a different kit than team X
kit_clash:
        txa
        eor #1
        tay
        lda team_kit,x
        cmp team_kit,y
        bne _out
        inc a
        cmp #KITS_N
        bcc +
        lda #0
+       sta team_kit,x
_out:   rts

; team X's abbreviation: the first three characters of its name, padded with spaces
make_abbr:
        txa
        asl a
        asl a
        sta gp1+1
        ldy tn_off,x
        sty gp1
        ldz #3
-       ldy gp1
        lda team_name,y
        bne +
        lda #' '
        bra ++
+       inc gp1
+       ldy gp1+1
        sta team_abbr,y
        inc gp1+1
        dez
        bne -
        ldy gp1+1
        lda #0
        sta team_abbr,y
        rts

;---------------------------------------------------------------------------------------
; palettes: the title's (16-183), dimmed for the options, the field's back, the kits
pal_rgb:        .fill 3                 ; pal_put: Y = entry
pal_put:
        lda pal_rgb
        jsr l_nswap
        sta $D100,y
        lda pal_rgb+1
        jsr l_nswap
        sta $D200,y
        lda pal_rgb+2
        jsr l_nswap
        sta $D300,y
        rts

; A = 0: the title picture's colours, 1: dimmed to 3/8
pal_title:
        sta gp2
        lda #<title_rgb
        sta gp0
        lda #>title_rgb
        sta gp0+1
        ldy #16
_e:     ldx #0
_c:     phy
        ldy #0
        lda (gp0),y
        ply
        ldz gp2
        beq +
        lsr a
        lsr a
        sta tmp0
        lsr a
        clc
        adc tmp0
+       sta pal_rgb,x
        inw gp0
        inx
        cpx #3
        bne _c
        jsr pal_put
        iny
        cpy #16 + 168
        bne _e
        ldz #0
        rts

; the kits of both teams: sprite characters, kit colours, end zones, scoreboard colours
apply_kits:
        ldx #0
_t:     lda team_kit,x
        cmp kits_shown,x
        beq _pal
        sta kits_shown,x
        phx
        asl a                           ; attic: ATTIC_KITS + (kit * 2 + side) * KIT_BYTES
        stx tmp0
        ora tmp0
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        lda #<KIT_BYTES
        sta MULTINB
        lda #>KIT_BYTES
        sta MULTINB+1
        lda #0
        sta MULTINB+2
        sta MULTINB+3
        clc
        lda MULTOUT
        adc #<ATTIC_KITS
        sta ptr1
        lda MULTOUT+1
        adc #>ATTIC_KITS
        sta ptr1+1
        lda MULTOUT+2
        adc #(ATTIC_KITS >> 16) & $ff
        sta ptr1+2
        lda #ATTIC_KITS >> 24
        sta ptr1+3
        lda #<SPR_CHIP
        ldy #>SPR_CHIP
        cpx #0
        beq +
        lda #<(SPR_CHIP + KIT_BYTES)
        ldy #>(SPR_CHIP + KIT_BYTES)
+       sta ptr2
        sty ptr2+1
        lda #`SPR_CHIP
        sta ptr2+2
        lda #0
        sta ptr2+3
        #SET_LEN KIT_BYTES
        jsr big_copy
        plx
_pal:   ; kit colours: kit_pal + kit * KIT_COLOURS * 3 -> PAL_HOME / PAL_AWAY
        lda team_kit,x
        sta MULTINA
        lda #0
        sta MULTINA+1
        lda #KIT_COLOURS * 3
        sta MULTINB
        lda #0
        sta MULTINB+1
        clc
        lda MULTOUT
        adc #<kit_pal
        sta gp0
        lda MULTOUT+1
        adc #>kit_pal
        sta gp0+1
        ldy #PAL_HOME
        cpx #0
        beq +
        ldy #PAL_AWAY
+       sty gp3
        lda #KIT_COLOURS
        sta gp3+1
_k:     phy
        ldy #0
        lda (gp0),y
        sta pal_rgb
        iny
        lda (gp0),y
        sta pal_rgb+1
        iny
        lda (gp0),y
        sta pal_rgb+2
        ply
        jsr pal_put
        clc
        lda gp0
        adc #3
        sta gp0
        bcc +
        inc gp0+1
+       iny
        dec gp3+1
        bne _k
        ; scoreboard colour: entry 9 / 10
        lda team_kit,x
        sta tmp0
        asl a
        adc tmp0
        tay
        lda kit_text,y
        sta pal_rgb
        lda kit_text+1,y
        sta pal_rgb+1
        lda kit_text+2,y
        sta pal_rgb+2
        txa
        clc
        adc #9
        tay
        jsr pal_put
        inx
        cpx #2
        beq +
        jmp _t
+       ; the end zones: the left one the home kit's colour toward white, the right one the away kit's
        lda #0
        sta ez_side
_zs:    ldx ez_side
        lda team_kit,x
        sta tmp0
        asl a
        adc tmp0
        sta gp2                         ; kit * 3
        ldx #0
_z:     ldy #0
-       phy
        tya
        clc
        adc gp2
        tay
        lda kit_ez,y                    ; c + (255 - c) * w / 256
        sta tmp0
        eor #$ff
        sta MULTINA
        lda ez_w,x
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        clc
        lda MULTOUT+1
        adc tmp0
        ply
        sta pal_rgb,y
        iny
        cpy #3
        bne -
        txa
        clc
        adc #PAL_EZ
        ldy ez_side
        beq +
        adc #8
+       tay
        jsr pal_put
        inx
        cpx #8
        bne _z
        inc ez_side
        lda ez_side
        cmp #2
        bne _zs
        jmp stage_helmets
ez_w:   .byte 0, 37, 73, 110, 146, 183, 219, 255
ez_side: .byte 0

;---------------------------------------------------------------------------------------
; the title
title_enter:
        lda #GS_TITLE
        sta gstate
        lda #0
        sta attract
        sta title_t
        sta title_t+1
        sta banner_t
        lda #$ff
        sta typ_team
        jsr vid_load_title
        lda #0
        jsr pal_title
        lda #<song_charge
        ldx #>song_charge
        jmp mus_play

gs_title:
        inc title_t
        bne +
        inc title_t+1
+       lda title_t+1
        cmp #>ATTRACT_FRAMES
        bcc +
        lda title_t
        cmp #<ATTRACT_FRAMES
        bcc +
        jmp attract_start
+       lda p_new
        ora p_new+1
        and #JOY_FIRE
        beq +
        lda #SFX_BLIP
        jsr sfx_play
        jmp options_enter
+       ; HUD: a blinking prompt and a line about the game
        ldy #0
        jsr hud_clear_row
        ldy #1
        jsr hud_clear_row
        lda frame_count
        and #$20
        beq +
        lda #7
        sta hud_ink
        ldx #31
        ldy #0
        jsr hud_at
        lda #<t_press
        ldy #>t_press
        jsr hud_puts
+       lda #8
        sta hud_ink
        ldx #6
        ldy #1
        jsr hud_at
        lda #<t_blurb
        ldy #>t_blurb
        jmp hud_puts

; a demo game, then back to the title
attract_start:
        lda nplayers
        sta att_save
        lda qlen_i
        sta att_save+1
        lda #0
        sta nplayers
        sta qlen_i
        lda #1
        sta attract
        jmp field_start

; the demo stops (fire, or its end): the options as they were, the title again
attract_stop:
        lda att_save
        sta nplayers
        lda att_save+1
        sta qlen_i
        jmp title_enter

;---------------------------------------------------------------------------------------
; the options
options_enter:
        lda #GS_OPTIONS
        sta gstate
        lda #MR_START
        sta opt_row
        lda #$ff
        sta typ_team
        lda #1
        jsr pal_title
        jsr apply_kits
; the decals' colours in the misc entries (field_start's vid_palette puts them back)
decal_colours:
        ldx #0
        ldy #PAL_AWAY + KIT_COLOURS
-       lda decal_rgb,x
        sta pal_rgb
        lda decal_rgb+1,x
        sta pal_rgb+1
        lda decal_rgb+2,x
        sta pal_rgb+2
        phx
        jsr pal_put
        plx
        inx
        inx
        inx
        iny
        cpy #255
        bne -
        rts

gs_options:
        lda typ_team
        bpl _typing
        jsr opt_hud
        lda p_new
        ora p_new+1
        sta gp3
        and #JOY_UP
        beq +
        dec opt_row
        bpl _blip
        lda #MR_N - 1
        sta opt_row
        bra _blip
+       lda gp3
        and #JOY_DOWN
        beq +
        inc opt_row
        lda opt_row
        cmp #MR_N
        bcc _blip
        lda #0
        sta opt_row
        bra _blip
+       lda gp3
        and #JOY_LEFT
        beq +
        lda #$ff
        jsr opt_change
        bra _blip
+       lda gp3
        and #JOY_RIGHT
        beq +
        lda #1
        jsr opt_change
        bra _blip
+       lda gp3
        and #JOY_FIRE
        beq _out
        lda opt_row
        cmp #MR_START
        bne +
        lda #SFX_BLIP
        jsr sfx_play
        jmp field_start
+       ldx #0                          ; fire on a team: type a name
        cmp #MR_HOME
        beq +
        ldx #1
        cmp #MR_AWAY
        bne _out
+       jmp typing_start
_blip:  lda #SFX_BLIP
        jmp sfx_play
_out:   rts
_typing:
        jmp typing_tick

; the option on opt_row moves A (+1 / -1)
opt_change:
        sta gp2
        ldx opt_row
        lda _tab_lo,x
        sta gp0
        lda _tab_hi,x
        sta gp0+1
        jmp (gp0)
_tab_lo: .byte <_pl, <_home, <_hkit, <_away, <_akit, <_ql, <_diff, <_pen, <_fum, <_crowd, <_none
_tab_hi: .byte >_pl, >_home, >_hkit, >_away, >_akit, >_ql, >_diff, >_pen, >_fum, >_crowd, >_none
_pl:    lda nplayers
        ldx #3
        jsr _wrap
        sta nplayers
_none:  rts
_home:  ldx #0
        bra _team
_away:  ldx #1
_team:  lda team_sel,x
        cmp #TEAMS_N
        bcc +
        lda #0                          ; (from a typed name: back to the list)
        dec a
+       phx
        ldx #TEAMS_N
        jsr _wrap
        plx
        jsr set_team
        jmp apply_kits
_hkit:  ldx #0
        bra _kit
_akit:  ldx #1
_kit:   lda team_kit,x
        phx
        ldx #KITS_N
        jsr _wrap
        plx
        sta team_kit,x
        txa                             ; skip the other team's kit
        eor #1
        tay
        lda team_kit,x
        cmp team_kit,y
        bne +
        lda team_kit,x
        phx
        ldx #KITS_N
        jsr _wrap
        plx
        sta team_kit,x
+       jmp apply_kits
_ql:    lda qlen_i
        ldx #5
        jsr _wrap
        sta qlen_i
        rts
_diff:  lda opt_diff
        ldx #3
        jsr _wrap
        sta opt_diff
        rts
_pen:   lda opt_pen
        eor #1
        sta opt_pen
        rts
_fum:   lda opt_fumble
        eor #1
        sta opt_fumble
        rts
_crowd: lda opt_crowd
        eor #1
        sta opt_crowd
        rts
; A + gp2 (+1 / -1), kept in 0..X-1
_wrap:  stx tmp0
        clc
        adc gp2
        bpl +
        lda tmp0
        dec a
        rts
+       cmp tmp0
        bcc +
        lda #0
+       rts

;---------------------------------------------------------------------------------------
; typing a team name (the keyboard's typing queue at $D610)
typing_start:
        stx typ_team
        lda #TEAMS_N
        sta team_sel,x
        lda #0
        sta typ_len
        sta typ_armed
        ldy tn_off,x
        sta team_name,y
        jsr key_flush_q
        lda #SFX_BLIP
        jmp sfx_play

typing_tick:
        jsr opt_hud
        lda p_in
        ora p_in+1
        and #JOY_FIRE
        bne +
        lda #1
        sta typ_armed
+       lda ASCIIKEY
        bne +
        rts
+       sta ASCIIKEY                    ; (dequeue)
        ldx typ_team
        cmp #13                         ; RETURN: done
        bne _ndone
        lda typ_armed
        beq _out
        lda typ_len
        bne +
        lda #0                          ; nothing typed: the first name on the list
        jsr set_team
+       jsr make_abbr
        lda #$ff
        sta typ_team
        lda #SFX_BLIP
        jmp sfx_play
_ndone: cmp #20                         ; DEL
        bne _char
        lda typ_len
        beq _out
        dec typ_len
        bra _term
_char:  cmp #'a'
        bcc +
        cmp #'z' + 1
        bcs _out
        sec
        sbc #32
+       cmp #' '
        bcc _out
        cmp #'Z' + 1
        bcs _out
        ldy typ_len
        cpy #NAME_MAX
        bcs _out
        pha
        tya
        clc
        adc tn_off,x
        tay
        pla
        sta team_name,y
        inc typ_len
_term:  lda typ_len                     ; the zero after the name
        clc
        adc tn_off,x
        tay
        lda #0
        sta team_name,y
        jmp make_abbr
_out:   rts

; empty the typing queue (keys typed while playing pile up there)
key_flush_q:
        ldx #0
-       lda ASCIIKEY
        beq +
        sta ASCIIKEY
        dex
        bne -
+       rts

;---------------------------------------------------------------------------------------
; HUD rows on the options screen
opt_hud:
        ldy #0
        jsr hud_clear_row
        ldy #1
        jsr hud_clear_row
        lda #8
        sta hud_ink
        ldx #3
        ldy #0
        jsr hud_at
        lda typ_team
        bmi +
        lda #<t_hud_typ
        ldy #>t_hud_typ
        jmp hud_puts
+       lda #<t_hud_opt
        ldy #>t_hud_opt
        jsr hud_puts
        ldx #3
        ldy #1
        jsr hud_at
        lda #<t_hud_opt2
        ldy #>t_hud_opt2
        jmp hud_puts

; the panel (drawn each frame over the back buffer) and a player of each kit
PANEL_X         = 4
TPANEL_X        = 52                    ; the helmets' panel
TPANEL_W        = 24
PANEL_W         = 46
options_draw:
        lda #1
        sta ovt_ink
        ldy #1
-       phy
        ldx #PANEL_X
        jsr ovt_at
        lda #' '
        ldx #PANEL_W
        jsr ovt_fill
        ply
        iny
        cpy #22
        bne -
        lda #4
        sta ovt_ink
        ldx #PANEL_X + 17
        ldy #2
        jsr ovt_at
        lda #<t_opts
        ldy #>t_opts
        jsr ovt_puts
        ldx #0
_row:   stx gp3
        txa
        clc
        adc #4
        cpx #MR_START
        bne +
        lda #16
+       sta gp3+1                       ; screen row
        lda #1
        cpx opt_row
        bne +
        lda #4
+       sta ovt_ink
        ldx #PANEL_X + 2
        ldy gp3+1
        jsr ovt_at
        lda #' '
        ldx gp3
        cpx opt_row
        bne +
        lda #'>'
+       jsr ovt_putc
        lda #' '
        jsr ovt_putc
        ldx gp3
        lda opt_lbl_lo,x
        ldy opt_lbl_hi,x
        jsr ovt_puts
        ldx gp3
        cpx #MR_START
        beq _next
        ; the value: < VALUE >
        ldx #PANEL_X + 24
        ldy gp3+1
        jsr ovt_at
        lda #13
        ldx gp3
        cpx opt_row
        bne +
        lda #4
+       sta ovt_ink
        lda #'<'
        jsr ovt_putc
        lda #' '
        jsr ovt_putc
        jsr opt_value                   ; A/Y, ovt_ink maybe changed
        jsr ovt_puts
        lda typ_team                    ; the typing cursor
        bmi +
        lda gp3
        cmp #MR_HOME
        beq _cur0
        cmp #MR_AWAY
        bne +
        ldx #1
        bra _cur
_cur0:  ldx #0
_cur:   cpx typ_team
        bne +
        lda frame_count
        and #$10
        beq +
        lda #'_'
        jsr ovt_putc
+       lda #13
        sta ovt_ink
        lda #' '
        jsr ovt_putc
        lda #'>'
        jsr ovt_putc
_next:  ldx gp3
        inx
        cpx #MR_N
        beq +
        jmp _row
+       ; help lines
        lda #8
        sta ovt_ink
        ldx #PANEL_X + 3
        ldy #18
        jsr ovt_at
        lda typ_team
        bmi +
        lda #<t_help_typ
        ldy #>t_help_typ
        jsr ovt_puts
        bra _pl
+       lda #<t_help1
        ldy #>t_help1
        jsr ovt_puts
        ldx #PANEL_X + 3
        ldy #19
        jsr ovt_at
        lda #<t_help2
        ldy #>t_help2
        jsr ovt_puts
_pl:    ; the helmets, "VS", the names and a player of each kit
        lda #1
        sta ovt_ink
        ldy #2
-       phy
        ldx #TPANEL_X
        jsr ovt_at
        lda #' '
        ldx #TPANEL_W
        jsr ovt_fill
        ply
        iny
        cpy #21
        bne -
        ldx #0
        jsr _name
        ldx #1
        jsr _name
        jsr draw_helmets
        lda #4
        sta ovt_ink
        ldx #TPANEL_X + 11
        ldy #11
        jsr ovt_at
        lda #<t_vs
        ldy #>t_vs
        jsr ovt_puts
        ldx #0
        jsr _one
        ldx #1
_one:   lda opt_px_lo,x
        sta obj_x
        lda opt_px_hi,x
        sta obj_x+1
        lda opt_py,x
        sta obj_y
        lda #0
        sta obj_y+1
        lda opt_pose,x                  ; frame * 9
        cpx #0
        beq +
        clc
        adc #PLAYER_FRAMES
+       sta gp0
        asl a
        asl a
        asl a
        clc
        adc gp0
        clc
        adc #<SPR_CHAR0
        sta obj_char
        lda #>SPR_CHAR0
        adc #0
        sta obj_char+1
        lda #3
        sta obj_h
        lda opt_flip,x
        sta obj_flip
        lda #1
        sta obj_force
        jsr vid_obj
        lda #0
        sta obj_force
        rts
_name:  phx                             ; team X's name under its helmet, centred
        txa
        clc
        adc #9
        sta ovt_ink
        jsr team_name_ptr
        sta gp0
        sty gp0+1
        jsr strlen
        eor #$ff
        sec
        adc #TPANEL_W
        lsr a
        clc
        adc #TPANEL_X
        tax
        ply
        phy
        lda name_row,y
        tay
        jsr ovt_at
        lda gp0
        ldy gp0+1
        jsr ovt_puts
        plx
        rts
name_row:       .byte 9, 19

; the helmets of both kits and the two teams' decals into the overlay area
HELM_CHAR0      = OVL_CHAR0
DECAL_CHAR0     = OVL_CHAR0 + 2 * HELM_CHARS
        .cerror 2 * (HELM_CHARS + DECAL_CHARS) > OVL_CHARS, "helmets don't fit the overlay area"
stage_helmets:
        ldx #0
_t:     phx
        lda team_kit,x                  ; ATTIC_HELMS + (kit * 2 + side) * HELM_CHARS * 64
        asl a
        stx tmp0
        ora tmp0
        ldy #<(HELM_CHARS * 64)
        sty gp0
        ldy #>(HELM_CHARS * 64)
        sty gp0+1
        jsr _mul
        #SET_PTR1 ATTIC_HELMS
        jsr _add1
        txa                             ; -> OVL_CHIP + side * HELM_CHARS * 64
        jsr _mul
        #SET_PTR2 OVL_CHIP
        jsr _add2
        #SET_LEN HELM_CHARS * 64
        jsr big_copy
        plx
        phx
        lda team_sel,x                  ; the decal (a typed name has none)
        cmp #TEAMS_N
        bcs _n
        ldy #<(DECAL_CHARS * 64)
        sty gp0
        ldy #>(DECAL_CHARS * 64)
        sty gp0+1
        jsr _mul
        #SET_PTR1 ATTIC_DECALS
        jsr _add1
        txa
        jsr _mul
        #SET_PTR2 OVL_CHIP + 2 * HELM_CHARS * 64
        jsr _add2
        #SET_LEN DECAL_CHARS * 64
        jsr big_copy
_n:     plx
        inx
        cpx #2
        bne _t
        rts
_mul:   sta MULTINA                     ; A * gp0 -> MULTOUT
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+2
        sta MULTINB+3
        lda gp0
        sta MULTINB
        lda gp0+1
        sta MULTINB+1
        rts
_add1:  clc
        lda ptr1
        adc MULTOUT
        sta ptr1
        lda ptr1+1
        adc MULTOUT+1
        sta ptr1+1
        lda ptr1+2
        adc MULTOUT+2
        sta ptr1+2
        rts
_add2:  clc
        lda ptr2
        adc MULTOUT
        sta ptr2
        lda ptr2+1
        adc MULTOUT+1
        sta ptr2+1
        lda ptr2+2
        adc MULTOUT+2
        sta ptr2+2
        rts

; a row of n 16-px objects: gp0 = first character, gp1 = characters an object,
; gp1+1 = objects, obj_x / obj_y / obj_h, obj_flip ($40: mirrored, drawn right to left)
obj_strip:
        lda #1
        sta obj_force
        lda obj_flip
        beq +
        ldx gp1+1                       ; mirrored: start at the right end
        dex
        txa
        asl a
        asl a
        asl a
        asl a
        clc
        adc obj_x
        sta obj_x
        bcc +
        inc obj_x+1
+       ldx gp1+1
_o:     phx
        lda gp0
        sta obj_char
        lda gp0+1
        sta obj_char+1
        lda obj_y
        pha
        lda obj_y+1
        pha
        jsr vid_obj
        pla
        sta obj_y+1
        pla
        sta obj_y
        clc
        lda gp0
        adc gp1
        sta gp0
        bcc +
        inc gp0+1
+       lda obj_flip
        bne +
        clc
        lda obj_x
        adc #16
        sta obj_x
        bcc ++
        inc obj_x+1
        bra ++
+       sec
        lda obj_x
        sbc #16
        sta obj_x
        bcs +
        dec obj_x+1
+       plx
        dex
        bne _o
        lda #0
        sta obj_force
        rts

; the two helmets (facing each other) with their decals: on the options panel (dh_mode 0)
; or the final score screen (dh_mode 2: stats.asm final_draw)
HELM_X          = 8 * TPANEL_X + 28
FHELM_X0        = 160 - 8 * HELM_OBJS   ; the final score: centred over each half
FHELM_X1        = 480 - 8 * HELM_OBJS
dh_mode:        .byte 0
draw_helmets:
        ldx #0
        jsr _one
        ldx #1
_one:   stx dh_side
        txa
        clc
        adc dh_mode
        tay
        lda helm_xl,y
        sta obj_x
        lda helm_xh,y
        sta obj_x+1
        lda helm_y,y
        sta obj_y
        lda #0
        sta obj_y+1
        lda #HELM_ROWS
        sta obj_h
        lda opt_flip,x
        sta obj_flip
        lda #HELM_CHARS / HELM_OBJS
        sta gp1
        lda #HELM_OBJS
        sta gp1+1
        lda #<HELM_CHAR0                ; + side * HELM_CHARS
        ldy #>HELM_CHAR0
        cpx #0
        beq +
        lda #<(HELM_CHAR0 + HELM_CHARS)
        ldy #>(HELM_CHAR0 + HELM_CHARS)
+       sta gp0
        sty gp0+1
        jsr obj_strip
        ldx dh_side
        lda team_sel,x
        cmp #TEAMS_N
        bcs _out
        txa
        clc
        adc dh_mode
        tay
        clc                             ; the decal: + 1 (facing right) or + 31
        lda helm_xl,y
        adc decal_dx,x
        sta obj_x
        lda helm_xh,y
        adc #0
        sta obj_x+1
        clc
        lda helm_y,y
        adc #12
        sta obj_y
        lda #0
        sta obj_y+1
        sta obj_flip
        lda #DECAL_ROWS
        sta obj_h
        lda #DECAL_CHARS / DECAL_OBJS
        sta gp1
        lda #DECAL_OBJS
        sta gp1+1
        lda #<DECAL_CHAR0
        ldy #>DECAL_CHAR0
        cpx #0
        beq +
        lda #<(DECAL_CHAR0 + DECAL_CHARS)
        ldy #>(DECAL_CHAR0 + DECAL_CHARS)
+       sta gp0
        sty gp0+1
        jmp obj_strip
_out:   rts
dh_side:        .byte 0
helm_xl:        .byte <HELM_X, <HELM_X, <FHELM_X0, <FHELM_X1
helm_xh:        .byte >HELM_X, >HELM_X, >FHELM_X0, >FHELM_X1
helm_y:         .byte 20, 102, 8, 8
decal_dx:       .byte 1, 31

opt_px_lo:      .byte <(HELM_X + 120), <(HELM_X + 120)
opt_px_hi:      .byte >(HELM_X + 120), >(HELM_X + 120)
opt_py:         .byte 44, 126
opt_pose:       .byte PO_STAND, PO_STAND
opt_flip:       .byte 0, $40

; the value text of option gp3 -> A/Y
opt_value:
        ldx gp3
        lda _vt_lo,x
        sta gp0
        lda _vt_hi,x
        sta gp0+1
        jmp (gp0)
_vt_lo: .byte <_pl, <_home, <_hkit, <_away, <_akit, <_ql, <_diff, <_pen, <_fum, <_crowd
_vt_hi: .byte >_pl, >_home, >_hkit, >_away, >_akit, >_ql, >_diff, >_pen, >_fum, >_crowd
_pl:    ldx nplayers
        lda t_pl_lo,x
        ldy t_pl_hi,x
        rts
_home:  lda #9
        sta ovt_ink
        ldx #0
        jmp team_name_ptr
_away:  lda #10
        sta ovt_ink
        ldx #1
        jmp team_name_ptr
_hkit:  ldx team_kit
        bra _kit
_akit:  ldx team_kit+1
_kit:   lda kit_name_lo,x
        ldy kit_name_hi,x
        rts
_ql:    ldx qlen_i
        lda t_ql_lo,x
        ldy t_ql_hi,x
        rts
_diff:  ldx opt_diff
        lda t_df_lo,x
        ldy t_df_hi,x
        rts
_pen:   lda opt_pen
        bra _onoff
_fum:   lda opt_fumble
        bra _onoff
_crowd: lda opt_crowd
_onoff: bne +
        lda #<t_off_
        ldy #>t_off_
        rts
+       lda #<t_on_
        ldy #>t_on_
        rts

;---------------------------------------------------------------------------------------
; to the field: its tiles, map and colours back, the kits, then the kickoff
field_start:
        lda #$ff
        sta typ_team
        jsr vid_load_field
        jsr vid_palette
        lda #$ff
        sta kits_shown
        sta kits_shown+1
        jsr apply_kits
        jmp start_game

; the difficulty: the computer's players are slower (rookie) or faster (all-pro) when it
; plays a person
apply_difficulty:
        lda nplayers
        cmp #1
        bne _out
        lda opt_diff
        cmp #1
        beq _out
        ldx #11                         ; team 1 (the computer) is players 11-21
-       lda p_spd,x
        lsr a
        lsr a
        lsr a
        sta tmp0
        lda opt_diff
        bne _up
        sec
        lda p_spd,x
        sbc tmp0
        bra +
_up:    lsr tmp0
        clc
        lda p_spd,x
        adc tmp0
        bcc +
        lda #255
+       sta p_spd,x
        inx
        cpx #NP
        bne -
_out:   rts

;---------------------------------------------------------------------------------------
team_names_lo:  .byte <tn0, <tn1, <tn2, <tn3, <tn4, <tn5, <tn6, <tn7, <tn8, <tn9, <tn10, <tn11
                .byte <tn12, <tn13, <tn14
team_names_hi:  .byte >tn0, >tn1, >tn2, >tn3, >tn4, >tn5, >tn6, >tn7, >tn8, >tn9, >tn10, >tn11
                .byte >tn12, >tn13, >tn14
team_kit_def:   .byte 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 0, 11, 2
tn0:            .null "MEGA65"
tn1:            .null "COMMODORE"
tn2:            .null "SINCLAIR"
tn3:            .null "ACORN"
tn4:            .null "MSX"
tn5:            .null "IBM"
tn6:            .null "ATARI"
tn7:            .null "APPLE"
tn8:            .null "SPECTRUM"
tn9:            .null "MACINTOSH"
tn10:           .null "AMIGA"
tn11:           .null "AMSTRAD"
tn12:           .null "TANDY"
tn13:           .null "CPC"
tn14:           .null "TRS-80"

opt_lbl_lo:     .byte <ol0, <ol1, <ol2, <ol3, <ol4, <ol5, <ol6, <ol7, <ol8, <ol9, <ol10
opt_lbl_hi:     .byte >ol0, >ol1, >ol2, >ol3, >ol4, >ol5, >ol6, >ol7, >ol8, >ol9, >ol10
ol0:            .null "PLAYERS"
ol1:            .null "HOME TEAM"
ol2:            .null "HOME COLOURS"
ol3:            .null "AWAY TEAM"
ol4:            .null "AWAY COLOURS"
ol5:            .null "QUARTER LENGTH"
ol6:            .null "DIFFICULTY"
ol7:            .null "PENALTIES"
ol8:            .null "FUMBLES"
ol9:            .null "CROWD NOISE"
ol10:           .null "START GAME"
t_pl_lo:        .byte <t_pl0, <t_pl1, <t_pl2
t_pl_hi:        .byte >t_pl0, >t_pl1, >t_pl2
t_pl0:          .null "DEMO: CPU V CPU"
t_pl1:          .null "1 PLAYER V CPU"
t_pl2:          .null "2 PLAYERS"
t_ql_lo:        .byte <t_ql0, <t_ql1, <t_ql2, <t_ql3, <t_ql4
t_ql_hi:        .byte >t_ql0, >t_ql1, >t_ql2, >t_ql3, >t_ql4
t_ql0:          .null "2 MINUTES"
t_ql1:          .null "3 MINUTES"
t_ql2:          .null "5 MINUTES"
t_ql3:          .null "8 MINUTES"
t_ql4:          .null "15 MINUTES"
t_df_lo:        .byte <t_df0, <t_df1, <t_df2
t_df_hi:        .byte >t_df0, >t_df1, >t_df2
t_df0:          .null "ROOKIE"
t_df1:          .null "PRO"
t_df2:          .null "ALL-PRO"
t_on_:          .null "ON"
t_off_:         .null "OFF"
t_opts:         .null "GAME OPTIONS"
t_vs:           .null "VS"
t_help1:        .null "UP/DOWN: CHOOSE   LEFT/RIGHT: CHANGE"
t_help2:        .null "FIRE ON A TEAM NAME TO TYPE YOUR OWN"
t_help_typ:     .null "TYPE A NAME, THEN PRESS RETURN"
t_hud_opt:      .null "PLAYER 1: JOYSTICK IN PORT 2 OR CURSOR KEYS + SPACE.  PLAYER 2: PORT 1"
t_hud_opt2:     .null "MOVE TO START GAME AND PRESS FIRE"
t_hud_typ:      .null "TYPING: LETTERS, NUMBERS AND SPACE.  DEL RUBS OUT.  RETURN WHEN DONE"
t_press:        .null "PRESS FIRE TO START"
t_blurb:        .null "ELEVEN A SIDE - NFL RULES - ONE PLAYER V THE COMPUTER OR TWO PLAYERS"

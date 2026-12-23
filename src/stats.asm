;=======================================================================================
; stats.asm - the game stats: counted as the game goes, shown on their own screen at half
; time (after the HALF TIME! banner) and after the game (after the final score).
;
; Counted for each team (index 0 / 1) on plays that stand (an accepted foul wipes the play
; out; its yards count as the penalty's). A try after a touchdown counts nothing.
;   stats_play   play_over, before the result is applied (los_x is still the snap's)
;   stats_pen    pen_enforce: gp0 = the penalty's yards, pen_team fouled
;   first downs  pr_tackle (by the gain) and pen_enforce (by a defensive foul)
;   possession   clock_sub: the seconds go to the team with the ball
; Passing yards are what the catches gained; a sack counts against the total, not the
; passing. A lost fumble counts the play with no yards.
;
; The screen (GS_STATS): tools/playbook_art.py draws its board (playbook page BOOK_STATS);
; stats_draw prints the title, both teams' names and scores and the numbers over it every
; frame, the home team on the left and the away team on the right.
;=======================================================================================
ST_ROW0         = 7                     ; text row of the first stat
ST_ROWS         = 12

st_begin:
st_fd:          .byte 0, 0              ; first downs
st_ratt:        .byte 0, 0              ; rushing: attempts, yards (signed)
st_ryd_lo:      .byte 0, 0
st_ryd_hi:      .byte 0, 0
st_pcomp:       .byte 0, 0              ; passing: completions, attempts, yards (signed)
st_patt:        .byte 0, 0
st_pyd_lo:      .byte 0, 0
st_pyd_hi:      .byte 0, 0
st_sack:        .byte 0, 0              ; times sacked, yards lost
st_sackyd_lo:   .byte 0, 0
st_sackyd_hi:   .byte 0, 0
st_int:         .byte 0, 0              ; interceptions thrown
st_fum:         .byte 0, 0              ; fumbles lost
st_pen:         .byte 0, 0              ; penalties against, yards
st_penyd_lo:    .byte 0, 0
st_penyd_hi:    .byte 0, 0
st_3att:        .byte 0, 0              ; third downs played, made
st_3conv:       .byte 0, 0
st_punt:        .byte 0, 0
st_fga:         .byte 0, 0              ; field goals tried, made
st_fgm:         .byte 0, 0
st_top_lo:      .byte 0, 0              ; time of possession, seconds
st_top_hi:      .byte 0, 0
st_end:

st_final:       .byte 0                 ; 1: the game is over (fire: the title)
st_tm:          .byte 0
st_r:           .byte 0
st_crow:        .byte 0
st_inplay:      .byte 0                 ; 1: run_clock is taking the play's own time
st_n:           .word 0                 ; the number being printed
st_lead:        .byte 0
st_len:         .byte 0
st_buf:         .fill 24

; all to zero (start_game)
stats_clear:
        ldx #0
        lda #0
-       sta st_begin,x
        inx
        cpx #st_end - st_begin
        bne -
        rts

;---------------------------------------------------------------------------------------
; the play that just ended, for the offense at the snap
stats_play:
        lda pat_mode
        bne _out
        lda fumbled                     ; any play (kick returns too): a fumble the other
        beq +                           ; team ended up with is lost by the team that
        lda res_team                    ; fumbled (an interceptor's fumble the offense gets
        cmp fumble_team                 ; back is the defense's)
        beq +
        ldx fumble_team
        inc st_fum,x
+       ldx off_team
        stx st_tm
        lda play_kind
        cmp #PK_PUNT
        bne _fg
        lda kicked                      ; (the punter brought down first: no punt)
        beq _out
        inc st_punt,x
_out:   rts
_fg:    cmp #PK_FG
        bne _scr
        lda kicked                      ; (the holder brought down first: no attempt)
        beq _out
        inc st_fga,x
        lda play_result
        cmp #PR_FG_GOOD
        bne _out
        inc st_fgm,x
        rts
_scr:   cmp #PK_SCRIM
        bne _out
        jsr st_gain                     ; gp0 = the yards, signed
        lda down                        ; third down: made it?
        cmp #3
        bne _who
        ldx st_tm
        inc st_3att,x
        lda res_change
        ora intercepted                 ; (picked off, even if fumbled back: not made)
        bne _who
        jsr pen_short
        bcs _who
        ldx st_tm
        inc st_3conv,x
_who:   ldx st_tm
        lda intercepted                 ; picked off (even if the offense got it back
        bne _int                        ; from a fumble): an interception, not a catch
        lda fumbled
        beq _kept
        lda off_play                    ; a fumble on a pass play, not thrown, that came
        cmp #RUN_PLAYS                  ; loose behind the line is a strip sack, to where
        bcc _lost                       ; it came loose, whoever recovered
        lda thrown
        bne _lost
        lda fum_x
        sta gp0
        lda fum_x+1
        sta gp0+1
        jsr x_gain
        lda gp0+1
        bmi _kept
        jsr st_gain                     ; (not behind the line: the play's own yards)
_lost:  lda res_change                  ; a lost fumble (counted above): the play, no yards
        beq _kept
        lda #0
        sta gp0
        sta gp0+1
_kept:  lda off_play
        cmp #RUN_PLAYS
        bcc _run
        lda thrown
        bne _pass
        lda gp0+1                       ; a pass play, not thrown: sacked behind the line,
        bpl _run                        ; or a scramble (a run)
        inc st_sack,x
        sec
        lda st_sackyd_lo,x
        sbc gp0
        sta st_sackyd_lo,x
        lda st_sackyd_hi,x
        sbc gp0+1
        sta st_sackyd_hi,x
        rts
_run:   inc st_ratt,x
        clc
        lda st_ryd_lo,x
        adc gp0
        sta st_ryd_lo,x
        lda st_ryd_hi,x
        adc gp0+1
        sta st_ryd_hi,x
        rts
_int:   inc st_int,x
        inc st_patt,x
        rts
_pass:  inc st_patt,x
        lda play_result
        cmp #PR_INCOMPLETE
        beq +
        inc st_pcomp,x
        clc
        lda st_pyd_lo,x
        adc gp0
        sta st_pyd_lo,x
        lda st_pyd_hi,x
        adc gp0+1
        sta st_pyd_hi,x
+       rts

; the play's yards -> gp0 (signed): to the goal line on a touchdown, none on an incompletion
st_gain:
        lda play_result
        cmp #PR_INCOMPLETE
        beq _zero
        cmp #PR_TD
        bne _norm
        lda res_change
        bne _norm
        lda off_dir
        bne _l
        sec
        lda #<GOAL_R
        sbc los_x
        sta gp0
        lda #>GOAL_R
        sbc los_x+1
        sta gp0+1
        bra _div
_l:     sec
        lda los_x
        sbc #<GOAL_L
        sta gp0
        lda los_x+1
        sbc #>GOAL_L
        sta gp0+1
_div:   ldy #4
-       lsr gp0+1
        ror gp0
        dey
        bne -
        rts
_norm:  jmp play_gain
_zero:  lda #0
        sta gp0
        sta gp0+1
        rts

; an accepted penalty: gp0 = its yards (kept), against pen_team
stats_pen:
        lda pat_mode
        bne +
        ldx pen_team
        inc st_pen,x
        clc
        lda st_penyd_lo,x
        adc gp0
        sta st_penyd_lo,x
        lda st_penyd_hi,x
        adc gp0+1
        sta st_penyd_hi,x
+       rts

; a first down for the offense (by the gain or a foul)
stats_fd:
        lda pat_mode
        bne +
        ldx off_team
        inc st_fd,x
+       rts

; time of possession: gp0 seconds (no more than are left) to the team with the ball. A
; kickoff's time goes to the receivers (off_team is the kicking team until the play is
; over); a whole punt play stays with the punting team (as the NFL counts it).
stats_clock:
        lda clock+1
        bne +
        lda clock
        cmp gp0
        bcs +
        sta gp0
+       ldx off_team
        lda st_inplay
        beq +
        lda play_kind
        cmp #PK_KICKOFF
        bne +
        txa
        eor #1
        tax
+       clc
        lda st_top_lo,x
        adc gp0
        sta st_top_lo,x
        lda st_top_hi,x
        adc #0
        sta st_top_hi,x
        rts

;---------------------------------------------------------------------------------------
; the screen: A = 1 after the game, 0 at half time
stats_open:
        sta st_final
        lda #0
        sta banner_t
        sta gtimer
        sta gtimer+1
        lda cam_x
        sta book_cam
        lda cam_x+1
        sta book_cam+1
        lda #GS_STATS
        sta gstate
        lda #BOOK_STATS
        jmp vid_load_book

gs_stats:
        inc gtimer
        bne +
        inc gtimer+1
+       jsr hud_score
        ldy #1
        jsr hud_clear_row
        lda #4
        sta hud_ink
        ldx #2
        ldy #1
        jsr hud_at
        lda #<t_st_on
        ldy #>t_st_on
        ldx st_final
        beq +
        lda #<t_st_end
        ldy #>t_st_end
+       jsr hud_puts
        lda gtimer+1                    ; a moment before fire counts
        bne +
        lda gtimer
        cmp #50
        bcc _out
+       lda p_new
        ora p_new+1
        and #JOY_FIRE
        bne _go
        lda nplayers                    ; a demo goes on by itself
        bne _out
        lda gtimer+1
        cmp #2
        bcc _out
_go:    lda st_final
        bne _end
        lda book_cam                    ; the second half's kickoff
        sta cam_x
        lda book_cam+1
        sta cam_x+1
        jsr vid_load_field
        jmp start_next
_end:   lda attract
        beq +
        jmp attract_stop
+       jmp title_enter
_out:   rts

;---------------------------------------------------------------------------------------
; the final score (after the buzzer): both helmets with their decals, the names, FINAL and
; the score in big letters (the page's digit characters written into its map); the crowd
; at its loudest. Fire: the final stats (a demo: the title, by itself after a while)
final_open:
        lda #GS_FINAL
        sta gstate
        lda #0
        sta banner_t
        sta gtimer
        sta gtimer+1
        lda #255
        jsr crowd_bump
        lda #BOOK_FINAL
        jsr vid_load_book
        jsr stage_helmets               ; (over the overlay area, after the page's tiles)
        jsr decal_colours
        jsr fw_init                     ; fireworks (after the helmets in the overlay area)
        ldx #0
        jsr fin_score
        ldx #1
        jmp fin_score

gs_final:
        inc gtimer
        bne +
        inc gtimer+1
+       jsr fw_update
        jsr hud_final
        lda gtimer+1                    ; a moment before fire counts
        bne +
        lda gtimer
        cmp #50
        bcc _out
+       lda p_new
        ora p_new+1
        and #JOY_FIRE
        bne _go
        lda nplayers                    ; a demo goes on by itself
        bne _out
        lda gtimer+1
        cmp #2
        bcc _out
_go:    lda nplayers                    ; a game with people in it: the stats
        beq +
        lda #1
        jmp stats_open
+       lda attract
        beq +
        jmp attract_stop
+       jmp title_enter
_out:   rts

; the helmets and the names over the board (game_draw)
final_draw:
        lda #2
        sta dh_mode
        jsr draw_helmets
        lda #0
        sta dh_mode
        ldx #0
_tm:    stx st_tm
        txa
        clc
        adc #9
        sta ovt_ink
        lda #FIN_NAME_ROW
        sta st_crow
        jsr team_name_ptr
        phy
        pha
        ldx st_tm
        lda st_mid,x
        tax
        pla
        ply
        jsr st_centre
        ldx st_tm
        inx
        cpx #2
        bne _tm
        jmp fw_draw                     ; (after the helmets: they keep their slots)
FIN_NAME_ROW    = 8

; team X's score into the page's map, centred under its helmet: each digit's characters
; FIN_DCHAR0 + d * FIN_DSTEP + r * FIN_DW + c, at rows FIN_ROW0.. (MAP_CHIP is the map
; the screen rows are read from: vid_load_book left it there)
        .cerror TMAP_ROW_BYTES != 2 * 81, "the page map is 81 words a row"
fin_score:
        stx fs_tm
        lda score,x
        ldx #0
-       cmp #100
        bcc +
        sbc #100
        inx
        bra -
+       stx fs_dig
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       stx fs_dig+1
        sta fs_dig+2
        ldy #0                          ; the first digit shown (no leading zeros)
        lda fs_dig
        bne +
        iny
        lda fs_dig+1
        bne +
        iny
+       sty fs_i
        ldx fs_tm                       ; first column: centre - digits * FIN_DW / 2
        lda st_mid,x
        sta fs_col
        lda #3
        sec
        sbc fs_i
        tax
-       sec
        lda fs_col
        sbc #FIN_DW / 2
        sta fs_col
        dex
        bne -
_dig:   lda fs_col                      ; ptr2 = the map cell of the digit's top left
        asl a
        clc
        adc #<(MAP_CHIP + FIN_ROW0 * TMAP_ROW_BYTES)
        sta ptr2
        lda #>(MAP_CHIP + FIN_ROW0 * TMAP_ROW_BYTES)
        adc #0
        sta ptr2+1
        lda #(MAP_CHIP + FIN_ROW0 * TMAP_ROW_BYTES) >> 16
        adc #0
        sta ptr2+2
        lda #0
        sta ptr2+3
        sta MULTINA+1                   ; its first character: FIN_DCHAR0 + d * FIN_DSTEP
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        ldy fs_i
        lda fs_dig,y
        sta MULTINA
        lda #FIN_DSTEP
        sta MULTINB
        clc
        lda MULTOUT
        adc #<FIN_DCHAR0
        sta fs_ch
        lda MULTOUT+1
        adc #>FIN_DCHAR0
        sta fs_ch+1
        lda #FIN_DH
        sta fs_r
_row:   ldz #0
_cell:  lda fs_ch
        sta [ptr2],z
        inz
        lda fs_ch+1
        sta [ptr2],z
        inz
        inc fs_ch
        bne +
        inc fs_ch+1
+       cpz #FIN_DW * 2
        bne _cell
        clc
        lda ptr2
        adc #<TMAP_ROW_BYTES
        sta ptr2
        lda ptr2+1
        adc #>TMAP_ROW_BYTES
        sta ptr2+1
        bcc +
        inc ptr2+2
+       dec fs_r
        bne _row
        clc
        lda fs_col
        adc #FIN_DW
        sta fs_col
        inc fs_i
        lda fs_i
        cmp #3
        bne _dig
        ldz #0
        rts
fs_tm:          .byte 0
fs_dig:         .fill 3
fs_i:           .byte 0
fs_col:         .byte 0
fs_ch:          .word 0
fs_r:           .byte 0

; the numbers over the board (game_draw, between vid_begin and vid_flip)
stats_draw:
        lda #4                          ; the title
        sta ovt_ink
        lda #1
        sta st_crow
        lda #<t_st_half
        ldy #>t_st_half
        ldx st_final
        beq +
        lda #<t_st_final
        ldy #>t_st_final
+       ldx #40
        jsr st_centre
        ldx #0
_tm:    stx st_tm
        txa                             ; the name, in the team's colour, and the score
        clc
        adc #9
        sta ovt_ink
        lda #3
        sta st_crow
        jsr team_name_ptr
        phy
        pha
        ldx st_tm
        lda st_mid,x
        tax
        pla
        ply
        jsr st_centre
        lda #0
        sta st_len
        ldx st_tm
        lda score,x
        jsr st_u8
        lda #0
        ldx st_len
        sta st_buf,x
        lda #1
        sta ovt_ink
        ldx st_tm
        lda st_mid,x
        tax
        lda #4
        sta st_crow
        lda #<st_buf
        ldy #>st_buf
        jsr st_centre
        lda #0
        sta st_r
_row:   lda #8                          ; the label
        sta ovt_ink
        lda st_r
        clc
        adc #ST_ROW0
        tay
        ldx st_tm
        lda st_lcol,x
        tax
        jsr ovt_at
        ldx st_r
        lda st_lab_lo,x
        ldy st_lab_hi,x
        jsr ovt_puts
        lda #0                          ; the value, right-aligned
        sta st_len
        lda st_r
        asl a
        tax
        jsr _fmt
        ldx st_len
        lda #0
        sta st_buf,x
        ldx st_tm
        sec
        lda st_vend,x
        sbc st_len
        tax
        lda st_r
        clc
        adc #ST_ROW0
        tay
        jsr ovt_at
        lda #1
        sta ovt_ink
        lda #<st_buf
        ldy #>st_buf
        jsr ovt_puts
        inc st_r
        lda st_r
        cmp #ST_ROWS
        bne _row
        ldx st_tm
        inx
        cpx #2
        beq +
        jmp _tm
+       rts
_fmt:   jmp (st_fmt,x)

; string A/Y centred on column X, on text row st_crow
st_centre:
        stx gp1
        sta gp2
        sty gp2+1
        jsr strlen
        lsr a
        sta gp1+1
        sec
        lda gp1
        sbc gp1+1
        tax
        ldy st_crow
        jsr ovt_at
        lda gp2
        ldy gp2+1
        jmp ovt_puts

st_mid:         .byte 20, 60            ; the middle of each half
st_lcol:        .byte 2, 42             ; labels
st_vend:        .byte 38, 78            ; values end before this column

st_lab_lo:      .byte <sl0, <sl1, <sl2, <sl3, <sl4, <sl5, <sl6, <sl7, <sl8, <sl9, <sl10, <sl11
st_lab_hi:      .byte >sl0, >sl1, >sl2, >sl3, >sl4, >sl5, >sl6, >sl7, >sl8, >sl9, >sl10, >sl11
st_fmt:         .word f_fd, f_tot, f_rush, f_pass, f_sack, f_int, f_fum, f_pen, f_3rd
                .word f_punt, f_fg, f_top
        .cerror (* - st_fmt) / 2 != ST_ROWS, "a format for each stat row"
sl0:            .null "FIRST DOWNS"
sl1:            .null "TOTAL YARDS"
sl2:            .null "RUSHING"
sl3:            .null "PASSING"
sl4:            .null "SACKED"
sl5:            .null "INTERCEPTIONS"
sl6:            .null "FUMBLES LOST"
sl7:            .null "PENALTIES"
sl8:            .null "THIRD DOWNS"
sl9:            .null "PUNTS"
sl10:           .null "FIELD GOALS"
sl11:           .null "POSSESSION"
t_st_half:      .null "HALF TIME STATS"
t_st_final:     .null "FINAL STATS"
t_st_on:        .null "FIRE: ON TO THE SECOND HALF"
t_st_end:       .null "FIRE: BACK TO THE TITLE SCREEN"
t_for:          .null " FOR "

f_fd:   ldx st_tm
        lda st_fd,x
        jmp st_u8
f_tot:  ldx st_tm                       ; rushing + passing - sacks
        clc
        lda st_ryd_lo,x
        adc st_pyd_lo,x
        sta st_n
        lda st_ryd_hi,x
        adc st_pyd_hi,x
        sta st_n+1
        sec
        lda st_n
        sbc st_sackyd_lo,x
        sta st_n
        lda st_n+1
        sbc st_sackyd_hi,x
        sta st_n+1
        jmp st_s16
f_rush: ldx st_tm                       ; "12 FOR 45"
        lda st_ratt,x
        jsr st_u8
        jsr st_for
        ldx st_tm
        lda st_ryd_lo,x
        sta st_n
        lda st_ryd_hi,x
        sta st_n+1
        jmp st_s16
f_pass: ldx st_tm                       ; "8/15 FOR 120"
        lda st_pcomp,x
        jsr st_u8
        lda #'/'
        jsr st_putc
        ldx st_tm
        lda st_patt,x
        jsr st_u8
        jsr st_for
        ldx st_tm
        lda st_pyd_lo,x
        sta st_n
        lda st_pyd_hi,x
        sta st_n+1
        jmp st_s16
f_sack: ldx st_tm                       ; "2 FOR 14"
        lda st_sack,x
        jsr st_u8
        jsr st_for
        ldx st_tm
        lda st_sackyd_lo,x
        sta st_n
        lda st_sackyd_hi,x
        sta st_n+1
        jmp st_u16
f_int:  ldx st_tm
        lda st_int,x
        jmp st_u8
f_fum:  ldx st_tm
        lda st_fum,x
        jmp st_u8
f_pen:  ldx st_tm                       ; "3 FOR 25"
        lda st_pen,x
        jsr st_u8
        jsr st_for
        ldx st_tm
        lda st_penyd_lo,x
        sta st_n
        lda st_penyd_hi,x
        sta st_n+1
        jmp st_u16
f_3rd:  ldx st_tm                       ; "4/9"
        lda st_3conv,x
        jsr st_u8
        lda #'/'
        jsr st_putc
        ldx st_tm
        lda st_3att,x
        jmp st_u8
f_punt: ldx st_tm
        lda st_punt,x
        jmp st_u8
f_fg:   ldx st_tm                       ; "1/2"
        lda st_fgm,x
        jsr st_u8
        lda #'/'
        jsr st_putc
        ldx st_tm
        lda st_fga,x
        jmp st_u8
f_top:  ldx st_tm                       ; "12:34"
        lda st_top_lo,x
        sta st_n
        lda st_top_hi,x
        sta st_n+1
        ldy #0                          ; minutes
-       lda st_n+1
        bne +
        lda st_n
        cmp #60
        bcc _sec
+       sec
        lda st_n
        sbc #60
        sta st_n
        lda st_n+1
        sbc #0
        sta st_n+1
        iny
        bra -
_sec:   lda st_n
        pha
        tya
        jsr st_u8
        lda #':'
        jsr st_putc
        pla
        ldy #'0'                        ; two digits
-       cmp #10
        bcc +
        sbc #10
        iny
        bra -
+       pha
        tya
        jsr st_putc
        pla
        clc
        adc #'0'
        jmp st_putc

; the text helpers: st_putc (A), st_for, st_u8 (A), st_s16 / st_u16 (st_n)
st_putc:
        ldx st_len
        sta st_buf,x
        inc st_len
        rts
st_for:
        ldy #0
-       lda t_for,y
        beq +
        jsr st_putc
        iny
        bra -
+       rts
st_u8:
        sta st_n
        lda #0
        sta st_n+1
        bra st_u16
st_s16:
        lda st_n+1
        bpl st_u16
        lda #'-'
        jsr st_putc
        sec
        lda #0
        sbc st_n
        sta st_n
        lda #0
        sbc st_n+1
        sta st_n+1
st_u16:
        lda #0
        sta st_lead
        ldy #0
_p:     ldx #0
_s:     lda st_n
        cmp st_pow_lo,y
        lda st_n+1
        sbc st_pow_hi,y
        bcc _d
        lda st_n
        sbc st_pow_lo,y
        sta st_n
        lda st_n+1
        sbc st_pow_hi,y
        sta st_n+1
        inx
        bra _s
_d:     txa
        ora st_lead
        beq _nx
        sta st_lead
        txa
        clc
        adc #'0'
        jsr st_putc
_nx:    iny
        cpy #4
        bne _p
        lda st_n
        clc
        adc #'0'
        jmp st_putc
st_pow_lo:      .byte <10000, <1000, <100, <10
st_pow_hi:      .byte >10000, >1000, >100, >10

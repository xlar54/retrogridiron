;=======================================================================================
; penalty.asm - flags, the referee and his signals, and the big banners.
;
; Fouls (scrimmage downs only, with PENALTIES on):
;   before the snap  false start, offside (by chance at the snap), delay of game (a
;                    person's offense sits 20 seconds without hiking)
;   during the play  holding, defensive holding (chance, at a moment in the play),
;                    pass interference (an incomplete pass with a defender on the
;                    receiver), roughing the passer (a defender near the QB as he throws),
;                    face mask (on a tackle)
; A flag lies where the foul happened. When the play is over the other team takes the
; penalty or declines it (pen_decide), the referee walks out, gives the signal with the
; foul written above him, then points at the guilty team. Yardage follows the rules:
; half the distance to the goal when the penalty is longer than that, a spot foul for pass
; interference, a replayed down for the offense's fouls, an automatic first down for most
; of the defense's.
;=======================================================================================

PEN_FALSE       = 0
PEN_OFFSIDE     = 1
PEN_DELAY       = 2
PEN_HOLD        = 3
PEN_DHOLD       = 4
PEN_PI          = 5
PEN_MASK        = 6
PEN_ROUGH       = 7
PF_FIRST        = 1                     ; automatic first down
PF_SPOT         = 2                     ; the ball goes to the spot of the foul
PF_END          = 4                     ; added to the end of the run
DELAY_FRAMES    = 1000                  ; 20 seconds of play clock
REF_Y           = 640                   ; where the referee stops (toward the near side)
REF_WALK        = 64                    ; frames of his walk out
REF_SIGNAL      = 170
REF_POINT       = 70

;               false offside delay hold dhold pi   mask rough
pk_side:  .byte 0,    1,      0,    0,   1,    1,   1,   1     ; 0 offense, 1 defense
pk_yds:   .byte 5,    5,      5,    10,  5,    0,   15,  15
pk_flags: .byte 0,    0,      0,    0,   1,    3,   5,   1
pk_sig0:  .byte 3,    5,      14,   6,   6,    8,   12,  10    ; REF_POSES
pk_sig1:  .byte 4,    5,      14,   7,   7,    9,   13,  11
pk_name_lo: .byte <pn0, <pn1, <pn2, <pn3, <pn4, <pn5, <pn6, <pn7
pk_name_hi: .byte >pn0, >pn1, >pn2, >pn3, >pn4, >pn5, >pn6, >pn7

pd_base:        .word 0                 ; pen_draw: first character (vid_obj uses gp2/gp3)
pd_half:        .byte 0
flag_on:        .byte 0
pen_kind:       .byte 0
pen_team:       .byte 0                 ; the team that fouled
pen_x:          .word 0                 ; the flag
pen_y:          .word 0
pen_sched:      .word 0                 ; play frame of a foul still to come (0 none)
pen_sched_k:    .byte 0
pen_rough_chk:  .byte 0
pen_ok:         .byte 0                 ; 1: this down can have fouls
untimed:        .byte 0                 ; 1: a defensive foul was taken: one more down at 0:00
dg_t:           .word 0
intercepted:    .byte 0
sv_los:         .word 0                 ; the down as it was at the snap
sv_fd:          .word 0
sv_down:        .byte 0
sv_spot:        .word 0
pen_l2:         .fill 32
pen_l3:         .fill 40
ref_phase:      .byte 0
ref_t:          .byte 0
ref_x:          .fill 3                 ; 8.8 world position (fraction, low, high)
ref_y:          .fill 3
ref_dx:         .word 0                 ; 8.8 steps of the walk
ref_dy:         .word 0
ref_flip:       .byte 0
banner_t:       .byte 0                 ; frames the banner stays up

        .weak
DBG_PEN         = 0                     ; tests: 1 + a foul kind (false start, offside, holding,
        .endweak                        ; defensive holding) on every snap
;---------------------------------------------------------------------------------------
; at the snap: carry set when a foul before the snap stops the play
pen_snap:
        lda #0
        sta flag_on
        sta pen_sched
        sta pen_sched+1
        sta pen_rough_chk
        sta intercepted
        sta pen_ok
        lda opt_pen
        beq _no
        lda play_kind
        cmp #PK_SCRIM
        bne _no
        lda pat_mode
        bne _no
        lda #1
        sta pen_ok
        jsr pen_save
        .if DBG_PEN                     ; (tests: the same foul on every snap)
        lda #DBG_PEN - 1
        cmp #PEN_HOLD
        bcc pen_presnap
        bra _sch
        .endif
        jsr rand
        cmp #3
        bcs +
        lda #PEN_FALSE
        jmp pen_presnap
+       cmp #6
        bcs +
        lda #PEN_OFFSIDE
        jmp pen_presnap
+       ; a foul during the play, later
        jsr rand
        cmp #12
        bcs +
        lda #PEN_HOLD
        bra _sch
+       cmp #17
        bcs _no
        lda #PEN_DHOLD
_sch:   sta pen_sched_k
        lda #50
        jsr rand_below
        clc
        adc #20
        sta pen_sched
_no:    clc
        rts

pen_save:
        lda los_x
        sta sv_los
        lda los_x+1
        sta sv_los+1
        lda fd_x
        sta sv_fd
        lda fd_x+1
        sta sv_fd+1
        lda down
        sta sv_down
        lda spot_y
        sta sv_spot
        lda spot_y+1
        sta sv_spot+1
        rts

; delay of game: a person's offense waits too long before the snap (carry set)
pen_delay_tick:
        lda opt_pen
        beq _no
        lda play_kind
        cmp #PK_SCRIM
        bne _no
        lda pat_mode
        bne _no
        inc dg_t
        bne +
        inc dg_t+1
+       lda dg_t+1
        cmp #>DELAY_FRAMES
        bcc _no
        lda dg_t
        cmp #<DELAY_FRAMES
        bcc _no
        jsr pen_save
        lda #PEN_DELAY
        jmp pen_presnap
_no:    clc
        rts

; a foul before the snap (A): whistle, flag at the line, enforced at once (carry set)
pen_presnap:
        pha
        lda los_x
        sta sp0
        lda los_x+1
        sta sp0+1
        clc
        lda spot_y
        adc #60
        sta sp1
        lda spot_y+1
        adc #0
        sta sp1+1
        pla
        jsr pen_flag
        lda #WH_DOUBLE
        jsr whistle
        lda #0
        sta play_frame
        sta play_frame+1
        sta runoff
        jsr pen_enforce
        lda #<m_flag
        ldy #>m_flag
        jsr set_msg
        lda #GS_DEAD
        sta gstate
        lda #50
        sta gtimer
        sec
        rts

; a flag (A = kind) at sp0 / sp1, unless one is down already
pen_flag:
        ldx flag_on
        bne _out
        sta pen_kind
        tax
        lda off_team
        eor pk_side,x
        sta pen_team
        lda sp0
        sta pen_x
        lda sp0+1
        sta pen_x+1
        lda sp1
        sta pen_y
        lda sp1+1
        sta pen_y+1
        lda #1
        sta flag_on
        lda #<m_flag
        ldy #>m_flag
        jsr set_flash
        lda #120
        jsr crowd_bump
_out:   rts

; during the play (after sim_tick): the scheduled foul, roughing the passer
pen_live_tick:
        lda pen_ok
        beq _out
        lda ball_state
        cmp #BS_DEAD
        beq _out
        lda pen_sched
        beq _rough
        lda play_frame+1
        bne +
        lda play_frame
        cmp pen_sched
        bcc _rough
+       lda #0
        sta pen_sched
        ldx off_base                    ; at a lineman (holding) or a defensive back
        inx
        inx
        inx
        lda pen_sched_k
        cmp #PEN_HOLD
        beq +
        lda def_base
        clc
        adc #9
        tax
+       jsr pos_of
        lda pen_sched_k
        jsr pen_flag
_rough: lda pen_rough_chk
        bne _out
        lda thrown
        beq _out
        lda #1
        sta pen_rough_chk
        lda qb_idx
        sta gp3
        jsr nearest_def
        lda nd_d+1
        bne _out
        lda nd_d
        cmp #22
        bcs _out
        jsr rand
        cmp #40
        bcs _out
        ldx qb_idx
        jsr pos_of
        lda #PEN_ROUGH
        jsr pen_flag
_out:   ldx sim_i
        rts

; an incomplete pass (arrive_pass): pass interference when a defender was on the receiver
pen_dpi_check:
        lda pen_ok
        beq _out
        lda ball_y+1                    ; (not when the ball sailed out of bounds)
        bmi _out
        cmp #>FIELD_W
        bcc +
        bne _out
        lda ball_y
        cmp #<FIELD_W
        bcs _out
+       lda ball_x+1                    ; (nor past an end line: 0 .. 1919)
        bmi _out
        cmp #>1920
        bcc +
        bne _out
        lda ball_x
        cmp #<1920
        bcs _out
+       lda b_target
        cmp #NP
        bcs _out
        sta gp3
        jsr nearest_def
        lda nd_d+1
        bne _out
        lda nd_d
        cmp #26
        bcs _out
        jsr rand
        cmp #70
        bcs _out
        lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        lda #PEN_PI
        jsr pen_flag
_out:   rts

; a tackle (rules: carrier sim_i, tackler Y): now and then a face mask (keeps Y)
pen_tackle_check:
        lda pen_ok
        beq _out
        lda carrier_team
        cmp off_team
        bne _out
        phy
        jsr rand
        ply
        cmp #6
        bcs _out
        phy
        ldx sim_i
        jsr pos_of
        lda #PEN_MASK
        jsr pen_flag
        ply
_out:   ldx sim_i
        rts

;---------------------------------------------------------------------------------------
; the play is over with a flag down: carry set when the penalty is taken
pen_decide:
        ldx pen_kind
        lda pk_side,x
        bne _def
        ; the offense fouled: the defense declines it after a turnover, a loss of 10+, or
        ; a 3rd or 4th down that came up short (the down is used up / the ball is theirs)
        lda res_change
        bne _decl
        lda down
        cmp #3
        bcc +
        jsr pen_short
        bcs _decl
+       jsr play_gain                   ; signed yards in gp0
        lda gp0+1
        bpl _acc
        lda gp0
        cmp #<-9
        bcc _decl
_acc:   sec
        rts
_decl:  clc
        rts
_def:   ; the defense fouled: the offense keeps a touchdown; otherwise it takes the
        ; penalty unless the play itself gained as much and made a first down
        lda pk_flags,x
        and #PF_SPOT | PF_END
        bne _acc
        lda res_change                  ; a turnover (a pick-six too): the offense takes
        bne _acc                        ; the penalty and keeps the ball
        lda play_result
        cmp #PR_TD
        beq _decl
        jsr play_gain
        lda gp0+1
        bmi _acc
        lda gp0
        ldx pen_kind
        cmp pk_yds,x
        bcc _acc
        ldx off_dir                     ; ... and at or past the first-down marker?
        bne _left
        sec
        lda res_x
        sbc fd_x
        lda res_x+1
        sbc fd_x+1
        bra _sign
_left:  sec
        lda fd_x
        sbc res_x
        lda fd_x+1
        sbc res_x+1
_sign:  bmi _acc
        bra _decl

; carry set when the play ended short of the first-down marker (an incompletion too; a
; touchdown is not short)
pen_short:
        lda play_result
        cmp #PR_INCOMPLETE
        beq _yes
        cmp #PR_TD
        beq _no
        ldx off_dir
        bne _left
        sec                             ; attacking right: short if res_x < fd_x
        lda res_x
        sbc fd_x
        lda res_x+1
        sbc fd_x+1
        bmi _yes
        bra _no
_left:  sec                             ; attacking left: short if res_x > fd_x
        lda fd_x
        sbc res_x
        lda fd_x+1
        sbc res_x+1
        bmi _yes
_no:    clc
        rts
_yes:   sec
        rts

; yards gained on the play (res_x against the line of scrimmage, signed) -> gp0
play_gain:
        lda res_x
        sta gp0
        lda res_x+1
        sta gp0+1
; the same from x = gp0 (stats.asm: a strip sack's yards, to where the ball came loose)
x_gain:
        sec
        lda gp0
        sbc los_x
        sta gp0
        lda gp0+1
        sbc los_x+1
        sta gp0+1
        lda off_dir
        beq +
        sec
        lda #0
        sbc gp0
        sta gp0
        lda #0
        sbc gp0+1
        sta gp0+1
+       ldy #4                          ; / 16, keeping the sign
-       lda gp0+1
        cmp #$80
        ror gp0+1
        ror gp0
        dey
        bne -
        rts

; the penalty is taken: the down as it was at the snap, then the yardage
pen_enforce:
        lda sv_los
        sta los_x
        lda sv_los+1
        sta los_x+1
        lda sv_fd
        sta fd_x
        lda sv_fd+1
        sta fd_x+1
        lda sv_down
        sta down
        lda sv_spot
        sta spot_y
        lda sv_spot+1
        sta spot_y+1
        lda #0
        sta runoff
        lda #NX_SCRIM
        sta nx_kind
        jsr set_off_dir
        ldx pen_kind
        lda pk_side,x
        bne _def
        ; the offense: back, half the distance at most; the down again
        lda pk_yds,x
        ldx #1
        jsr move_los
        jmp _repeat
_def:   lda #1                          ; a period can't end on an accepted defensive foul
        sta untimed
        lda pk_flags,x
        and #PF_SPOT
        beq _end
        ; pass interference: the ball at the spot of the foul (the 1 at most)
        lda pen_x
        sta los_x
        lda pen_x+1
        sta los_x+1
        jsr clamp_los
        jsr _moved
        lda #<t_spot
        ldy #>t_spot
        jsr pen_l3_str
        jmp _fst
_end:   lda pk_flags,x
        and #PF_END
        beq _ahead
        lda res_x                       ; face mask: from where the run ended
        sta los_x
        lda res_x+1
        sta los_x+1
        jsr clamp_los
        lda los_x                       ; (the yards said are the penalty's)
        sta sv_los
        lda los_x+1
        sta sv_los+1
_ahead: ldx pen_kind
        lda pk_yds,x
        ldx #0
        jsr move_los
        jsr _moved
        ldx pen_kind
        lda pk_flags,x
        and #PF_FIRST
        bne _fst
        jsr reached_fd                  ; offside: a first down only past the marker
        bcs _fst
        bra _rep2
_repeat:
        jsr _moved
_rep2:  lda #<t_rep
        ldy #>t_rep
        jsr pen_l3_add
        lda down
        clc
        adc #'0'
        jsr pen_l3_chr
        ldx down
        lda t_ord_lo-1,x
        ldy t_ord_hi-1,x
        jsr pen_l3_add
        lda #<t_down_
        ldy #>t_down_
        jmp pen_l3_add
_fst:   jsr stats_fd                    ; (a first down by penalty)
        lda #<t_fdn
        ldy #>t_fdn
        jsr pen_l3_add
_first: jmp first_down

; "N YARDS - " from how far los_x moved from sv_los (or los_x went to res_x first)
_moved:
        sec
        lda los_x
        sbc sv_los
        sta gp0
        lda los_x+1
        sbc sv_los+1
        sta gp0+1
        bpl +
        sec
        lda #0
        sbc gp0
        sta gp0
        lda #0
        sbc gp0+1
        sta gp0+1
+       clc                             ; round to yards
        lda gp0
        adc #8
        sta gp0
        bcc +
        inc gp0+1
+       ldy #4
-       lsr gp0+1
        ror gp0
        dey
        bne -
        jsr stats_pen                   ; (gp0 = the yards)
        lda #0
        sta pen_l3
        ldx pen_kind
        lda pk_flags,x
        and #PF_SPOT
        bne _out
        lda gp0
        jsr pen_l3_num
        lda #<t_yds
        ldy #>t_yds
        jsr pen_l3_add
_out:   rts

; carry set when los_x has reached the first-down marker
reached_fd:
        ldx off_dir
        bne _left
        sec                             ; attacking right: los_x - fd_x >= 0
        lda los_x
        sbc fd_x
        lda los_x+1
        sbc fd_x+1
        bra _sign
_left:  sec                             ; attacking left: fd_x - los_x >= 0
        lda fd_x
        sbc los_x
        lda fd_x+1
        sbc los_x+1
_sign:  bmi _no
        sec
        rts
_no:    clc
        rts

; move los_x A yards: X = 0 ahead (toward the goal the offense attacks), 1 back; at most
; half the distance to that goal line
move_los:
        sta MULTINA
        lda #16
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda MULTOUT
        sta gp1
        lda MULTOUT+1
        sta gp1+1                       ; units
        txa
        eor off_dir                     ; 0: toward GOAL_R, 1: toward GOAL_L
        sta gp2
        bne _l
        sec
        lda #<GOAL_R
        sbc los_x
        sta gp0
        lda #>GOAL_R
        sbc los_x+1
        sta gp0+1
        bra _h
_l:     sec
        lda los_x
        sbc #<GOAL_L
        sta gp0
        lda los_x+1
        sbc #>GOAL_L
        sta gp0+1
_h:     lsr gp0+1                       ; half the distance
        ror gp0
        lda gp1+1
        cmp gp0+1
        bcc _go
        bne _half
        lda gp1
        cmp gp0
        bcc _go
_half:  lda gp0
        sta gp1
        lda gp0+1
        sta gp1+1
_go:    lda gp2
        bne _gl
        clc
        lda los_x
        adc gp1
        sta los_x
        lda los_x+1
        adc gp1+1
        sta los_x+1
        jmp clamp_los
_gl:    sec
        lda los_x
        sbc gp1
        sta los_x
        lda los_x+1
        sbc gp1+1
        sta los_x+1
        jmp clamp_los

; the penalty was declined: say so under the foul
pen_declined:
        lda #0
        sta pen_l3
        lda #<t_decl
        ldy #>t_decl
        jmp pen_l3_add

; pen_l3 string building
pen_l3_str:
        pha
        lda #0
        sta pen_l3
        pla
pen_l3_add:
        sta gp0
        sty gp0+1
        ldy #0
-       lda (gp0),y
        beq +
        phy
        jsr pen_l3_chr
        ply
        iny
        bne -
+       rts
pen_l3_chr:
        ldx #0
-       ldy pen_l3,x
        beq +
        inx
        bra -
+       sta pen_l3,x
        lda #0
        sta pen_l3+1,x
        rts
pen_l3_num:                             ; A = 0..99
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       pha
        txa
        beq +
        clc
        adc #'0'
        jsr pen_l3_chr
+       pla
        clc
        adc #'0'
        jmp pen_l3_chr

;---------------------------------------------------------------------------------------
; the referee comes out
pen_ref_start:
        lda #0
        sta banner_t
        ; his frames into the overlay area: walk x2, stand, the two signal frames, point
        ldx pen_kind
        lda pk_sig0,x
        sta ref_poses+3
        lda pk_sig1,x
        sta ref_poses+4
        ldx #0
-       phx
        lda ref_poses,x
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        lda #<REF_FRAME_BYTES
        sta MULTINB
        lda #>REF_FRAME_BYTES
        sta MULTINB+1
        lda #0
        sta MULTINB+2
        sta MULTINB+3
        clc
        lda MULTOUT
        adc #<ATTIC_REF
        sta ptr1
        lda MULTOUT+1
        adc #>ATTIC_REF
        sta ptr1+1
        lda MULTOUT+2
        adc #(ATTIC_REF >> 16) & $ff
        sta ptr1+2
        lda #ATTIC_REF >> 24
        sta ptr1+3
        txa
        sta MULTINA
        lda #0
        sta MULTINA+1
        clc
        lda MULTOUT
        adc #<OVL_CHIP
        sta ptr2
        lda MULTOUT+1
        adc #>OVL_CHIP
        sta ptr2+1
        lda MULTOUT+2
        adc #`OVL_CHIP
        sta ptr2+2
        lda #0
        sta ptr2+3
        #SET_LEN REF_FRAME_BYTES
        jsr big_copy
        plx
        inx
        cpx #6
        bne -
        ; the second line: who
        ldx pen_kind
        lda pk_side,x
        tax
        lda t_side_lo,x
        ldy t_side_hi,x
        sta gp0
        sty gp0+1
        ldy #0
        ldx #0
-       lda (gp0),y
        beq +
        sta pen_l2,x
        inx
        iny
        bra -
+       phx
        ldx pen_team
        jsr team_name_ptr
        sta gp0
        sty gp0+1
        plx
        ldy #0
-       lda (gp0),y
        sta pen_l2,x
        beq +
        inx
        iny
        bra -
+       ; the walk: from behind the offense out toward the near side, to the line
        lda #0
        sta ref_x
        sta ref_y
        sta ref_phase
        sta ref_t
        lda off_dir                     ; start 12 yards behind the line
        bne +
        sec
        lda los_x
        sbc #192
        sta ref_x+1
        lda los_x+1
        sbc #0
        bra ++
+       clc
        lda los_x
        adc #192
        sta ref_x+1
        lda los_x+1
        adc #0
+       sta ref_x+2
        lda #<300
        sta ref_y+1
        lda #>300
        sta ref_y+2
        lda off_dir                     ; steps: (target - start) * 4 (8.8 over 64 frames)
        bne +
        lda #<(192 * 4)
        ldx #>(192 * 4)
        bra ++
+       lda #<(-192 * 4)
        ldx #>(-192 * 4)
+       sta ref_dx
        stx ref_dx+1
        lda #<((REF_Y - 300) * 4)
        sta ref_dy
        lda #>((REF_Y - 300) * 4)
        sta ref_dy+1
        ; he points at the guilty team: toward the goal it defends
        lda pen_team
        jsr team_dir
        beq +
        lda #0
        bra ++
+       lda #$40
+       sta ref_flip
        ldx pen_kind
        lda pk_name_lo,x
        ldy pk_name_hi,x
        jsr set_msg
        lda #GS_PENALTY
        sta gstate
        rts
ref_poses:      .byte 0, 1, 2, 3, 4, 15

gs_penalty:
        jsr sim_dead_tick
        inc ref_t
        lda ref_phase
        bne _sig
        ; walking out
        jsr _step
        lda ref_t
        cmp #REF_WALK
        bcc _hud
        lda #1
        sta ref_phase
        lda #0
        sta ref_t
        lda #WH_SHORT
        jsr whistle
        bra _hud
_sig:   cmp #1
        bne _pt
        lda ref_t
        cmp #REF_SIGNAL
        bcc _hud
        lda #2
        sta ref_phase
        lda #0
        sta ref_t
        bra _hud
_pt:    lda ref_t
        cmp #REF_POINT
        bcc _hud
        lda #0
        sta flag_on
        jsr next_play
_hud:   jsr hud_score
        jmp hud_msg
; ref_x += ref_dx, ref_y += ref_dy (8.8 on 24 bits)
_step:  clc
        lda ref_x
        adc ref_dx
        sta ref_x
        lda ref_x+1
        adc ref_dx+1
        sta ref_x+1
        lda ref_dx+1
        and #$80
        beq +
        lda #$ff
+       adc ref_x+2
        sta ref_x+2
        clc
        lda ref_y
        adc ref_dy
        sta ref_y
        lda ref_y+1
        adc ref_dy+1
        sta ref_y+1
        lda ref_dy+1
        and #$80
        beq +
        lda #$ff
+       adc ref_y+2
        sta ref_y+2
        rts

; the referee (and his words above him), after the players
pen_draw:
        lda gstate
        cmp #GS_PENALTY
        beq +
        rts
+       lda ref_x+1
        sta pj_x
        lda ref_x+2
        sta pj_x+1
        lda ref_y+1
        sta pj_y
        lda ref_y+2
        sta pj_y+1
        jsr proj
        sec
        lda pj_line
        sbc #30
        sta obj_y
        lda pj_line+1
        sbc #0
        sta obj_y+1
        ; the frame
        lda ref_phase
        bne +
        lda ref_t
        lsr a
        lsr a
        lsr a
        and #1
        bra _f
+       cmp #1
        bne +
        lda ref_t
        cmp #12                         ; (a moment standing first)
        lda #2
        bcc _f
        lda ref_t
        lsr a
        lsr a
        lsr a
        lsr a
        and #1
        clc
        adc #3
        bra _f
+       lda #5
_f:     sta MULTINA                     ; char = OVL_CHAR0 + frame * 22
        lda #0
        sta MULTINA+1
        lda #22
        sta MULTINB
        lda #0
        sta MULTINB+1
        clc
        lda MULTOUT
        adc #<OVL_CHAR0
        sta pd_base
        lda MULTOUT+1
        adc #>OVL_CHAR0
        sta pd_base+1
        lda #4
        sta obj_h
        lda #1
        sta obj_force
        lda #0
        ldx ref_phase
        cpx #2
        bne +
        lda ref_flip
+       sta obj_flip
        ; left half at x - 16 (the right half's characters when mirrored)
        ldx #0
        lda obj_flip
        beq +
        ldx #11
+       stx pd_half
        txa
        clc
        adc pd_base
        sta obj_char
        lda pd_base+1
        adc #0
        sta obj_char+1
        sec
        lda pj_sx
        sbc #16
        sta obj_x
        lda pj_sx+1
        sbc #0
        sta obj_x+1
        lda obj_y
        pha
        lda obj_y+1
        pha
        jsr vid_obj
        pla
        sta obj_y+1
        pla
        sta obj_y
        lda pd_half
        eor #11
        clc
        adc pd_base
        sta obj_char
        lda pd_base+1
        adc #0
        sta obj_char+1
        lda pj_sx
        sta obj_x
        lda pj_sx+1
        sta obj_x+1
        jsr vid_obj
        lda #0
        sta obj_force
        lda ref_phase
        bne pen_box
        rts

; the words above the referee: five rows (a blank, the foul, who, the result, a blank)
pen_box:
        ldx pen_kind
        lda pk_name_lo,x
        ldy pk_name_hi,x
        jsr strlen
        sta pd_base
        lda #<pen_l2
        ldy #>pen_l2
        jsr strlen
        cmp pd_base
        bcc +
        sta pd_base
+       lda #<pen_l3
        ldy #>pen_l3
        jsr strlen
        cmp pd_base
        bcc +
        sta pd_base
+       lda pd_base
        clc
        adc #4
        sta pd_base                         ; box width
        ; rows: above the referee's head
        sec
        lda obj_y
        sbc #40
        sta pd_half
        lda obj_y+1
        sbc #0
        bpl +
        lda #0
        sta pd_half
+       lsr pd_half
        lsr pd_half
        lsr pd_half                         ; top row
        ; columns: centred on him, kept on the screen
        clc
        lda pj_sx
        adc vid_fine
        sta gp1
        lda pj_sx+1
        adc #0
        sta gp1+1
        ldx #3
-       lda gp1+1
        cmp #$80
        ror gp1+1
        ror gp1
        dex
        bne -
        lda pd_base
        lsr a
        sta tmp0
        sec
        lda gp1
        sbc tmp0
        sta gp1
        lda gp1+1
        sbc #0
        bmi _left
        bne _right
        lda gp1
        clc
        adc pd_base
        cmp #81
        bcc _cols
_right: sec
        lda #80
        sbc pd_base
        sta gp1
        bra _cols
_left:  lda #0
        sta gp1
_cols:  ; the panel, lifted over the players in its rows
        ldy #0
-       phy
        tya
        clc
        adc pd_half
        tay
        ldx gp1
        lda pd_base
        jsr ovt_lift
        ply
        iny
        cpy #5
        bne -
        ldy #0
-       phy
        tya
        clc
        adc pd_half
        tay
        ldx gp1
        jsr ovt_at
        lda #1
        sta ovt_ink
        lda #' '
        ldx pd_base
        jsr ovt_fill
        ply
        iny
        cpy #5
        bne -
        lda #4
        sta ovt_ink
        ldx pen_kind
        lda pk_name_lo,x
        ldy pk_name_hi,x
        ldx #1
        jsr _line
        lda #1
        sta ovt_ink
        lda #<pen_l2
        ldy #>pen_l2
        ldx #2
        jsr _line
        lda #13
        sta ovt_ink
        lda #<pen_l3
        ldy #>pen_l3
        ldx #3
; text A/Y centred on box row X
_line:  sta gp0
        sty gp0+1
        txa
        clc
        adc pd_half
        sta tmp6
        lda gp0
        ldy gp0+1
        jsr strlen
        sta tmp7
        sec
        lda pd_base
        sbc tmp7
        lsr a
        clc
        adc gp1
        tax
        ldy tmp6
        jsr ovt_at
        lda gp0
        ldy gp0+1
        jmp ovt_puts

; length of the string A/Y -> A
strlen:
        sta tmp0
        sty tmp1
        ldy #0
-       lda (tmp0),y
        beq +
        iny
        bne -
+       tya
        rts

; the flag on the ground (in sim_draw, before the players)
draw_flag:
        lda flag_on
        beq _out
        lda gstate
        cmp #GS_LIVE
        beq +
        cmp #GS_DEAD
        beq +
        cmp #GS_PENALTY
        bne _out
+       lda pen_x
        sta pj_x
        lda pen_x+1
        sta pj_x+1
        lda pen_y
        sta pj_y
        lda pen_y+1
        sta pj_y+1
        jsr proj
        sec
        lda pj_sx
        sbc #8
        sta obj_x
        lda pj_sx+1
        sbc #0
        sta obj_x+1
        sec
        lda pj_line
        sbc #6
        sta obj_y
        lda pj_line+1
        sbc #0
        sta obj_y+1
        lda #8
        jsr misc_char
        lda #1
        sta obj_h
        sta obj_force
        lda #0
        sta obj_flip
        jsr vid_obj
        lda #0
        sta obj_force
_out:   rts

;---------------------------------------------------------------------------------------
; the big banners: A = BN_*; its map and tiles come in from attic
BN_TD           = 0
BN_FG           = 1
BN_SAFETY       = 2
BN_INT          = 3
BN_FUMBLE       = 4
BN_SWITCH       = 5                     ; SWITCH SIDES (after the 1st and 3rd quarters, overtime)
BN_HALF         = 6                     ; HALF TIME! (stays up until fire: game.asm gs_half)
BANNER_FRAMES   = 150
banner_id:      .byte 0
banner_show:
        sta banner_id
        lsr a                           ; attic: ATTIC_BANNERS + A * $4000
        lsr a
        sta pd_base+1
        lda banner_id
        asl a
        asl a
        asl a
        asl a
        asl a
        asl a
        sta pd_base
        lda #<ATTIC_BANNERS
        sta ptr1
        clc
        lda #>ATTIC_BANNERS
        adc pd_base
        sta ptr1+1
        lda #(ATTIC_BANNERS >> 16) & $ff
        adc pd_base+1
        sta ptr1+2
        lda #ATTIC_BANNERS >> 24
        sta ptr1+3
        lda #<ovb_map
        sta ptr2
        lda #>ovb_map
        sta ptr2+1
        lda #0
        sta ptr2+2
        sta ptr2+3
        #SET_LEN BANNER_COLS * BANNER_ROWS
        jsr big_copy
        lda #<ATTIC_BANNERS + 512       ; (the tiles follow the map's 512 bytes)
        sta ptr1
        clc
        lda #>(ATTIC_BANNERS + 512)
        adc pd_base
        sta ptr1+1
        lda #(ATTIC_BANNERS >> 16) & $ff
        adc pd_base+1
        sta ptr1+2
        lda #ATTIC_BANNERS >> 24
        sta ptr1+3
        #SET_PTR2 OVL_CHIP
        ldx banner_id
        lda banner_tiles,x
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda #64
        sta MULTINB
        lda MULTOUT
        sta bc_len
        lda MULTOUT+1
        sta bc_len+1
        lda #0
        sta bc_len+2
        jsr big_copy
        lda #BANNER_FRAMES
        sta banner_t
        lda #8
        sta ovb_row
        rts

pn0:            .null "FALSE START"
pn1:            .null "OFFSIDE"
pn2:            .null "DELAY OF GAME"
pn3:            .null "HOLDING"
pn4:            .null "DEFENSIVE HOLDING"
pn5:            .null "PASS INTERFERENCE"
pn6:            .null "FACE MASK"
pn7:            .null "ROUGHING THE PASSER"
t_side_lo:      .byte <t_offn, <t_defn
t_side_hi:      .byte >t_offn, >t_defn
t_offn:         .null "OFFENSE - "
t_defn:         .null "DEFENSE - "
t_yds:          .null " YARDS - "
t_rep:          .null "REPEAT "
t_down_:        .null " DOWN"
t_fdn:          .null "FIRST DOWN"
t_spot:         .null "SPOT FOUL - "
t_decl:         .null "DECLINED"
m_flag:         .null "FLAG ON THE PLAY"

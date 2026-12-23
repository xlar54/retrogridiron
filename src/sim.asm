;=======================================================================================
; sim.asm - the players and the ball on the field.
;
; 22 players: team 0 is 0-10, team 1 is 11-21; slot s of team t is t * 11 + s. Positions
; are world units (1/16 yard) with an 8-bit fraction; X runs along the field (end lines 0
; and 1920, goal lines 160 and 1760), Y across it (sidelines 0 and 853). Velocities are
; 8.8 units a frame; speeds (p_spd) are 1/64 unit a frame.
;
;   sim_setup_scrimmage  formation for off_play / def_call at los_x, spot_y
;   sim_setup_kickoff    kickoff formation (kicking team = off_team, ball at los_x)
;   sim_setup_punt / sim_setup_fg
;   sim_lineup_done      carry set when everyone stands on his mark (or time's up)
;   sim_snap             start the play
;   sim_tick             one 50 Hz tick of a live play; play_result non-zero when it ends
;   sim_draw             all players, the ball, markers (between vid_begin and vid_flip)
;=======================================================================================

NP              = 22
SPOT_MIN_Y      = 377                   ; hash marks
SPOT_MAX_Y      = 476
FIELD_W         = 853
GOAL_L          = 160
GOAL_R          = 1760

; player states
ST_IDLE         = 0
ST_LINEUP       = 1
ST_BLOCK        = 2
ST_ENGAGED      = 3
ST_ROUTE        = 4
ST_PATH         = 5                     ; RB on his run path, before the ball arrives
ST_QB_HAND      = 6
ST_QB_DROP      = 7
ST_QB_POCKET    = 8
ST_CARRIER      = 9
ST_RUSH         = 10
ST_MAN          = 11
ST_ZONE         = 12
ST_SPY          = 13
ST_PURSUE       = 14
ST_DOWN         = 15
ST_CATCH        = 16
ST_HAWK         = 17                    ; defender going for a thrown ball
ST_DIVE         = 18
ST_HUMAN        = 19                    ; human-controlled defender
ST_RETURN       = 20                    ; kick returner waiting for the ball
ST_KICKER       = 21
ST_COVER        = 22                    ; kick coverage: run at the ball

; ball
BS_HELD         = 0
BS_AIR          = 1
BS_LOOSE        = 2                     ; on the ground (a kick), waiting for the returner
BS_DEAD         = 3
BK_PASS         = 0
BK_PITCH        = 1
BK_SNAP         = 2
BK_KICKOFF      = 3
BK_PUNT         = 4
BK_FG           = 5
BK_LOOSE        = 6                     ; a fumble bouncing

; play results
PR_NONE         = 0
PR_TACKLE       = 1
PR_OOB          = 2
PR_INCOMPLETE   = 3
PR_TD           = 4
PR_SAFETY       = 5
PR_TOUCHBACK    = 6
PR_FG_GOOD      = 7
PR_FG_MISS      = 8

; poses (player frame numbers)
PO_STAND        = 0
PO_RUN          = 1
PO_STANCE       = 5
PO_THROW        = 6
PO_DIVE         = 7
PO_DOWN         = 8
PO_CATCH        = 9

p_xf:   .fill NP
p_xl:   .fill NP
p_xh:   .fill NP
p_yf:   .fill NP
p_yl:   .fill NP
p_yh:   .fill NP
p_vxl:  .fill NP
p_vxh:  .fill NP
p_vyl:  .fill NP
p_vyh:  .fill NP
p_txl:  .fill NP
p_txh:  .fill NP
p_tyl:  .fill NP
p_tyh:  .fill NP
p_hxl:  .fill NP                        ; route origin
p_hxh:  .fill NP
p_hyl:  .fill NP
p_hyh:  .fill NP
p_spd:  .fill NP
p_state: .fill NP
p_asg:  .fill NP                        ; assignment from the playbook
p_link: .fill NP                        ; engaged / covered player
p_timer: .fill NP
p_cool: .fill NP
p_wp:   .fill NP                        ; waypoint byte offset
p_face: .fill NP                        ; 0 right, $40 left
p_anim: .fill NP
p_pose: .fill NP                        ; $ff = by movement, else a fixed pose
p_after: .fill NP                       ; state to go back to after an engagement
p_slot  = range(NP) % 11
slot_of: .byte p_slot

; play state
off_team:       .byte 0
off_dir:        .byte 0                 ; 0: offense attacks right (+X), 1: left
off_base:       .byte 0
def_base:       .byte 11
los_x:          .word 960
spot_y:         .word 426
off_play:       .byte 0
def_call:       .byte 0
play_kind:      .byte 0                 ; PK_*
play_frame:     .word 0
play_result:    .byte 0
res_x:          .word 0
res_y:          .word 0
res_team:       .byte 0                 ; team holding the ball at the end
res_change:     .byte 0                 ; 1: the ball changed hands (INT, kick)
res_lost:       .byte 0                 ; 1: the offense lost the ball at some point in the play
res_ez_gain:    .byte 0                 ; 1: the last change of hands was in the new team's own end zone
carrier:        .byte $ff
carrier_team:   .byte 0
ball_state:     .byte BS_DEAD
ball_kind:      .byte 0
ball_x:         .word 0
ball_y:         .word 0
ball_h:         .byte 0                 ; height in lines
b_xa:           .fill 3                 ; flight accumulators (8.8 on 16 bits)
b_ya:           .fill 3
b_sx:           .word 0                 ; flight steps
b_sy:           .word 0
b_t:            .byte 0
b_T:            .byte 0
b_H:            .byte 0
b_target:       .byte $ff               ; intended receiver
b_land_x:       .word 0
b_land_y:       .word 0
b_good:         .byte 0                 ; field goal: 1 = good
thrown:         .byte 0                 ; a forward pass has been thrown
qb_idx:         .byte 0
rb_idx:         .byte 0
human:          .byte $ff, $ff          ; player each team's human controls ($ff none)
human_team_in:  .byte 0, 0              ; input held, per team (set by game.asm)
human_team_new: .byte 0, 0              ; new presses
team_ctrl:      .byte 1, 0              ; 0 CPU, 1 player 1, 2 player 2
spin_t:         .byte 0
spin_cool:      .byte 0
kick_t:         .byte 0
kicked:         .byte 0                 ; 1: this play's punt or field goal was kicked
throw_pose_t:   .byte 0
target_pick:    .byte $ff               ; receiver the human QB would throw to now
lineup_t:       .byte 0
fd_x:           .word 0                 ; first-down marker ($ffff: none)

PK_SCRIM        = 0
PK_KICKOFF      = 1
PK_PUNT         = 2
PK_FG           = 3

;=======================================================================================
; small helpers
;=======================================================================================

; sp0 = X of player x (integer), sp1 = Y
pos_of:
        lda p_xl,x
        sta sp0
        lda p_xh,x
        sta sp0+1
        lda p_yl,x
        sta sp1
        lda p_yh,x
        sta sp1+1
        rts

; set player x's target to sp0 / sp1
target_at:
        lda sp0
        sta p_txl,x
        lda sp0+1
        sta p_txh,x
        lda sp1
        sta p_tyl,x
        lda sp1+1
        sta p_tyh,x
        rts

; set player x's position (and target) to sp0 / sp1
place_at:
        jsr target_at
        lda sp0
        sta p_xl,x
        lda sp0+1
        sta p_xh,x
        lda sp1
        sta p_yl,x
        lda sp1+1
        sta p_yh,x
        lda #0
        sta p_xf,x
        sta p_yf,x
        sta p_vxl,x
        sta p_vxh,x
        sta p_vyl,x
        sta p_vyh,x
        rts

; sp0 = los_x + along (sp2, signed, + = toward the offense's goal line ahead),
; sp1 = spot_y + dy (sp3), clamped inside the field
rel_pos:
        lda off_dir
        bne +
        clc
        lda los_x
        adc sp2
        sta sp0
        lda los_x+1
        adc sp2+1
        sta sp0+1
        bra ++
+       sec
        lda los_x
        sbc sp2
        sta sp0
        lda los_x+1
        sbc sp2+1
        sta sp0+1
+       clc
        lda spot_y
        adc sp3
        sta sp1
        lda spot_y+1
        adc sp3+1
        sta sp1+1
        jmp clamp_y

; clamp sp1 to 20 .. 833
clamp_y:
        lda sp1+1
        bmi _lo
        bne _hi
        lda sp1
        cmp #20
        bcc _lo
        rts
_hi:    lda sp1+1
        cmp #>833
        bcc _ok
        bne _set_hi
        lda sp1
        cmp #<833
        bcc _ok
_set_hi:
        lda #<833
        sta sp1
        lda #>833
        sta sp1+1
_ok:    rts
_lo:    lda #20
        sta sp1
        lda #0
        sta sp1+1
        rts

; A = signed byte * 8 -> sp2 (word)
half_yards:
        sta sp2
        lda #0
        bit sp2
        bpl +
        lda #$ff
+       sta sp2+1
        asl sp2
        rol sp2+1
        asl sp2
        rol sp2+1
        asl sp2
        rol sp2+1
        rts

; distance (octagonal estimate) between players x and y -> A/sp3 (word, saturates at
; $7fff); keeps X and Y
dist_xy:
        sec
        lda p_xl,x
        sbc p_xl,y
        sta sp2
        lda p_xh,x
        sbc p_xh,y
        sta sp2+1
        sec
        lda p_yl,x
        sbc p_yl,y
        sta sp3
        lda p_yh,x
        sbc p_yh,y
        sta sp3+1
        jmp dist_d

; distance from player x to the point sp0/sp1 -> sp3
dist_pt:
        sec
        lda sp0
        sbc p_xl,x
        sta sp2
        lda sp0+1
        sbc p_xh,x
        sta sp2+1
        sec
        lda sp1
        sbc p_yl,x
        sta sp3
        lda sp1+1
        sbc p_yh,x
        sta sp3+1
; sp2 = dx, sp3 = dy (signed) -> sp3 = max + 3/8 min of the magnitudes
dist_d:
        lda sp2+1
        bpl +
        sec
        lda #0
        sbc sp2
        sta sp2
        lda #0
        sbc sp2+1
        sta sp2+1
+       lda sp3+1
        bpl +
        sec
        lda #0
        sbc sp3
        sta sp3
        lda #0
        sbc sp3+1
        sta sp3+1
+       ; order: sp2 = max, sp3 = min
        lda sp2+1
        cmp sp3+1
        bcc _swap
        bne _ord
        lda sp2
        cmp sp3
        bcs _ord
_swap:  lda sp2
        ldz sp3
        sta sp3
        stz sp2
        lda sp2+1
        ldz sp3+1
        sta sp3+1
        stz sp2+1
        ldz #0
_ord:   ; min * 3 / 8
        lda sp3
        sta gp0
        lda sp3+1
        sta gp0+1
        asl sp3
        rol sp3+1
        clc
        lda sp3
        adc gp0
        sta sp3
        lda sp3+1
        adc gp0+1
        lsr a
        ror sp3
        lsr a
        ror sp3
        lsr a
        ror sp3
        sta sp3+1
        clc
        lda sp3
        adc sp2
        sta sp3
        lda sp3+1
        adc sp2+1
        sta sp3+1
        rts

; team of player A -> A (0/1)
team_of:
        cmp #11
        lda #0
        bcc +
        lda #1
+       rts

; A = random number 0 .. A-1 (A > 0)
rand_below:
        sta gp0
        jsr rand
        sta MULTINA
        lda gp0
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        sta MULTINA+2
        sta MULTINB+2
        sta MULTINA+3
        sta MULTINB+3
        lda MULTOUT+1
        rts

;=======================================================================================
; steering: velocity toward the target at the player's speed
;=======================================================================================
st_spd:         .byte 0                 ; speed for this steer (1/64 unit a frame)
st_dvx:         .word 0
st_dvy:         .word 0
st_acc:         .byte 3                 ; acceleration shift (3 = 1/8 a frame)

; steer player x toward its target at st_spd; then accel
steer:
        sec
        lda p_txl,x
        sbc p_xl,x
        sta sp0
        lda p_txh,x
        sbc p_xh,x
        sta sp0+1
        sec
        lda p_tyl,x
        sbc p_yl,x
        sta sp1
        lda p_tyh,x
        sbc p_yh,x
        sta sp1+1
; desired velocity along sp0/sp1 (a direction, any length) at st_spd -> st_dvx/st_dvy
steer_dir:
        lda sp0
        sta sp2
        lda sp0+1
        sta sp2+1
        lda sp1
        sta sp3
        lda sp1+1
        sta sp3+1
        jsr dist_d                      ; sp3 = length
        lda sp3+1
        bne _go
        lda sp3
        cmp #3
        bcs _go
        lda #0                          ; there: stand
        sta st_dvx
        sta st_dvx+1
        sta st_dvy
        sta st_dvy+1
        jmp accel
_go:    ; slow down over the last 24 units
        lda st_spd
        sta gp1
        lda sp3+1
        bne +
        lda sp3
        cmp #24
        bcs +
        lda st_spd                      ; spd * len / 24 (rough: spd * len * 11 >> 8)
        sta MULTINA
        lda sp3
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+2
        sta MULTINB+3
        lda MULTOUT                     ; (both bytes first: writing MULTINA changes MULTOUT)
        ldx MULTOUT+1
        sta MULTINA
        stx MULTINA+1
        lda #11
        sta MULTINB
        lda MULTOUT+1
        sta gp1
+       lda sp0
        sta gp2
        lda sp0+1
        sta gp2+1
        jsr _comp
        sta st_dvx
        stx st_dvx+1
        lda sp1
        sta gp2
        lda sp1+1
        sta gp2+1
        jsr _comp
        sta st_dvy
        stx st_dvy+1
        ldx sim_i
        jmp accel
; signed component gp2 * gp1 * 4 / sp3 -> A (lo) X (hi)
_comp:
        lda gp2+1
        php
        bpl +
        sec
        lda #0
        sbc gp2
        sta gp2
        lda #0
        sbc gp2+1
        sta gp2+1
+       lda gp1
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+2
        sta MULTINB+3
        lda gp2
        sta MULTINB
        lda gp2+1
        sta MULTINB+1
        lda MULTOUT                     ; product * 4 -> MULTINA, len -> MULTINB
        asl a
        sta gp3
        lda MULTOUT+1
        rol a
        sta gp3+1
        lda MULTOUT+2
        rol a
        sta gp0
        asl gp3
        rol gp3+1
        rol gp0
        lda gp3
        sta MULTINA
        lda gp3+1
        sta MULTINA+1
        lda gp0
        sta MULTINA+2
        lda sp3
        sta MULTINB
        lda sp3+1
        sta MULTINB+1
-       bit DIVBUSY
        bmi -
        lda DIVOUT+4
        ldx DIVOUT+5
        plp
        bpl +
        eor #$ff                        ; negate X:A
        clc
        adc #1
        pha
        txa
        eor #$ff
        adc #0
        tax
        pla
+       rts

; velocity of player sim_i += (st_dv - v) >> st_acc
accel:
        ldx sim_i
        sec
        lda st_dvx
        sbc p_vxl,x
        sta gp0
        lda st_dvx+1
        sbc p_vxh,x
        sta gp0+1
        jsr _shift
        clc
        lda p_vxl,x
        adc gp0
        sta p_vxl,x
        lda p_vxh,x
        adc gp0+1
        sta p_vxh,x
        sec
        lda st_dvy
        sbc p_vyl,x
        sta gp0
        lda st_dvy+1
        sbc p_vyh,x
        sta gp0+1
        jsr _shift
        clc
        lda p_vyl,x
        adc gp0
        sta p_vyl,x
        lda p_vyh,x
        adc gp0+1
        sta p_vyh,x
        rts
_shift:
        ldy st_acc
-       lda gp0+1
        cmp #$80
        ror gp0+1
        ror gp0
        dey
        bne -
        rts

; move player x by its velocity
integrate:
        clc
        lda p_xf,x
        adc p_vxl,x
        sta p_xf,x
        lda p_xl,x
        adc p_vxh,x
        sta p_xl,x
        lda #0
        bit p_vxh,x
        bpl +
        lda #$ff
+       adc p_xh,x
        sta p_xh,x
        clc
        lda p_yf,x
        adc p_vyl,x
        sta p_yf,x
        lda p_yl,x
        adc p_vyh,x
        sta p_yl,x
        lda #0
        bit p_vyh,x
        bpl +
        lda #$ff
+       adc p_yh,x
        sta p_yh,x
        rts

sim_i:          .byte 0

;=======================================================================================
; formations
;=======================================================================================

; common start of every setup
setup_common:
        lda #$ff                        ; (no motion unless the play has it)
        sta mo_idx
        sta mo_def
        lda #0
        sta mo_t
        lda off_team
        beq +
        lda #11
+       sta off_base
        eor #11
        sta def_base
        lda #$ff
        sta carrier
        sta b_target
        sta target_pick
        lda #BS_DEAD
        sta ball_state
        jsr live_clock_start
        lda #0
        sta play_result
        sta play_frame
        sta play_frame+1
        sta kicked
        sta thrown
        sta spin_t
        sta spin_cool
        sta res_change
        sta res_lost
        sta res_ez_gain
        sta lineup_t
        sta throw_pose_t
        sta ball_h
        sta kick_t
        sta fumbled
        sta kick_onside
        sta kick_human
        ldx #NP - 1
-       lda #ST_LINEUP
        sta p_state,x
        lda #$ff
        sta p_pose,x
        sta p_link,x
        lda #0
        sta p_timer,x
        sta p_cool,x
        sta p_asg,x
        dex
        bpl -
        lda off_base
        sta qb_idx
        inc a
        sta rb_idx
        lda #$ff
        sta human
        sta human+1
        rts

; offense slot y at (back sp2 positive) -> target; X = player
lineup_off:
        jsr rel_pos
        jmp target_at

; sp2 = -A (a byte "back" distance) as a word
neg_back:
        sta sp2
        lda #0
        sta sp2+1
        sec
        lda #0
        sbc sp2
        sta sp2
        lda #0
        sbc sp2+1
        sta sp2+1
        rts

sim_setup_scrimmage:
        jsr setup_common
        lda #PK_SCRIM
        sta play_kind
        ; play row
        lda off_play
        cmp #OPLAYS
        bcc +
        lda #0                          ; (2-point try uses its chosen scrimmage play)
+       sta MULTINA
        lda #PLAY_BYTES
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda MULTOUT
        sta play_row
        tax                             ; the play's formation -> cur_back / cur_dy
        ldy playbook+9,x
        lda form_off,y
        tax
        ldy #0
-       lda form_back,x
        sta cur_back,y
        lda form_dy_lo,x
        sta cur_dy_lo,y
        lda form_dy_hi,x
        sta cur_dy_hi,y
        inx
        iny
        cpy #11
        bne -
        ldx play_row                    ; the QB under center or in the shotgun
        lda cur_back
        ldy playbook+8,x
        beq +
        lda #SHOTGUN_BACK
+       sta qb_back
        ; offense
        ldy #0
_off:   tya
        clc
        adc off_base
        tax
        lda cur_back,y
        cpy #0
        bne +
        lda qb_back
+       jsr neg_back
        lda cur_dy_lo,y
        sta sp3
        lda cur_dy_hi,y
        sta sp3+1
        jsr lineup_off
        lda off_speed,y
        sta p_spd,x
        lda #A_BLOCK
        sta p_asg,x
        iny
        cpy #11
        bne _off
        ; assignments: QB, RB, TE, WR1, WR2, WR3
        ldx qb_idx
        lda #A_QB
        sta p_asg,x
        ldy play_row
        lda playbook+3,y
        ldx rb_idx
        sta p_asg,x
        lda playbook+4,y
        ldx off_base
        sta p_asg+7,x
        lda playbook+5,y
        sta p_asg+8,x
        lda playbook+6,y
        sta p_asg+9,x
        lda playbook+7,y
        sta p_asg+10,x
        ; motion: who, and how far across (half yards -> units)
        lda playbook+10,y
        beq _nomo
        sta mo_slot
        clc
        adc off_base
        sta mo_idx
        lda playbook+11,y
        sta mo_dy
        ldx #0
        cmp #$80
        bcc +
        dex
+       stx mo_dy+1
        asl mo_dy
        rol mo_dy+1
        asl mo_dy
        rol mo_dy+1
        asl mo_dy
        rol mo_dy+1
_nomo:  ; defense
        lda def_call
        sta MULTINA
        lda #11
        sta MULTINB
        lda MULTOUT
        sta def_row
        ldy #0
_def:   tya
        clc
        adc def_base
        tax
        phy
        tya
        clc
        adc def_row
        tay
        lda defcalls,y
        ply
        sta p_asg,x
        lda def_speed,y
        sta p_spd,x
        ; default spot: formation depth / dy
        lda def_depth,y
        sta sp2
        lda #0
        sta sp2+1
        lda def_dy_lo,y
        sta sp3
        lda def_dy_hi,y
        sta sp3+1
        lda p_asg,x
        and #$f0
        cmp #D_MAN
        bne _dz
        ; man: line up over the receiver (his dy), 6 yards off (LB 4)
        lda p_asg,x
        and #$0f
        phy
        tay
        lda cur_dy_lo,y
        sta sp3
        lda cur_dy_hi,y
        sta sp3+1
        ply
        lda #90
        cpy #7
        bcs +
        lda #56
+       sta sp2
        bra _dput
_dz:    cmp #D_ZONE
        bne _dput
        lda p_asg,x
        and #$0f
        phy
        tay
        lda zone_dy_lo,y
        sta sp3
        lda zone_dy_hi,y
        sta sp3+1
        tya
        asl a
        tay
        lda zone_depth+1,y              ; lined up no deeper than 140 (a word: 270 is
        bne _zdeep                      ; 256 + 14)
        lda zone_depth,y
        cmp #140
        bcc _zset
_zdeep: lda #140
_zset:  sta sp2
        ply
_dput:  lda p_asg,x
        cmp #D_RUSH
        bne +
        cpy #4                          ; blitzing linebackers creep up
        bcc +
        lda #44
        sta sp2
+       jsr rel_pos
        jsr target_at
        iny
        cpy #11
        bne _def
        ; the defender in man coverage on the man in motion follows him across
        lda mo_idx
        bmi _out
        lda mo_slot
        ora #D_MAN
        sta tmp0
        ldx def_base
        ldy #11
-       lda p_asg,x
        cmp tmp0
        beq +
        inx
        dey
        bne -
        rts
+       stx mo_def
_out:   rts
play_row:       .byte 0
def_row:        .byte 0
form_off:       .byte range(0, FORMATIONS * 11, 11)
cur_back:       .fill 11                ; this play's formation
cur_dy_lo:      .fill 11
cur_dy_hi:      .fill 11
mo_idx:         .byte $ff               ; the player in motion ($ff: none this play)
mo_slot:        .byte 0
mo_dy:          .word 0                 ; how far across he goes (units)
mo_def:         .byte $ff               ; the defender who follows him ($ff: none, a zone)
mo_t:           .byte 0                 ; frames since the offense set

;---------------------------------------------------------------------------------------
; before the snap, once a frame: the man in motion jogs across (after a moment set)
MOTION_WAIT     = 12
sim_motion:
        lda mo_idx
        bmi _out
        lda mo_t
        cmp #255
        beq +
        inc mo_t
+       lda mo_t
        cmp #MOTION_WAIT
        bcc _out
        bne _move
        ldx mo_idx                      ; go: his mark across the field
        jsr pos_of
        clc
        lda sp1
        adc mo_dy
        sta sp1
        lda sp1+1
        adc mo_dy+1
        sta sp1+1
        jsr clamp_y
        jsr target_at
_move:  ldx mo_idx
        lda #MOTION_SPEED
        jsr _step
        ldx mo_def                      ; man coverage: his defender goes with him
        bmi _out
        lda off_team                    ; (unless a person has him: he moves him)
        eor #1
        tay
        lda team_ctrl,y
        beq +
        txa
        cmp human,y
        beq _out
+       ldy mo_idx
        lda p_yl,y
        sta p_tyl,x
        lda p_yh,y
        sta p_tyh,x
        lda #MOTION_SPEED + 16
        jsr _step
_out:   rts
_step:  stx sim_i
        sta st_spd
        lda #2
        sta st_acc
        jsr steer
        ldx sim_i
        jsr integrate
        jsr anim_player
        lda #3
        sta st_acc
        ldx sim_i
        jmp face_pre

;---------------------------------------------------------------------------------------
; before the snap, once a frame: a person moves his man, the one he gets at the snap (the
; QB on offense, the middle linebacker on defense), and the triangle shows him. The QB may
; shuffle back and along the line (PRE_BOX units from his mark), but a step toward the
; line is a false start; a defender who goes into the neutral zone is offside. Without
; fouls (penalties off, a try) they are just stopped there. Carry set when a foul stopped
; the play.
PRE_BOX         = 40
PRE_FWD         = 6                     ; the QB's step toward the line that is a false start
NEUTRAL         = 8                     ; defenders stay this far from the line
ph_team:        .byte 0
pre_pick:       .byte $ff, $ff          ; each team's man on defense before the snap

sim_presnap_human:
        lda play_kind
        bne _none
        ldy #0
_t:     sty ph_team
        lda team_ctrl,y
        beq _n
        cpy off_team
        bne _d
        lda qb_idx
        bra _set
_d:     lda pre_pick,y                  ; defense: the middle linebacker at first (gs_lineup
        cmp #NP                         ; clears the pick); fire moves to the next defender
        bcc _dsw                        ; (line, backers, corners, safeties, around)
        lda def_base
        clc
        adc #5
        sta pre_pick,y
_dsw:   lda human_team_new,y
        and #JOY_FIRE
        beq _dk
        ldx pre_pick,y                  ; the one he leaves stops where he is
        lda #0
        sta p_vxl,x
        sta p_vxh,x
        sta p_vyl,x
        sta p_vyh,x
        inx
        txa
        sec
        sbc def_base
        cmp #11
        bcc +
        ldx def_base
+       txa
        sta pre_pick,y
        phy
        lda #SFX_BLIP
        jsr sfx_play
        ply
_dk:    lda pre_pick,y
_set:   sta human,y
        sta sim_i
        lda human_team_in,y
        jsr joy_vec
        bne _mv
        ldx sim_i
        jsr ai_idle
        bra _int
_mv:    ldx sim_i
        lda p_spd,x
        lsr a
        sta st_spd
        lda #2
        sta st_acc
        jsr steer_dir
_int:   ldx sim_i
        jsr integrate
        ldx sim_i
        jsr anim_player
        lda #3
        sta st_acc
        ldx sim_i
        jsr face_pre
        ldx sim_i
        jsr ph_rules
        bcs _out
_n:     ldy ph_team
        iny
        cpy #2
        bne _t
_none:  clc
_out:   rts

; the limits for player X (team ph_team); carry set when a foul was called
ph_rules:
        lda ph_team
        cmp off_team
        beq +
        jmp _def
+       lda p_txl,x                     ; the QB: toward the line from his mark
        sta gp2
        lda p_txh,x
        sta gp2+1
        jsr ph_dx
        lda gp0+1
        bmi _qback
        bne _qfwd
        lda gp0
        cmp #PRE_FWD + 1
        bcc _qlat
_qfwd:  jsr ph_fouls
        bcc +
        lda #PEN_FALSE
        jmp ph_foul
+       lda #PRE_FWD
        jsr ph_setx
        bra _qlat
_qback: cmp #$ff
        bne +
        lda gp0
        cmp #<-PRE_BOX
        bcs _qlat
+       lda #<-PRE_BOX
        jsr ph_setx
_qlat:  sec                             ; along the line: PRE_BOX from his mark
        lda p_yl,x
        sbc p_tyl,x
        sta gp0
        lda p_yh,x
        sbc p_tyh,x
        sta gp0+1
        bmi _up
        bne _dn
        lda gp0
        cmp #PRE_BOX + 1
        bcc _ok
_dn:    clc
        lda p_tyl,x
        adc #PRE_BOX
        sta p_yl,x
        lda p_tyh,x
        adc #0
        sta p_yh,x
        bra _sty
_up:    cmp #$ff
        bne +
        lda gp0
        cmp #<-PRE_BOX
        bcs _ok
+       sec
        lda p_tyl,x
        sbc #PRE_BOX
        sta p_yl,x
        lda p_tyh,x
        sbc #0
        sta p_yh,x
_sty:   lda #0
        sta p_vyl,x
        sta p_vyh,x
_ok:    clc
        rts
_def:   lda los_x                       ; a defender: NEUTRAL beyond the line at least
        sta gp2
        lda los_x+1
        sta gp2+1
        jsr ph_dx
        lda gp0+1
        bmi _offs
        bne _field
        lda gp0
        cmp #NEUTRAL
        bcs _field
_offs:  jsr ph_fouls
        bcc +
        lda #PEN_OFFSIDE
        jmp ph_foul
+       lda #NEUTRAL
        jsr ph_setx
_field: jsr pos_of                      ; on the field
        jsr clamp_y
        lda sp1
        sta p_yl,x
        lda sp1+1
        sta p_yh,x
        clc
        rts

; gp0 = p_x - gp2 of player X, positive toward the offense's attack
ph_dx:
        sec
        lda p_xl,x
        sbc gp2
        sta gp0
        lda p_xh,x
        sbc gp2+1
        sta gp0+1
        lda off_dir
        beq +
        jsr ph_neg
+       rts
ph_neg: sec
        lda #0
        sbc gp0
        sta gp0
        lda #0
        sbc gp0+1
        sta gp0+1
        rts

; player X stops at gp2 + A (a signed byte, positive toward the offense's attack)
ph_setx:
        sta gp0
        ldy #0
        cmp #$80
        bcc +
        dey
+       sty gp0+1
        lda off_dir
        beq +
        jsr ph_neg
+       clc
        lda gp2
        adc gp0
        sta p_xl,x
        lda gp2+1
        adc gp0+1
        sta p_xh,x
        lda #0
        sta p_vxl,x
        sta p_vxh,x
        rts

; carry set when fouls are called on this down (penalties on, not a try)
ph_fouls:
        lda opt_pen
        beq _no
        lda pat_mode
        bne _no
        sec
        rts
_no:    clc
        rts

; a person's foul before the snap (A = kind): flag, whistle, enforced (carry set)
ph_foul:
        pha
        lda #0
        sta flag_on
        jsr pen_save
        pla
        jmp pen_presnap

; carry set when the man in motion (if any) is nearly across: the computer snaps then
motion_ready:
        lda mo_idx
        bmi _yes
        lda mo_t
        cmp #120
        bcs _yes
        cmp #MOTION_WAIT + 1
        bcc _no
        ldx mo_idx
        lda p_txl,x
        sta sp0
        lda p_txh,x
        sta sp0+1
        lda p_tyl,x
        sta sp1
        lda p_tyh,x
        sta sp1+1
        jsr dist_pt
        lda sp3+1
        bne _no
        lda sp3
        cmp #48
        bcs _no
_yes:   sec
        rts
_no:    clc
        rts
qb_back:        .byte 0

sim_setup_kickoff:
        jsr setup_common
        lda #PK_KICKOFF
        sta play_kind
        lda #<426
        sta spot_y
        lda #>426
        sta spot_y+1
        ldy #0
_k:     tya
        clc
        adc off_base
        tax
        lda ko_k_back,y
        jsr neg_back
        lda ko_k_dy_lo,y
        sta sp3
        lda ko_k_dy_hi,y
        sta sp3+1
        jsr lineup_off
        lda #168
        sta p_spd,x
        lda #A_COVER
        sta p_asg,x
        iny
        cpy #11
        bne _k
        ldx off_base
        lda #A_KICK
        sta p_asg,x
        ldy #0
_r:     tya
        clc
        adc def_base
        tax
        tya
        asl a
        phy
        tay
        lda ko_r_depth,y
        sta sp2
        lda ko_r_depth+1,y
        sta sp2+1
        ply
        lda ko_r_dy_lo,y
        sta sp3
        lda ko_r_dy_hi,y
        sta sp3+1
        jsr rel_pos
        jsr target_at
        lda #160
        sta p_spd,x
        lda #D_KBLOCK
        sta p_asg,x
        iny
        cpy #11
        bne _r
        lda def_base
        clc
        adc #KO_RETURNER
        tax
        lda #D_KRET
        sta p_asg,x
        lda #178
        sta p_spd,x
        rts

; A = the punter's depth -> A, no deeper than 1.5 yards inside his own end line (deep in
; his own end the punter stands short; keeps X and Y)
punter_back:
        sta gp0
        lda off_dir
        bne +
        lda los_x                       ; attacking right: the end line is x = 0
        sta gp1
        lda los_x+1
        sta gp1+1
        bra ++
+       sec                             ; attacking left: x = 1920
        lda #<1920
        sbc los_x
        sta gp1
        lda #>1920
        sbc los_x+1
        sta gp1+1
+       sec                             ; room = distance - 24
        lda gp1
        sbc #24
        sta gp1
        lda gp1+1
        sbc #0
        bmi _zero
        bne _keep                       ; (256 or more: room enough)
        lda gp1
        cmp gp0
        bcs _keep
        rts                             ; the room
_zero:  lda #0
        rts
_keep:  lda gp0
        rts

sim_setup_punt:
        jsr setup_common
        lda #PK_PUNT
        sta play_kind
        ldy #0
_o:     tya
        clc
        adc off_base
        tax
        lda pu_o_back,y
        cpy #0
        bne +
        jsr punter_back
+       jsr neg_back
        lda pu_o_dy_lo,y
        sta sp3
        lda pu_o_dy_hi,y
        sta sp3+1
        jsr lineup_off
        lda off_speed,y
        sta p_spd,x
        lda #A_BLOCK
        sta p_asg,x
        iny
        cpy #11
        bne _o
        ldx off_base                    ; gunners cover
        lda #A_COVER
        sta p_asg+8,x
        sta p_asg+9,x
        lda #A_KICK
        sta p_asg,x
        ldy #0
_d:     tya
        clc
        adc def_base
        tax
        tya
        asl a
        phy
        tay
        lda pu_d_depth,y
        sta sp2
        lda pu_d_depth+1,y
        sta sp2+1
        ply
        lda pu_d_dy_lo,y
        sta sp3
        lda pu_d_dy_hi,y
        sta sp3+1
        jsr rel_pos
        jsr target_at
        lda def_speed,y
        sta p_spd,x
        lda #D_KRUSH
        cpy #4
        bcc +
        lda #D_KBLOCK
+       sta p_asg,x
        iny
        cpy #11
        bne _d
        lda def_base
        clc
        adc #PUNT_RETURNER
        tax
        lda #D_KRET
        sta p_asg,x
        rts

sim_setup_fg:
        jsr setup_common
        lda #PK_FG
        sta play_kind
        lda #<426
        sta spot_y
        lda #>426
        sta spot_y+1
        ldy #0
_o:     tya
        clc
        adc off_base
        tax
        lda fg_o_back,y
        jsr neg_back
        lda fg_o_dy_lo,y
        sta sp3
        lda fg_o_dy_hi,y
        sta sp3+1
        jsr lineup_off
        lda #120
        sta p_spd,x
        lda #A_BLOCK
        sta p_asg,x
        iny
        cpy #11
        bne _o
        ldx off_base
        lda #A_KICK
        sta p_asg,x
        ldy #0
_d:     tya
        clc
        adc def_base
        tax
        lda def_depth,y
        cmp #40
        bcc +
        lda #40
+       sta sp2
        lda #0
        sta sp2+1
        lda def_dy_lo,y
        sta sp3
        lda def_dy_hi,y
        sta sp3+1
        jsr rel_pos
        jsr target_at
        lda def_speed,y
        sta p_spd,x
        lda #D_KRUSH
        sta p_asg,x
        iny
        cpy #11
        bne _d
        rts

; sim_lineup: walk everyone to his mark; carry set when all are there (or 3 s passed)
lu_left:        .byte 0                 ; players not there yet (steer uses the gp scratch)
sim_lineup:
        inc lineup_t
        lda #0
        sta lu_left                         ; not yet there
        ldx #0
_l:     stx sim_i
        lda #220
        sta st_spd
        lda #2
        sta st_acc
        jsr steer
        ldx sim_i
        jsr integrate
        jsr pos_of
        lda p_txl,x
        sta sp0
        lda p_txh,x
        sta sp0+1
        lda p_tyl,x
        sta sp1
        lda p_tyh,x
        sta sp1+1
        jsr dist_pt
        lda sp3+1
        bne +
        lda sp3
        cmp #6
        bcc ++
+       inc lu_left
+       ldx sim_i
        jsr face_pre
        inx
        cpx #NP
        bne _l
        lda #3
        sta st_acc
        lda lu_left
        beq _done
        lda lineup_t
        cmp #150
        bcs _done
        clc
        rts
_done:  ; snap everyone to the mark
        ldx #0
-       lda p_txl,x
        sta sp0
        lda p_txh,x
        sta sp0+1
        lda p_tyl,x
        sta sp1
        lda p_tyh,x
        sta sp1+1
        jsr place_at
        jsr face_pre
        lda #PO_STAND
        sta p_pose,x
        inx
        cpx #NP
        bne -
        ; linemen in a stance
        lda play_kind
        bne +
        ldx off_base
        lda #PO_STANCE
        sta p_pose+2,x
        sta p_pose+3,x
        sta p_pose+4,x
        sta p_pose+5,x
        sta p_pose+6,x
        ldx def_base
        sta p_pose+0,x
        sta p_pose+1,x
        sta p_pose+2,x
        sta p_pose+3,x
+       ; the ball at the center (or the kicker's tee)
        lda #BS_HELD
        sta ball_state
        lda off_base
        clc
        adc #2
        ldx play_kind
        cpx #PK_KICKOFF
        bne +
        lda #$fe                        ; on the tee
+       sta carrier
        lda off_team                    ; (the triangles' colours go by the ball's team)
        sta carrier_team
        lda los_x
        sta ball_x
        lda los_x+1
        sta ball_x+1
        lda spot_y
        sta ball_y
        lda spot_y+1
        sta ball_y+1
        sec
        rts

; ---------------------------------------------------------------------------------------
; the huddles while the plays are called: each team in a ring 8 yards back from the ball
; on its own side, everyone facing the middle
HUDDLE_BACK     = 128                   ; 8 yards
HUDDLE_RX       = 36                    ; the ring's radii (world units; Y looks flatter)
HUDDLE_RY       = 72
HUDDLE_HOLD     = 20                    ; frames the ring stands before it breaks
hd_x:   .for k in range(11)
        .byte round(HUDDLE_RX * cos(2 * 3.14159265 * k / 11 + 0.3)) & $ff
        .endfor
hd_y:   .for k in range(11)
        .byte round(HUDDLE_RY * sin(2 * 3.14159265 * k / 11 + 0.3)) & $ff
        .endfor
hd_face:        .fill NP                ; the way each faces once there
hd_cx:          .word 0, 0              ; each team's ring centre
hd_cy:          .word 0
huddle_t:       .byte 0                 ; frames since the huddle began (stops at 255)
huddle_in:      .byte 0                 ; frames everyone has been in the ring

sim_huddle_setup:
        lda #0
        sta huddle_t
        sta huddle_in
        lda #$ff
        sta human
        sta human+1
        sta carrier
        sta target_pick
        ; ring centres: x = los -/+ 8 yards (offense back, defense ahead), y = the spot
        ldy #0                          ; y: team
_c:     tya
        asl a
        tax                             ; x: word index
        tya
        cmp off_team
        php
        lda off_dir                     ; 0: attacking right
        plp
        beq +
        eor #1                          ; the defense: the other way
+       cmp #0
        bne _r
        sec                             ; back = toward lower x
        lda los_x
        sbc #<HUDDLE_BACK
        sta hd_cx,x
        lda los_x+1
        sbc #>HUDDLE_BACK
        sta hd_cx+1,x
        bra _cl
_r:     clc
        lda los_x
        adc #<HUDDLE_BACK
        sta hd_cx,x
        lda los_x+1
        adc #>HUDDLE_BACK
        sta hd_cx+1,x
_cl:    lda hd_cx+1,x                   ; keep it on the field (48 .. 1872)
        bmi _lo
        bne +
        lda hd_cx,x
        cmp #48
        bcs +
_lo:    lda #48
        sta hd_cx,x
        lda #0
        sta hd_cx+1,x
+       lda hd_cx+1,x
        cmp #>1872
        bcc +
        bne _hi
        lda hd_cx,x
        cmp #<1872
        bcc +
_hi:    lda #<1872
        sta hd_cx,x
        lda #>1872
        sta hd_cx+1,x
+       iny
        cpy #2
        bne _c
        lda spot_y                      ; y: the spot, kept 80 from the sidelines
        sta hd_cy
        lda spot_y+1
        sta hd_cy+1
        bne +
        lda hd_cy
        cmp #80
        bcs +
        lda #80
        sta hd_cy
+       lda hd_cy+1
        cmp #>(FIELD_W - 80)
        bcc +
        bne _yh
        lda hd_cy
        cmp #<(FIELD_W - 80)
        bcc +
_yh:    lda #<(FIELD_W - 80)
        sta hd_cy
        lda #>(FIELD_W - 80)
        sta hd_cy+1
+       ; everyone's place in his ring
        ldx #0
_p:     lda #ST_LINEUP
        sta p_state,x
        lda #$ff
        sta p_pose,x
        sta p_link,x
        lda #0
        sta p_timer,x
        sta p_cool,x
        ldy #0                          ; y: team, then the slot 0-10
        txa
        jsr team_of
        beq +
        ldy #2
+       sty hd_w
        txa
        cpx #11
        bcc +
        sbc #11
+       tay
        lda hd_x,y                      ; x = centre + hd_x (signed)
        sta sp2
        and #$80
        beq +
        lda #$ff
+       sta sp2+1
        phy
        ldy hd_w
        clc
        lda hd_cx,y
        adc sp2
        sta sp0
        lda hd_cx+1,y
        adc sp2+1
        sta sp0+1
        ply
        lda #0                          ; face the middle
        bit sp2+1
        bmi +
        lda #$40
+       sta hd_face,x
        lda hd_y,y
        sta sp2
        and #$80
        beq +
        lda #$ff
+       sta sp2+1
        clc
        lda hd_cy
        adc sp2
        sta sp1
        lda hd_cy+1
        adc sp2+1
        sta sp1+1
        jsr target_at
        inx
        cpx #NP
        bne _p
        rts
hd_w:   .byte 0

; walk to the huddles; carry set once everyone has stood there HUDDLE_HOLD frames (or
; the huddle has taken 5 s)
sim_huddle:
        lda huddle_t
        cmp #255
        beq +
        inc huddle_t
+       lda #0
        sta lu_left
        ldx #0
_l:     stx sim_i
        lda #200
        sta st_spd
        lda #2
        sta st_acc
        jsr steer
        ldx sim_i
        jsr integrate
        lda p_txl,x
        sta sp0
        lda p_txh,x
        sta sp0+1
        lda p_tyl,x
        sta sp1
        lda p_tyh,x
        sta sp1+1
        jsr dist_pt
        lda sp3+1
        bne _far
        lda sp3
        cmp #8
        bcs _far
        jsr place_at                    ; there: stand still, facing in
        lda #PO_STAND
        sta p_pose,x
        lda hd_face,x
        sta p_face,x
        bra _n
_far:   inc lu_left
        lda #$ff
        sta p_pose,x
_n:     ldx sim_i
        inx
        cpx #NP
        bne _l
        lda #3
        sta st_acc
        lda huddle_t
        cmp #250
        bcs _go
        lda lu_left
        beq +
        lda #0
        sta huddle_in
        clc
        rts
+       inc huddle_in
        lda huddle_in
        cmp #HUDDLE_HOLD
        bcs _go
        clc
        rts
_go:    sec
        rts

; face toward the opponents' goal (offense) or own (defense) before the snap
face_pre:
        txa
        jsr team_of
        ldy off_dir                     ; offense: its attack direction
        cmp off_team
        beq +
        tya                             ; defense faces the other way
        eor #1
        tay
+       lda #0
        cpy #0
        beq +
        lda #$40
+       sta p_face,x
        rts

;=======================================================================================
; the snap
;=======================================================================================
sim_snap:
        lda #0
        sta play_frame
        sta play_frame+1
        jsr live_clock_start
        ldx #0
_p:     lda #$ff
        sta p_pose,x
        lda #0
        sta p_timer,x
        sta p_cool,x
        jsr pos_of
        lda sp0
        sta p_hxl,x
        lda sp0+1
        sta p_hxh,x
        lda sp1
        sta p_hyl,x
        lda sp1+1
        sta p_hyh,x
        lda #0
        sta p_wp,x
        txa
        jsr team_of
        cmp off_team
        beq _o
        jsr snap_def
        bra _n
_o:     jsr snap_off
_n:     inx
        cpx #NP
        bne _p
        ; kicks: the ball
        lda play_kind
        cmp #PK_KICKOFF
        bne +
        jsr kick_kickoff
        bra _h
+       cmp #PK_SCRIM
        beq _scr
        ; punt / field goal: snap to the punter / holder
        ldx off_base
        lda play_kind
        cmp #PK_FG
        bne +
        inx                             ; holder (slot 1)
+       stx b_target
        jsr pos_of
        lda #14
        sta b_T
        lda #5
        sta b_H
        lda #BK_SNAP
        jsr throw_to_pos
        lda #40
        sta kick_t
        bra _h
_scr:   ; scrimmage: the QB has the ball
        lda qb_idx
        sta carrier
        lda off_team
        sta carrier_team
        lda #BS_HELD
        sta ball_state
_h:     ; human control at the snap
        jsr human_snap
        lda #SFX_HIKE
        jmp sfx_play

; offense player x at the snap
snap_off:
        lda p_asg,x
        cmp #A_KICK
        beq _kick
        cmp #A_COVER
        beq _cover
        cmp #A_QB
        beq _qb
        cmp #A_CARRY
        beq _carry
        cmp #A_ROUTE
        bcs _route
        lda #ST_BLOCK
        sta p_state,x
        rts
_kick:  lda #ST_KICKER
        sta p_state,x
        rts
_cover: lda #ST_COVER
        sta p_state,x
        lda #20                         ; (they wait for the kick)
        sta p_timer,x
        rts
_route: lda #ST_ROUTE
        sta p_state,x
        rts
_carry: lda #ST_PATH
        sta p_state,x
        ldy play_row
        lda playbook,y                  ; draw: wait first
        lda playbook+2,y
        cmp #PATH_DRAW
        bne +
        lda #30
        sta p_timer,x
+       rts
_qb:    ldy play_row
        lda playbook,y
        cmp #PT_PASS
        beq _pass
        cmp #PT_PITCH
        beq _pitch
        lda #ST_QB_HAND
        sta p_state,x
        lda playbook+1,y                ; drop before the hand-off (draw)
        sta p_timer,x
        rts
_pitch: lda #ST_QB_HAND
        sta p_state,x
        lda #$ff
        sta p_timer,x                   ; $ff = pitch
        rts
_pass:  lda #ST_QB_DROP
        sta p_state,x
        ; drop target: drop units behind
        lda p_xl,x
        sta sp0
        lda p_xh,x
        sta sp0+1
        lda playbook+1,y
        sta gp0
        lda off_dir
        bne +
        sec
        lda sp0
        sbc gp0
        sta sp0
        lda sp0+1
        sbc #0
        sta sp0+1
        bra ++
+       clc
        lda sp0
        adc gp0
        sta sp0
        lda sp0+1
        adc #0
        sta sp0+1
+       lda p_yl,x
        sta sp1
        lda p_yh,x
        sta sp1+1
        jmp target_at

; defense player x at the snap
snap_def:
        lda p_asg,x
        cmp #D_KBLOCK
        beq _blk
        cmp #D_KRET
        beq _ret
        cmp #D_KRUSH
        beq _rush
        cmp #D_SPY
        beq _spy
        and #$f0
        cmp #D_MAN
        beq _man
        cmp #D_ZONE
        beq _zone
        lda play_kind                   ; D_RUSH (0) on scrimmage plays
        bne _blk
_rush:  lda #ST_RUSH
        sta p_state,x
        rts
_blk:   lda #ST_BLOCK
        sta p_state,x
        rts
_ret:   lda #ST_RETURN
        sta p_state,x
        rts
_spy:   lda #ST_SPY
        sta p_state,x
        lda #18
        sta p_timer,x
        rts
_man:   lda p_asg,x
        and #$0f
        clc
        adc off_base
        sta p_link,x
        lda #ST_MAN
        sta p_state,x
        rts
_zone:  lda #ST_ZONE
        sta p_state,x
        ; zone point from the line of scrimmage
        lda p_asg,x
        and #$0f
        tay
        lda zone_dy_lo,y
        sta sp3
        lda zone_dy_hi,y
        sta sp3+1
        tya
        asl a
        tay
        lda zone_depth,y
        sta sp2
        lda zone_depth+1,y
        sta sp2+1
        jsr rel_pos
        lda sp0                         ; ai_zone works from the zone point (p_hx/p_hy),
        sta p_hxl,x                     ; not from where he lined up
        lda sp0+1
        sta p_hxh,x
        lda sp1
        sta p_hyl,x
        lda sp1+1
        sta p_hyh,x
        jmp target_at

; who the humans control at the snap
human_snap:
        ldy #0
_t:     lda team_ctrl,y
        beq _n
        lda #$ff
        sta human,y
        cpy off_team
        bne _d
        ; offense: the QB on scrimmage plays (the carrier takes over later)
        lda play_kind
        bne _n
        lda qb_idx
        sta human,y
        bra _n
_d:     ; defense: the middle linebacker (scrimmage) or the nearest to the ball later
        lda play_kind
        bne _n
        lda pre_pick,y                  ; the man picked before the snap, or the middle
        cmp #NP                         ; linebacker
        bcc +
        lda def_base
        clc
        adc #5
+       sta human,y
        lda #$ff
        sta pre_pick,y
        lda human,y
        tax
        lda p_state,x
        sta p_after,x
        lda #ST_HUMAN
        sta p_state,x
_n:     iny
        cpy #2
        bne _t
        rts

;=======================================================================================
; one tick of a live play
;=======================================================================================
sim_tick:
        inc play_frame
        bne +
        inc play_frame+1
+
        lda spin_t
        beq +
        dec spin_t
+       lda spin_cool
        beq +
        dec spin_cool
+       lda throw_pose_t
        beq +
        dec throw_pose_t
+       ldx #0
_p:     stx sim_i
        lda p_cool,x
        beq +
        dec p_cool,x
+       lda #3
        sta st_acc
        lda p_spd,x
        sta st_spd
        jsr ai_player
        ldx sim_i
        jsr integrate
        jsr anim_player
        ldx sim_i
        inx
        cpx #NP
        bne _p
        jsr engaged_push
        jsr ball_tick
        lda play_result
        bne _out
        jsr rules
_out:   rts

; dispatch on the state of player sim_i
ai_player:
        ldx sim_i
        lda p_state,x
        asl a
        tay
        lda ai_tab,y
        sta _j+1
        lda ai_tab+1,y
        sta _j+2
_j:     jmp $ffff
ai_tab: .word ai_idle, ai_idle, ai_block, ai_engaged, ai_route, ai_path, ai_qb_hand
        .word ai_qb_drop, ai_qb_pocket, ai_carrier, ai_rush, ai_man, ai_zone, ai_spy
        .word ai_pursue, ai_down, ai_catch, ai_hawk, ai_dive, ai_human, ai_return
        .word ai_kicker, ai_cover

ai_idle:
        lda #0
        sta st_dvx
        sta st_dvx+1
        sta st_dvy
        sta st_dvy+1
        jmp accel

; steer to the target (sp0/sp1 already the target): store and steer
seek_sp:
        ldx sim_i
        jsr target_at
        jmp steer

; carrier (or QB with the ball) position -> sp0/sp1 ($ff carrier: the ball)
carrier_pos:
        phx
        ldx carrier
        cpx #NP
        bcs _ball
        jsr pos_of
        plx
        rts
_ball:  plx
        lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        rts

ai_rush:
        jsr carrier_pos
        jmp seek_sp


;=======================================================================================
; sim_ai.asm - player behaviour, the ball in flight, catches, kicks, tackles, the end of a
; play, and drawing the field's people (the second half of sim.asm).
;=======================================================================================

lead_x:         .word 0
lead_y:         .word 0
best_i:         .byte 0
best_d:         .word 0
path_run:       .byte 0                 ; the carrier is still on his designed run path
p_cur:          .fill NP                ; pose by movement
p_line:         .fill NP                ; screen line of the feet (sort key)
p_sx:           .fill NP * 2
order:          .byte range(NP)

; A = team -> A = its attack direction (0 right, 1 left)
dir_of_team:
        cmp off_team
        beq +
        lda off_dir
        eor #1
        rts
+       lda off_dir
        rts

; sp0 += A (signed byte: units, positive = forward for team of player x) * 1
; (forward offset along the field for player x's team)
fwd_add:
        sta gp0
        lda #0
        bit gp0
        bpl +
        lda #$ff
+       sta gp0+1
        txa
        jsr team_of
        jsr dir_of_team
        beq +
        sec                             ; attacking left: subtract
        lda sp0
        sbc gp0
        sta sp0
        lda sp0+1
        sbc gp0+1
        sta sp0+1
        rts
+       clc
        lda sp0
        adc gp0
        sta sp0
        lda sp0+1
        adc gp0+1
        sta sp0+1
        rts

; sp0/sp1 += velocity of player y * A frames
add_lead:
        phx
        jsr _add
        plx
        rts
_add:   sta gp1+1
        lda p_vxl,y
        sta tmp4
        lda p_vxh,y
        sta tmp4+1
        lda gp1+1
        sta tmp5
        lda #0
        sta tmp5+1
        phy
        jsr smul16
        clc
        lda sp0
        adc MULTOUT+1
        sta sp0
        lda sp0+1
        adc MULTOUT+2
        sta sp0+1
        ply
        lda p_vyl,y
        sta tmp4
        lda p_vyh,y
        sta tmp4+1
        phy
        jsr smul16
        clc
        lda sp1
        adc MULTOUT+1
        sta sp1
        lda sp1+1
        adc MULTOUT+2
        sta sp1+1
        ply
        rts

        .weak
PURSUE_BOOST    = 1                     ; tests: 0 = pursuers at their plain speed
        .endweak

; ---------------------------------------------------------------------------------------
ai_pursue:
        ldy carrier
        cpy #NP
        bcs _ball
        jsr dist_xy
        lda sp3+1
        bne _far
        lda sp3
        lsr a
        lsr a
        cmp #36
        bcc +
_far:   lda #36
+       pha
        jsr carrier_pos
        pla
        ldy carrier
        jsr add_lead
        jsr clamp_y
        .if PURSUE_BOOST
        jsr pursue_speed
        .endif
        jmp seek_sp
_ball:  lda ball_state
        cmp #BS_AIR
        bne +
        lda b_land_x
        sta sp0
        lda b_land_x+1
        sta sp0+1
        lda b_land_y
        sta sp1
        lda b_land_y+1
        sta sp1+1
        jmp seek_sp
+       jsr carrier_pos
        jmp seek_sp

; an opponent chasing the carrier down runs 1/16 faster, 1/8 when the carrier is past him
; (effort; the runner tiring): a long run is caught from behind now and then, instead of
; every runner who gets past the last man going all the way. Keeps sp0 / sp1; X = sim_i.
pursue_speed:
        ldx sim_i
        txa
        jsr team_of
        cmp carrier_team
        beq _out
        lda p_spd,x
        lsr a
        lsr a
        lsr a
        lsr a
        sta gp2                         ; spd / 16
        sta gp2+1                       ; the bonus
        ldy carrier
        lda carrier_team
        jsr dir_of_team
        bne _left
        lda p_xh,y                      ; attacking right: past him if carrier x > his x
        cmp p_xh,x
        bcc _add
        bne _past
        lda p_xl,x
        cmp p_xl,y
        bcs _add
        bra _past
_left:  lda p_xh,x                      ; attacking left: past him if carrier x < his x
        cmp p_xh,y
        bcc _add
        bne _past
        lda p_xl,y
        cmp p_xl,x
        bcs _add
_past:  asl gp2+1
_add:   clc
        lda p_spd,x
        adc gp2+1
        bcc +
        lda #255
+       sta st_spd
_out:   rts

; ---------------------------------------------------------------------------------------
ai_block:
        lda p_cool,x
        bne _hold
        jsr find_block
        ldy best_i
        cpy #$ff
        beq _hold
        lda best_d+1
        bne _chase
        lda best_d
        cmp #20
        bcs _chase
        jmp engage
_chase: lda p_xl,y
        sta sp0
        lda p_xh,y
        sta sp0+1
        lda p_yl,y
        sta sp1
        lda p_yh,y
        sta sp1+1
        jmp seek_sp
_hold:  ldx sim_i
        lda carrier                     ; the QB still holding: protect (stand)
        cmp qb_idx
        beq _stand
        cmp #NP
        bcs _stand
        jsr team_of
        sta gp1
        txa
        jsr team_of
        cmp gp1
        bne _stand                      ; (the other side has the ball)
        jsr carrier_pos                 ; lead the carrier
        ldx sim_i
        lda #56
        jsr fwd_add
        jmp seek_sp
_stand: jmp ai_idle

; nearest blockable opponent of player sim_i within 150 -> best_i ($ff none), best_d
find_block:
        lda #$ff
        sta best_i
        sta best_d
        lda #>150
        sta best_d+1
        lda #<150
        sta best_d
        txa
        jsr team_of
        eor #1                          ; the other team
        beq +
        lda #11
+       sta gp2                         ; first opponent
        clc
        adc #11
        sta gp2+1
        ldy gp2
_l:     lda p_state,y
        cmp #ST_ENGAGED
        beq _n
        cmp #ST_DOWN
        beq _n
        cmp #ST_DIVE
        beq _n
        cmp #ST_HUMAN
        beq _n
        cmp #ST_CARRIER
        beq _n
        cmp #ST_RETURN
        beq _n
        lda p_cool,y
        bne _n
        jsr dist_xy
        lda sp3+1
        cmp best_d+1
        bcc _take
        bne _n
        lda sp3
        cmp best_d
        bcs _n
_take:  sty best_i
        lda sp3
        sta best_d
        lda sp3+1
        sta best_d+1
_n:     iny
        cpy gp2+1
        bne _l
        rts

; blocker x engages defender y
engage:
        lda #ST_ENGAGED
        sta p_state,x
        tya
        sta p_link,x
        lda #ST_BLOCK
        sta p_after,x
        lda #0                          ; (only the defender's timer breaks the block)
        sta p_timer,x
        lda p_state,y
        sta p_after,y
        lda #ST_ENGAGED
        sta p_state,y
        txa
        sta p_link,y
        lda #80
        jsr rand_below
        clc
        adc #24
        ldy p_link,x
        sta p_timer,y
        rts

ai_engaged:
        ldy p_link,x
        cpy #NP
        bcs _free
        lda p_state,y
        cmp #ST_ENGAGED
        bne _free
        lda p_timer,x                   ; the one with the timer breaks it off (a turnover
        beq _role                       ; can leave it with the side that now blocks)
        dec p_timer,x
        beq _break
_role:  lda p_after,x
        cmp #ST_BLOCK
        beq _blk
        lda p_spd,x                     ; defender: fight through
        lsr a
        lsr a
        sta st_spd
        jsr carrier_pos
        jmp seek_sp
_break: lda p_after,x                   ; both go back to what they were doing
        sta p_state,x
        lda #50
        sta p_cool,x
        lda p_after,y
        sta p_state,y
        lda #36
        sta p_cool,y
        lda #$ff
        sta p_link,x
        sta p_link,y
        rts
_blk:   lda p_spd,x
        lsr a
        sta st_spd
        lda p_xl,y
        sta sp0
        lda p_xh,y
        sta sp0+1
        lda p_yl,y
        sta sp1
        lda p_yh,y
        sta sp1+1
        jmp seek_sp
_free:  lda p_after,x
        sta p_state,x
        lda #$ff
        sta p_link,x
        rts

; ---------------------------------------------------------------------------------------
; waypoint lists: gp0 = list of player x (route, or run path)
route_ptr:
        lda p_state,x
        cmp #ST_ROUTE
        bne _path
        lda p_asg,x
        sec
        sbc #A_ROUTE
        tay
        lda routes_lo,y
        sta gp0
        lda routes_hi,y
        sta gp0+1
        rts
_path:  ldy play_row
        lda playbook+2,y
        tay
        lda paths_lo,y
        sta gp0
        lda paths_hi,y
        sta gp0+1
        rts

; waypoint at (gp0),y (forward, dy in half yards) from player x's origin -> sp0/sp1
wp_target:
        lda p_hxl,x
        sta sp0
        lda p_hxh,x
        sta sp0+1
        lda p_hyl,x
        sta sp1
        lda p_hyh,x
        sta sp1+1
        phy
        lda (gp0),y                     ; forward * 8
        jsr half_yards
        txa
        jsr team_of
        jsr dir_of_team
        bne +
        clc
        lda sp0
        adc sp2
        sta sp0
        lda sp0+1
        adc sp2+1
        sta sp0+1
        bra ++
+       sec
        lda sp0
        sbc sp2
        sta sp0
        lda sp0+1
        sbc sp2+1
        sta sp0+1
+       ply
        iny
        lda (gp0),y                     ; dy * 8
        dey
        phy
        jsr half_yards
        clc
        lda sp1
        adc sp2
        sta sp1
        lda sp1+1
        adc sp2+1
        sta sp1+1
        ply
        jsr clamp_y
        jmp rt_endzone

; a receiver's target past the back of an end zone: he stays in it, EZ_DEEP inside the
; end line, and zigzags across it (4 yards up or down from where he is, the way changing
; every 32 frames; receivers are out of step) instead of running out of it
EZ_DEEP         = 24
rt_endzone:
        lda p_state,x
        cmp #ST_ROUTE
        bne _out
        lda sp0+1                       ; past the left end line's limit (or below 0)?
        bmi _lo
        bne +
        lda sp0
        cmp #EZ_DEEP
        bcc _lo
+       lda sp0+1                       ; past the right one's?
        cmp #>(FIELD_LEN - EZ_DEEP)
        bcc _out
        bne _hi
        lda sp0
        cmp #<(FIELD_LEN - EZ_DEEP)
        bcc _out
_hi:    lda #<(FIELD_LEN - EZ_DEEP)
        sta sp0
        lda #>(FIELD_LEN - EZ_DEEP)
        sta sp0+1
        bra _zig
_lo:    lda #EZ_DEEP
        sta sp0
        lda #0
        sta sp0+1
_zig:   lda p_yl,x
        sta sp1
        lda p_yh,x
        sta sp1+1
        txa
        asl a
        asl a
        asl a
        clc
        adc play_frame
        and #$20
        beq _up
        clc
        lda sp1
        adc #64
        sta sp1
        bcc +
        inc sp1+1
+       jmp clamp_y
_up:    sec
        lda sp1
        sbc #64
        sta sp1
        bcs +
        dec sp1+1
+       jmp clamp_y
_out:   rts
FIELD_LEN       = 1920                  ; end line to end line (x 0 .. 1919)

ai_route:
        lda p_wp,x
        cmp #$fe
        beq _go
        cmp #$ff
        beq _stop
        jsr route_ptr
        ldy p_wp,x
        lda (gp0),y
        cmp #$80
        beq _end
        jsr wp_target
        jsr dist_pt
        lda sp3+1
        bne +
        lda sp3
        cmp #12
        bcs +
        inc p_wp,x
        inc p_wp,x
+       jmp seek_sp
_end:   iny
        lda (gp0),y
        beq _setgo
        lda #$ff
        sta p_wp,x
        bra _stop
_setgo: lda #$fe
        sta p_wp,x
_go:    ; keep going the way he's running
        jsr pos_of
        txa
        tay
        lda #48
        jsr add_lead
        jsr clamp_y
        jsr rt_endzone                  ; (not out the back of an end zone)
        jmp seek_sp
_stop:  jmp ai_idle

ai_path:
        lda p_timer,x
        beq +
        dec p_timer,x
        jmp ai_idle
+       jmp ai_route

; ---------------------------------------------------------------------------------------
ai_qb_hand:
        lda p_timer,x
        cmp #$ff
        bne _hand
        lda play_frame                  ; pitch
        cmp #8
        bcs +
        jmp ai_idle
+       lda rb_idx
        sta b_target
        tay
        ldx rb_idx
        jsr pos_of
        ldy rb_idx
        lda #14
        jsr add_lead
        lda #14
        sta b_T
        lda #6
        sta b_H
        lda #BK_PITCH
        jsr throw_to_pos
        ldx sim_i
        lda #ST_IDLE
        sta p_state,x
        lda #12
        sta throw_pose_t
        rts
_hand:  lda p_timer,x                   ; draw: step back first
        beq _mesh
        dec p_timer,x
        jsr pos_of
        lda #$f0
        jsr fwd_add
        lda p_spd,x
        lsr a
        sta st_spd
        jmp seek_sp
_mesh:  ldy rb_idx
        jsr dist_xy
        lda sp3+1
        bne _go
        lda sp3
        cmp #22
        bcs _go
        lda play_frame
        cmp #4
        bcc _go
        lda rb_idx                      ; hand-off
        jsr new_carrier
        lda #1
        sta path_run
        ldx sim_i
        lda #ST_IDLE
        sta p_state,x
        rts
_go:    ldx sim_i                       ; not met in time (the back ran away from him):
        inc p_wp,x                      ; pitch it to him instead (p_wp: frames spent
        lda p_wp,x                      ; going to meet him; the QB has no waypoints)
        cmp #HAND_TOSS
        bcc +
        lda #$ff
        sta p_timer,x
        rts
+       ldx rb_idx                      ; meet the back where he is going, at full speed
        jsr pos_of
        ldy rb_idx
        lda #8
        jsr add_lead
        ldx sim_i
        lda p_spd,x
        sta st_spd
        jmp seek_sp
HAND_TOSS       = 30                    ; frames going to meet the back

ai_qb_drop:
        jsr steer
        ldx sim_i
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
        cmp #8
        bcs +
        lda #ST_QB_POCKET
        sta p_state,x
        lda #0
        sta p_timer,x
+       rts

ai_qb_pocket:
        lda p_timer,x
        cmp #$ff
        beq +
        inc p_timer,x
+       lda carrier
        cmp sim_i
        beq +
        jmp ai_idle
+       ldy off_team
        lda team_ctrl,y
        beq _cpu
        ; human quarterback: past the line (the last tick's move) he's a runner, no pass
        jsr scramble_check
        lda p_state,x
        cmp #ST_CARRIER
        bne +
        rts
+       ldy off_team
        lda human_team_in,y
        jsr pick_target
        ldy off_team
        lda human_team_new,y
        and #JOY_FIRE
        beq _move
        ldy target_pick
        cpy #NP
        bcs _move
        jmp throw_pass
_move:  ldy off_team
        lda human_team_in,y
        jsr joy_vec
        bne +
        jmp ai_idle
+       ldx sim_i
        lda p_spd,x
        lsr a
        clc
        adc p_spd,x
        ror a
        sta st_spd
        jsr steer_dir
        jmp scramble_check
_cpu:   lda p_timer,x
        cmp #30
        bcs +
        jmp ai_idle
+       jsr most_open
        ldy best_i
        cpy #NP
        bcs _hold
        lda best_d+1
        bne _throw
        lda best_d
        cmp #56
        bcs _throw
        jsr pressure                    ; carry set: a rusher close
        bcc _late
        lda best_d
        cmp #24
        bcs _throw
        ldx sim_i
        lda p_timer,x
        cmp #70
        bcc _late
        lda #ST_CARRIER                 ; scramble
        sta p_state,x
        lda #0
        sta path_run
        rts
_late:  ldx sim_i
        lda p_timer,x
        cmp #140
        bcc _hold
_throw: ldy best_i
        jmp throw_pass
_hold:  jmp ai_idle

; the QB past the line of scrimmage becomes a runner
scramble_check:
        ldx sim_i
        sec
        lda p_xl,x
        sbc los_x
        sta gp0
        lda p_xh,x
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
+       lda gp0+1
        bmi +
        ora gp0
        beq +
        lda #ST_CARRIER
        sta p_state,x
        lda #0
        sta path_run
        lda #$ff
        sta target_pick
+       rts

; carry set if a defender is within 36 of the QB (sim_i)
pressure:
        ldx sim_i
        ldy def_base
-       lda p_state,y
        cmp #ST_ENGAGED
        beq +
        cmp #ST_DOWN
        beq +
        jsr dist_xy
        lda sp3+1
        bne +
        lda sp3
        cmp #36
        bcc _yes
+       iny
        tya
        sec
        sbc def_base
        cmp #11
        bne -
        clc
        rts
_yes:   sec
        rts

; is player y an eligible receiver still in the pattern?
eligible:
        lda p_state,y
        cmp #ST_ROUTE
        beq +
        cmp #ST_CATCH
+       rts

; most open eligible receiver -> best_i ($ff none), best_d = his nearest defender's distance
most_open:
        lda #$ff
        sta best_i
        lda #0
        sta best_d
        sta best_d+1
        ldy off_base
        iny
_r:     jsr eligible
        bne _n
        sty gp3
        jsr nearest_def                 ; -> sp3 distance (of receiver gp3)
        ldy gp3
        lda sp3+1
        cmp best_d+1
        bcc _n
        bne _take
        lda sp3
        cmp best_d
        bcc _n
_take:  sty best_i
        lda sp3
        sta best_d
        lda sp3+1
        sta best_d+1
_n:     iny
        tya
        sec
        sbc off_base
        cmp #11
        bne _r
        rts

; distance from player gp3 to the nearest standing defender -> sp3 (and nd_i)
nd_i:   .byte 0
nd_d:   .word 0
nearest_def:
        lda #$ff
        sta nd_d
        sta nd_d+1
        ldx gp3
        ldy def_base
_l:     lda p_state,y
        cmp #ST_DOWN
        beq _n
        cmp #ST_ENGAGED
        beq _n
        jsr dist_xy
        lda sp3+1
        cmp nd_d+1
        bcc _t
        bne _n
        lda sp3
        cmp nd_d
        bcs _n
_t:     sty nd_i
        lda sp3
        sta nd_d
        lda sp3+1
        sta nd_d+1
_n:     iny
        tya
        sec
        sbc def_base
        cmp #11
        bne _l
        lda nd_d
        sta sp3
        lda nd_d+1
        sta sp3+1
        ldx sim_i
        rts

; the free defender nearest the point sp0 / sp1 -> nd_i, nd_d (and sp3); keeps sp0 / sp1
nearest_def_pt:
        lda #$ff
        sta nd_d
        sta nd_d+1
        ldx def_base
_l:     lda p_state,x
        cmp #ST_DOWN
        beq _n
        cmp #ST_ENGAGED
        beq _n
        jsr dist_pt
        lda sp3+1
        cmp nd_d+1
        bcc _t
        bne _n
        lda sp3
        cmp nd_d
        bcs _n
_t:     stx nd_i
        lda sp3
        sta nd_d
        lda sp3+1
        sta nd_d+1
_n:     inx
        txa
        sec
        sbc def_base
        cmp #11
        bne _l
        lda nd_d
        sta sp3
        lda nd_d+1
        sta sp3+1
        ldx sim_i
        rts

; human QB: A = stick -> target_pick (up: the receiver highest on screen, down: the
; lowest, neither: the most open)
pick_target:
        and #JOY_UP | JOY_DOWN
        bne +
        jsr most_open
        lda best_i
        sta target_pick
        rts
+       sta gp2
        lda #$ff
        sta target_pick
        ldy off_base
        iny
_r:     jsr eligible
        bne _n
        ldx target_pick
        cpx #NP
        bcs _take
        lda gp2
        and #JOY_UP
        beq _down
        lda p_yh,y                      ; up: smaller Y wins
        cmp p_yh,x
        bcc _take
        bne _n
        lda p_yl,y
        cmp p_yl,x
        bcc _take
        bra _n
_down:  lda p_yh,x
        cmp p_yh,y
        bcc _take
        bne _n
        lda p_yl,x
        cmp p_yl,y
        bcs _n
_take:  sty target_pick
_n:     iny
        tya
        sec
        sbc off_base
        cmp #11
        bne _r
        ldx sim_i
        rts

; A = stick bits -> sp0/sp1 a direction (Z set: none)
joy_vec:
        sta gp2
        lda #0
        sta sp0
        sta sp0+1
        sta sp1
        sta sp1+1
        lda gp2
        and #JOY_RIGHT
        beq +
        lda #64
        sta sp0
+       lda gp2
        and #JOY_LEFT
        beq +
        lda #<-64
        sta sp0
        lda #$ff
        sta sp0+1
+       lda gp2
        and #JOY_DOWN
        beq +
        lda #64
        sta sp1
+       lda gp2
        and #JOY_UP
        beq +
        lda #<-64
        sta sp1
        lda #$ff
        sta sp1+1
+       lda gp2
        and #$0f
        rts

; throw a forward pass from the QB (sim_i) to player y
throw_pass:
        sty b_target
        ldx sim_i
        jsr dist_xy                     ; flight time ~ distance / 6 + 8
        lda sp3
        sta tmp4
        lda sp3+1
        sta tmp4+1
        lda #6
        sta tmp5
        lda #0
        sta tmp5+1
        jsr div16
        lda tmp6+1
        bne _long
        lda tmp6
        clc
        adc #8
        cmp #90
        bcc +
_long:  lda #90
+       sta b_T
        lsr a
        lsr a
        clc
        adc #4
        cmp #36
        bcc +
        lda #36
+       sta b_H
        ldx b_target
        jsr pos_of
        ldy b_target
        lda b_T
        jsr add_lead
        lda #BK_PASS
        jsr throw_to_pos
        lda #1
        sta thrown
        ldx b_target
        lda #ST_CATCH
        sta p_state,x
        ldx sim_i
        lda #ST_IDLE
        sta p_state,x
        lda #16
        sta throw_pose_t
        lda #$ff
        sta target_pick
        ; the two defenders nearest the landing spot go for the ball
        lda #2
        sta gp3+1
-       jsr nearest_to_land
        ldy best_i
        cpy #NP
        bcs +
        lda #ST_HAWK
        sta p_state,y
        dec gp3+1
        bne -
+       rts

; the defender nearest the landing spot that isn't already going for it -> best_i
nearest_to_land:
        lda #$ff
        sta best_i
        sta best_d
        lda #>260
        sta best_d+1
        lda #<260
        sta best_d
        lda b_land_x
        sta sp0
        lda b_land_x+1
        sta sp0+1
        lda b_land_y
        sta sp1
        lda b_land_y+1
        sta sp1+1
        ldx def_base
_l:     lda p_state,x
        cmp #ST_HAWK
        beq _n
        cmp #ST_ENGAGED
        beq _n
        cmp #ST_DOWN
        beq _n
        cmp #ST_HUMAN
        beq _n
        jsr dist_pt
        lda sp3+1
        cmp best_d+1
        bcc _t
        bne _n
        lda sp3
        cmp best_d
        bcs _n
_t:     stx best_i
        lda sp3
        sta best_d
        lda sp3+1
        sta best_d+1
_n:     inx
        txa
        sec
        sbc def_base
        cmp #11
        bne _l
        ldx sim_i
        rts

; ---------------------------------------------------------------------------------------
ai_carrier:
        txa
        jsr team_of
        tay
        lda team_ctrl,y
        beq _cpu
        lda human,y
        cmp sim_i
        bne _cpu
        ; human runner: stick, fire = spin move
        lda human_team_new,y
        and #JOY_FIRE
        beq +
        lda spin_cool
        bne +
        lda #16
        sta spin_t
        lda #70
        sta spin_cool
        phy
        lda #SFX_BLIP
        jsr sfx_play
        ply
+       lda human_team_in,y
        jsr joy_vec
        bne +
        jmp ai_idle
+       ldx sim_i
        lda p_spd,x
        ldy spin_t
        beq +
        clc
        adc #20
        bcc +
        lda #255
+       sta st_spd
        jmp steer_dir
_cpu:   lda path_run
        beq _free
        lda p_wp,x
        cmp #$fe
        bcs _endp
        lda #ST_PATH                    ; (route_ptr reads the run path)
        sta p_state,x
        jsr route_ptr
        lda #ST_CARRIER
        sta p_state,x
        ldy p_wp,x
        lda (gp0),y
        cmp #$80
        beq _endp
        jsr wp_target
        jsr dist_pt
        lda sp3+1
        bne +
        lda sp3
        cmp #14
        bcs +
        inc p_wp,x
        inc p_wp,x
+       jmp seek_sp
_endp:  lda #0
        sta path_run
_free:  ; run for the goal line, away from the nearest tackler ahead
        lda #0
        sta lead_y
        sta lead_y+1
        jsr threat
        ldy best_i
        cpy #NP
        bcs _side
        lda p_yh,y                      ; tackler below: go up, and the other way
        cmp p_yh,x
        bcc _down
        bne _up
        lda p_yl,y
        cmp p_yl,x
        bcc _down
_up:    lda #<-110
        sta lead_y
        lda #$ff
        sta lead_y+1
        bra _side
_down:  lda #110
        sta lead_y
_side:  ; keep off the sidelines
        lda p_yh,x
        bne _bot
        lda p_yl,x
        cmp #70
        bcs _mid
        lda #90
        sta lead_y
        lda #0
        sta lead_y+1
        bra _mid
_bot:   cmp #>(853 - 70)
        bcc _mid
        bne +
        lda p_yl,x
        cmp #<(853 - 70)
        bcc _mid
+       lda #<-90
        sta lead_y
        lda #$ff
        sta lead_y+1
_mid:   jsr pos_of
        lda #127
        jsr fwd_add
        clc
        lda sp1
        adc lead_y
        sta sp1
        lda sp1+1
        adc lead_y+1
        sta sp1+1
        jsr clamp_y
        jmp seek_sp

; nearest free opponent ahead of the carrier (sim_i) and within reach -> best_i
threat:
        lda #$ff
        sta best_i
        lda #<140
        sta best_d
        lda #>140
        sta best_d+1
        txa
        jsr team_of
        sta gp3
        jsr dir_of_team
        sta gp3+1
        ldy #0
_l:     tya
        jsr team_of
        cmp gp3
        beq _n
        lda p_state,y
        cmp #ST_ENGAGED
        beq _n
        cmp #ST_DOWN
        beq _n
        ; ahead? (y.x - x.x) * dir >= -16
        sec
        lda p_xl,y
        sbc p_xl,x
        sta gp0
        lda p_xh,y
        sbc p_xh,x
        sta gp0+1
        lda gp3+1
        beq +
        sec
        lda #0
        sbc gp0
        sta gp0
        lda #0
        sbc gp0+1
        sta gp0+1
+       lda gp0+1
        bpl +
        cmp #$ff
        bne _n
        lda gp0
        cmp #<-16
        bcc _n
+       jsr dist_xy
        lda sp3+1
        cmp best_d+1
        bcc _t
        bne _n
        lda sp3
        cmp best_d
        bcs _n
_t:     sty best_i
        lda sp3
        sta best_d
        lda sp3+1
        sta best_d+1
_n:     iny
        cpy #NP
        bne _l
        ldx sim_i
        rts

; ---------------------------------------------------------------------------------------
ai_man:
        ldy p_link,x
        cpy #NP
        bcs _z
        lda p_xl,y                      ; stay a yard and a half deeper than him
        sta sp0
        lda p_xh,y
        sta sp0+1
        lda p_yl,y
        sta sp1
        lda p_yh,y
        sta sp1+1
        lda #6
        jsr add_lead
        ldx sim_i                       ; deeper = backward for my team, forward for his
        lda p_link,x
        tax
        lda #24
        jsr fwd_add
        ldx sim_i
        jmp seek_sp
_z:     jmp ai_idle

ai_zone:
        ; the receiver nearest the zone point (p_hx/p_hy), if within 110
        lda p_hxl,x
        sta sp0
        lda p_hxh,x
        sta sp0+1
        lda p_hyl,x
        sta sp1
        lda p_hyh,x
        sta sp1+1
        lda #$ff
        sta best_i
        lda #110
        sta best_d
        lda #0
        sta best_d+1
        lda sp0
        sta lead_x
        lda sp0+1
        sta lead_x+1
        lda sp1
        sta lead_y
        lda sp1+1
        sta lead_y+1
        ldy off_base
_l:     jsr eligible
        bne _n
        phx
        tya
        tax
        jsr dist_pt
        plx
        lda sp3+1
        cmp best_d+1
        bcc _t
        bne _n
        lda sp3
        cmp best_d
        bcs _n
_t:     sty best_i
        lda sp3
        sta best_d
        lda sp3+1
        sta best_d+1
_n:     iny
        tya
        sec
        sbc off_base
        cmp #11
        bne _l
        ldy best_i
        cpy #NP
        bcs _home
        lda p_xl,y
        sta sp0
        lda p_xh,y
        sta sp0+1
        lda p_yl,y
        sta sp1
        lda p_yh,y
        sta sp1+1
        lda #8
        jsr add_lead
        jmp seek_sp
_home:  lda lead_x
        sta sp0
        lda lead_x+1
        sta sp0+1
        lda lead_y
        sta sp1
        lda lead_y+1
        sta sp1+1
        jmp seek_sp

ai_spy:
        dec p_timer,x
        beq +
        jmp ai_idle
+       lda carrier
        cmp qb_idx
        beq _pass
        lda #ST_PURSUE
        sta p_state,x
        rts
_pass:  lda #ST_ZONE                    ; a pass: drop into the middle
        sta p_state,x
        lda #100
        sta sp2
        lda #0
        sta sp2+1
        sta sp3
        sta sp3+1
        jsr rel_pos
        lda sp0
        sta p_hxl,x
        lda sp0+1
        sta p_hxh,x
        lda sp1
        sta p_hyl,x
        lda sp1+1
        sta p_hyh,x
        rts

ai_down:
        lda p_timer,x
        cmp #$ff
        beq +
        dec p_timer,x
        bne +
        lda p_after,x
        sta p_state,x
+       jmp ai_idle

ai_catch:
ai_hawk:
        lda b_land_x
        sta sp0
        lda b_land_x+1
        sta sp0+1
        lda b_land_y
        sta sp1
        lda b_land_y+1
        sta sp1+1
        lda ball_state
        cmp #BS_AIR
        beq +
        lda #ST_PURSUE                  ; (the pass is over)
        sta p_state,x
+       jmp seek_sp

ai_dive:
        dec p_timer,x
        bne +
        lda #ST_DOWN
        sta p_state,x
        lda #30
        sta p_timer,x
        lda #ST_HUMAN
        sta p_after,x
        rts
+       lda p_spd,x
        lsr a
        clc
        adc p_spd,x
        bcc +
        lda #255
+       sta st_spd
        lda #1
        sta st_acc
        jmp steer

ai_human:
        txa
        jsr team_of
        tay
        txa
        cmp human,y
        beq +
        lda #ST_PURSUE                  ; (no longer the human's man)
        sta p_state,x
        jmp ai_pursue
+       lda human_team_new,y
        and #JOY_FIRE
        beq _move
        ldy carrier
        cpy #NP
        bcs _switch
        lda carrier_team
        sta gp3
        txa
        jsr team_of
        cmp gp3
        beq _switch
        jsr dist_xy
        lda sp3+1
        bne _switch
        lda sp3
        cmp #64
        bcs _switch
        ; dive at the carrier
        jsr carrier_pos
        ldy carrier
        lda #8
        jsr add_lead
        ldx sim_i
        jsr target_at
        lda #ST_DIVE
        sta p_state,x
        lda #14
        sta p_timer,x
        rts
_switch:
        jsr switch_human
        rts
_move:  txa
        jsr team_of
        tay
        lda human_team_in,y
        jsr joy_vec
        bne +
        jmp ai_idle
+       ldx sim_i
        lda p_spd,x
        sta st_spd
        lda #2
        sta st_acc
        jmp steer_dir

; give the human of player sim_i's team the free player nearest the ball
switch_human:
        lda sim_i
        sta sh_ex
        jsr team_of
        jsr pick_human
        ldx sim_i
        rts

sh_ex:  .byte $ff                       ; player pick_human must not choose

; the human of team A takes its free player nearest the ball (not sh_ex, not the carrier)
pick_human:
        sta gp3
        jsr ball_point
        lda #$ff
        sta best_i
        sta best_d
        sta best_d+1
        lda gp3
        beq +
        lda #11
+       tax
        clc
        adc #11
        sta gp3+1
_l:     cpx sh_ex
        beq _n
        cpx carrier
        beq _n
        lda p_state,x
        cmp #ST_ENGAGED
        beq _n
        cmp #ST_DOWN
        beq _n
        cmp #ST_DIVE
        beq _n
        jsr dist_pt
        lda sp3+1
        cmp best_d+1
        bcc _t
        bne _n
        lda sp3
        cmp best_d
        bcs _n
_t:     stx best_i
        lda sp3
        sta best_d
        lda sp3+1
        sta best_d+1
_n:     inx
        cpx gp3+1
        bne _l
        ldx best_i
        cpx #NP
        bcs _out
        ldy gp3
        lda human,y                     ; the old one goes back to chasing
        cmp #NP
        bcs +
        tay
        lda p_state,y
        cmp #ST_HUMAN
        bne +
        lda #ST_PURSUE
        sta p_state,y
+       ldy gp3
        txa
        sta human,y
        lda p_state,x
        sta p_after,x
        lda #ST_HUMAN
        sta p_state,x
_out:   rts

; where the ball is (or will land) -> sp0/sp1
ball_point:
        lda ball_state
        cmp #BS_AIR
        bne +
        lda b_land_x
        sta sp0
        lda b_land_x+1
        sta sp0+1
        lda b_land_y
        sta sp1
        lda b_land_y+1
        sta sp1+1
        rts
+       jmp carrier_pos

ai_return:
        lda ball_state
        cmp #BS_AIR
        bne +
        lda b_land_x
        sta sp0
        lda b_land_x+1
        sta sp0+1
        lda b_land_y
        sta sp1
        lda b_land_y+1
        sta sp1+1
        jmp seek_sp
+       cmp #BS_LOOSE
        beq +
        jmp ai_idle
+       lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        jsr dist_pt
        lda sp3+1
        bne +
        lda sp3
        cmp #24
        bcs +
        lda sim_i                       ; fielded
        jsr new_carrier
        lda #SFX_CATCH
        jmp sfx_play
+       jmp seek_sp

ai_kicker:
        lda play_frame+1
        bne +
        lda play_frame
        cmp #70
        bcs +
        jmp ai_idle
+       lda #ST_IDLE
        ldy play_kind
        cpy #PK_FG
        beq +
        lda #ST_COVER
+       sta p_state,x
        lda #0
        sta p_timer,x
        rts

ai_cover:
        lda p_timer,x
        beq +
        dec p_timer,x
        jmp ai_idle
+       jmp ai_pursue

;=======================================================================================
; a new ball carrier: player A
;=======================================================================================
new_carrier:
        sta carrier
        jsr team_of
        sta carrier_team
        ldx #0                          ; the ball is with the other team now?
        cmp off_team
        beq +
        inx
+       stx res_change
        cpx #0
        beq +
        stx res_lost                    ; (it stays set if the offense gets it back)
        ldx carrier                     ; taken over in his own end zone? (a touchback
        lda p_xl,x                      ; if he's downed there; brought back in from the
        sta gp1                         ; field it's a safety)
        lda p_xh,x
        sta gp1+1
        lda carrier_team
        jsr x_in_own_ez
        lda #0
        rol a
        sta res_ez_gain
+
        lda #BS_HELD
        sta ball_state
        lda #0
        sta path_run
        ldx #0
_l:     cpx carrier
        beq _n
        txa
        jsr team_of
        cmp carrier_team
        bne _opp
        lda p_state,x                   ; teammates block
        cmp #ST_ENGAGED
        beq _teng
        cmp #ST_DOWN
        beq _tdn
        lda #ST_BLOCK
        sta p_state,x
        bra _n
_tdn:   lda p_after,x                   ; (down or locked up: block when free)
        cmp #ST_HUMAN
        beq _n
_teng:  lda #ST_BLOCK
        sta p_after,x
        bra _n
_opp:   lda p_state,x                   ; opponents chase
        cmp #ST_ENGAGED
        beq _eng
        cmp #ST_DOWN
        beq _dn
        cmp #ST_DIVE
        beq _n
        cmp #ST_HUMAN
        beq _n
        lda #ST_PURSUE
        sta p_state,x
        bra _n
_dn:    lda p_after,x
        cmp #ST_HUMAN
        beq _n
_eng:   lda #ST_PURSUE
        sta p_after,x
_n:     inx
        cpx #NP
        bne _l
        ldx carrier
        lda #ST_CARRIER
        sta p_state,x
        lda #$ff
        sta p_pose,x
        sta target_pick
        ; humans: the carrier's side runs him; the other side gets the nearest chaser
        ldy carrier_team
        lda team_ctrl,y
        beq +
        txa
        sta human,y
+       tya
        eor #1
        tay
        jsr ensure_human
        ldx sim_i
        rts

; if team Y has a human player who has lost his man, he takes the free player nearest
; the ball (keeps Y)
ensure_human:
        lda team_ctrl,y
        beq _out
        ldx human,y
        cpx #NP
        bcs _pick
        lda p_state,x
        cmp #ST_HUMAN
        beq _out                        ; still has his man
        cmp #ST_DIVE
        beq _out
        cmp #ST_DOWN
        bne _pick
        lda p_after,x
        cmp #ST_HUMAN
        beq _out
_pick:  lda #$ff
        sta sh_ex
        phy
        tya
        jsr pick_human
        ply
_out:   rts

;=======================================================================================
; fumbles and loose balls
;=======================================================================================
        .weak
FUMBLE_CHANCE   = 7                     ; of 256 tackles (14 for a diving hit)
        .endweak
LK_FUMBLE       = 0                     ; anyone may recover
LK_KICK         = 1                     ; only the receiving team (a kick that came down)
LK_ONSIDE       = 2                     ; anyone (an onside kick)
loose_kind:     .byte 0
fumbled:        .byte 0                 ; the ball came loose on this play
fumble_team:    .byte 0                 ; ... from this team
fum_x:          .word 0                 ; where the first one came loose

; the carrier (sim_i) loses the ball when tackler Y hits him
fumble:
        lda #ST_DOWN
        sta p_state,y
        lda #30
        sta p_timer,y
        lda #ST_PURSUE
        sta p_after,y
        lda #PO_DOWN
        sta p_pose,y
        ldx sim_i
        lda #ST_DOWN
        sta p_state,x
        lda #40
        sta p_timer,x
        lda #ST_PURSUE
        sta p_after,x
        lda fumbled                     ; the play's first fumble: where it came loose (the
        bne +                           ; stats measure a strip sack to it)
        lda ball_x
        sta fum_x
        lda ball_x+1
        sta fum_x+1
+       lda #1
        sta fumbled
        lda #0                          ; a holder's or punter's fumble: no kick any more
        sta kick_t
        lda carrier_team
        sta fumble_team
        ; the ball bounces up to 3 yards away
        lda #96
        jsr rand_below
        sec
        sbc #48
        jsr _sext
        clc
        lda ball_x
        adc gp2
        sta sp0
        lda ball_x+1
        adc gp2+1
        sta sp0+1
        bpl +
        lda #8                          ; (inside the end lines)
        sta sp0
        lda #0
        sta sp0+1
+       lda sp0+1
        cmp #>1912
        bcc +
        lda sp0
        cmp #<1912
        bcc +
        lda #<1912
        sta sp0
        lda #>1912
        sta sp0+1
+       lda #96
        jsr rand_below
        sec
        sbc #48
        jsr _sext
        clc
        lda ball_y
        adc gp2
        sta sp1
        lda ball_y+1
        adc gp2+1
        sta sp1+1
        jsr clamp_y
        lda #20
        sta b_T
        lda #10
        sta b_H
        lda #BK_LOOSE
        jsr throw_to_pos                ; (no carrier now)
        jsr all_chase
        lda #SFX_HIT
        jsr sfx_play
        lda #200
        jsr crowd_bump
        ldx sim_i
        rts
; A (signed byte) -> gp2 (word)
_sext:  sta gp2
        ldx #0
        cmp #$80
        bcc +
        dex
+       stx gp2+1
        rts

; everyone goes for the ball
all_chase:
        ldx #0
_l:     lda p_state,x
        cmp #ST_DOWN
        beq _dn
        cmp #ST_ENGAGED
        beq _af
        cmp #ST_HUMAN
        beq _n
        cmp #ST_DIVE
        beq _n
        lda #ST_PURSUE
        sta p_state,x
        bra _n
_dn:    lda p_after,x
        cmp #ST_HUMAN
        beq _n
_af:    lda #ST_PURSUE
        sta p_after,x
_n:     inx
        cpx #NP
        bne _l
        ldy #0
        jsr ensure_human
        ldy #1
        jmp ensure_human

; a ball on the ground: the nearest player who may recover it, within a yard, does
loose_tick:
        lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        lda #$ff
        sta best_i
        lda #16
        sta best_d
        lda #0
        sta best_d+1
        ldx #0
_l:     lda p_state,x
        cmp #ST_DOWN
        beq _n
        cmp #ST_ENGAGED
        beq _n
        lda loose_kind
        cmp #LK_KICK
        bne +
        txa
        jsr team_of
        cmp off_team
        beq _n                          ; (the kicking team may not)
+       jsr dist_pt
        lda sp3+1
        bne _n
        lda sp3
        cmp best_d
        bcs _n
        sta best_d
        stx best_i
_n:     inx
        cpx #NP
        bne _l
        lda best_i
        cmp #NP
        bcs _out
        jsr new_carrier
        lda #SFX_CATCH
        jsr sfx_play
        lda loose_kind
        cmp #LK_KICK
        beq _out
        lda #220                        ; a fumble or onside kick recovered
        jsr crowd_bump
_out:   ldx sim_i
        rts

;=======================================================================================
; the ball
;=======================================================================================

; start a flight of kind A from the ball's spot to sp0/sp1 in b_T ticks, b_H lines high
throw_to_pos:
        sta ball_kind
        lda sp0
        sta b_land_x
        lda sp0+1
        sta b_land_x+1
        lda sp1
        sta b_land_y
        lda sp1+1
        sta b_land_y+1
        lda #BS_AIR
        sta ball_state
        lda #$ff
        sta carrier
        lda #0
        sta b_t
        sta b_xa
        sta b_ya
        lda ball_x
        sta b_xa+1
        lda ball_x+1
        sta b_xa+2
        lda ball_y
        sta b_ya+1
        lda ball_y+1
        sta b_ya+2
        sec
        lda b_land_x
        sbc ball_x
        sta gp2
        lda b_land_x+1
        sbc ball_x+1
        sta gp2+1
        jsr _step
        sta b_sx
        stx b_sx+1
        sec
        lda b_land_y
        sbc ball_y
        sta gp2
        lda b_land_y+1
        sbc ball_y+1
        sta gp2+1
        jsr _step
        sta b_sy
        stx b_sy+1
        ldx sim_i
        rts
; gp2 (signed) * 256 / b_T -> X:A
_step:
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
+       lda #0
        sta MULTINA
        lda gp2
        sta MULTINA+1
        lda gp2+1
        sta MULTINA+2
        lda #0
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda b_T
        sta MULTINB
-       bit DIVBUSY
        bmi -
        lda DIVOUT+4
        ldx DIVOUT+5
        plp
        bpl +
        eor #$ff
        clc
        adc #1
        pha
        txa
        eor #$ff
        adc #0
        tax
        pla
+       rts

ball_tick:
        lda ball_state
        cmp #BS_HELD
        beq _held
        cmp #BS_AIR
        beq _air
        cmp #BS_LOOSE
        bne +
        jmp loose_tick
+       rts
_held:  ldx carrier
        cpx #NP
        bcs +
        lda p_xl,x
        sta ball_x
        lda p_xh,x
        sta ball_x+1
        lda p_yl,x
        sta ball_y
        lda p_yh,x
        sta ball_y+1
        ; punter / holder: the kick
        lda kick_t
        beq +
        dec kick_t
        bne +
        jmp do_kick
+       rts
_air:   inc b_t
        clc
        lda b_xa
        adc b_sx
        sta b_xa
        lda b_xa+1
        adc b_sx+1
        sta b_xa+1
        lda #0
        bit b_sx+1
        bpl +
        lda #$ff
+       adc b_xa+2
        sta b_xa+2
        clc
        lda b_ya
        adc b_sy
        sta b_ya
        lda b_ya+1
        adc b_sy+1
        sta b_ya+1
        lda #0
        bit b_sy+1
        bpl +
        lda #$ff
+       adc b_ya+2
        sta b_ya+2
        lda b_xa+1
        sta ball_x
        lda b_xa+2
        sta ball_x+1
        lda b_ya+1
        sta ball_y
        lda b_ya+2
        sta ball_y+1
        ; height = 4 H t (T - t) / T^2
        lda b_T
        sec
        sbc b_t
        bcs +
        lda #0
+       sta MULTINB
        lda b_t
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+1
        sta MULTINB+2
        sta MULTINB+3
        lda MULTOUT                     ; t (T - t)
        sta gp2
        lda MULTOUT+1
        sta gp2+1
        lda b_H
        asl a
        asl a
        sta MULTINB
        lda gp2
        sta MULTINA
        lda gp2+1
        sta MULTINA+1
        lda #0
        rol a
        sta MULTINB+1
        lda MULTOUT
        sta gp3
        lda MULTOUT+1
        sta gp3+1
        lda MULTOUT+2
        sta gp2                         ; (product, 24 bits: gp3, gp2)
        lda b_T
        sta MULTINA
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda MULTOUT
        sta gp0
        lda MULTOUT+1
        sta gp0+1
        lda gp3
        sta MULTINA
        lda gp3+1
        sta MULTINA+1
        lda gp2
        sta MULTINA+2
        lda gp0
        sta MULTINB
        lda gp0+1
        sta MULTINB+1
-       bit DIVBUSY
        bmi -
        lda DIVOUT+4
        sta ball_h
        lda b_t
        cmp b_T
        bcs +
        rts
+       lda b_land_x
        sta ball_x
        lda b_land_x+1
        sta ball_x+1
        lda b_land_y
        sta ball_y
        lda b_land_y+1
        sta ball_y+1
        lda #0
        sta ball_h
        lda ball_kind
        asl a
        tax
        jmp (arrive_tab,x)
arrive_tab:
        .word arrive_pass, arrive_pitch, arrive_snap, arrive_kick, arrive_kick, arrive_fg
        .word arrive_loose

; a fumble comes down: anyone's ball
arrive_loose:
        lda #LK_FUMBLE
        sta loose_kind
        lda #BS_LOOSE
        sta ball_state
        rts

arrive_pitch:
        lda b_target
        jsr new_carrier
        lda #1
        sta path_run
        rts

arrive_snap:
        ldx b_target                    ; the punter / holder stands and kicks
        lda #ST_IDLE
        sta p_state,x
        stx carrier
        lda off_team
        sta carrier_team
        lda #BS_HELD
        sta ball_state
        rts

arrive_fg:
        lda #PR_FG_GOOD
        ldx b_good
        bne +
        lda #PR_FG_MISS
+       sta play_result
        lda off_team
        sta res_team
        lda los_x
        sta res_x
        lda los_x+1
        sta res_x+1
        rts

; a kickoff or punt comes down: in the receivers' end zone = touchback, else loose
arrive_kick:
        lda kick_onside
        beq +
        lda #LK_ONSIDE                  ; an onside kick: up for grabs
        sta loose_kind
        lda #BS_LOOSE
        sta ball_state
        rts
+       lda #LK_KICK
        sta loose_kind
        lda off_dir
        bne _left
        lda ball_x+1                    ; kicking right: past 1760?
        cmp #>GOAL_R
        bcc _loose
        bne _tb
        lda ball_x
        cmp #<GOAL_R
        bcc _loose
        bra _tb
_left:  lda ball_x+1                    ; kicking left: before 160? (or past the end line:
        bmi _tb                         ; x < 0)
        bne _loose
        lda ball_x
        cmp #GOAL_L + 1
        bcs _loose
_tb:    lda #PR_TOUCHBACK
        sta play_result
        lda off_team
        eor #1
        sta res_team
        lda #1
        sta res_change
        rts
_loose: lda #BS_LOOSE
        sta ball_state
        rts

arrive_pass:
        ; out of bounds: incomplete
        lda ball_y+1
        bmi _inc
        cmp #>FIELD_W
        bcc +
        bne _inc
        lda ball_y
        cmp #<FIELD_W
        bcs _inc
+       ; beyond an end line (X 0-1919): incomplete too
        lda ball_x+1
        bmi _inc
        cmp #>1920
        bcc +
        bne _inc
        lda ball_x
        cmp #<1920
        bcs _inc
+       ; the defender nearest the ball where it comes down (not the one nearest the
        ; receiver: a defender standing on the spot can pick it off)
        lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        jsr nearest_def_pt
        lda nd_d+1
        bne _rec
        lda nd_d
        cmp #18
        bcs _rec
        ; a defender is there: closer than the receiver?
        lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        ldx b_target
        jsr dist_pt
        ldx nd_i
        lda sp3
        sta lead_x
        lda sp3+1
        sta lead_x+1
        jsr dist_pt
        lda sp3+1
        cmp lead_x+1
        bcc _def
        bne _rec
        lda sp3
        cmp lead_x
        bcs _rec
_def:   lda #90
        jsr rand_below
        cmp #32
        bcs _inc                        ; knocked away
        lda #1
        sta intercepted
        lda nd_i                        ; intercepted!
        jsr new_carrier
        lda #SFX_CATCH
        jsr sfx_play
        lda #230
        jmp crowd_bump
_rec:   lda ball_x
        sta sp0
        lda ball_x+1
        sta sp0+1
        lda ball_y
        sta sp1
        lda ball_y+1
        sta sp1+1
        ldx b_target
        jsr dist_pt
        lda sp3+1
        bne _inc
        lda sp3
        cmp #28
        bcs _inc
        lda #236                        ; catch chance (out of 256)
        ldx nd_d+1
        bne +
        ldx nd_d
        cpx #30
        bcs +
        lda #160                        ; covered
+       sta gp3
        jsr rand
        cmp gp3
        bcs _inc
        lda b_target
        jsr new_carrier
        lda #SFX_CATCH
        jsr sfx_play
        lda #110
        jmp crowd_bump
_inc:   jsr pen_dpi_check               ; (pass interference?)
        lda #PR_INCOMPLETE
        sta play_result
        lda #BS_DEAD
        sta ball_state
        lda off_team
        sta res_team
        lda los_x
        sta res_x
        lda los_x+1
        sta res_x+1
        rts

; the kickoff (at the snap): from the tee to around the receivers' goal line
; the kicker's choices (the kick meter in game.asm, or the computer)
kick_human:     .byte 0                 ; 1: the kick uses kick_pow / kick_acc
kick_pow:       .byte 0                 ; 0..63
kick_acc:       .byte 0                 ; signed -31..31, 0 = dead straight
kick_onside:    .byte 0                 ; 1: this kickoff is an onside kick

kick_kickoff:
        lda kick_onside
        beq +
        jmp onside_kick
+       lda kick_human
        beq _cpu
        jsr pow6                        ; 45 to 70 yards from the tee
        clc
        lda gp3
        adc #<720
        sta gp3
        lda gp3+1
        adc #>720
        sta gp3+1
        jsr ahead_los
        lda #8
        jsr acc_y
        bra _fly
_cpu:   lda #224                        ; 14 yards of spread
        jsr rand_below
        sta gp3
        lda off_dir
        bne _l
        clc                             ; right: 1760 - 128 + rand
        lda #<(GOAL_R - 128)
        adc gp3
        sta sp0
        lda #>(GOAL_R - 128)
        adc #0
        sta sp0+1
        bra _y
_l:     sec
        lda #<(GOAL_L + 128)
        sbc gp3
        sta sp0
        lda #>(GOAL_L + 128)
        sbc #0
        sta sp0+1
_y:     jsr rand_y
_fly:   lda #84
        sta b_T
        lda #70
        sta b_H
        lda #BK_KICKOFF
        jsr throw_to_pos
        lda #SFX_KICK
        jsr sfx_play
        lda #150
        jmp crowd_bump

; a short kick of 11 to 14 yards that bounces: either team may recover it
onside_kick:
        lda kick_human
        bne +
        lda #62
        jsr rand_below
        sec
        sbc #31
        sta kick_acc
+       lda #48
        jsr rand_below
        clc
        adc #176
        sta gp3
        lda #0
        sta gp3+1
        jsr ahead_los
        lda #5
        jsr acc_y
        lda #36
        sta b_T
        lda #14
        sta b_H
        lda #BK_KICKOFF
        jsr throw_to_pos
        ; the receivers go for it too, and the coverage goes at once
        ldx #0
_l:     txa
        jsr team_of
        cmp off_team
        beq _k
        lda p_state,x
        cmp #ST_BLOCK
        beq _p
        cmp #ST_RETURN
        bne _n
_p:     lda #ST_PURSUE
        sta p_state,x
        bra _n
_k:     lda #0
        sta p_timer,x
_n:     inx
        cpx #NP
        bne _l
        ldy #0
        jsr ensure_human
        ldy #1
        jsr ensure_human
        lda #SFX_KICK
        jsr sfx_play
        lda #180
        jmp crowd_bump

; gp3 = kick_pow * 6
pow6:
        lda kick_pow
        asl a
        sta gp3
        asl a
        clc
        adc gp3
        sta gp3
        lda #0
        rol a
        sta gp3+1
        rts

; sp0 = los_x + gp3 toward the offense's attack
ahead_los:
        lda off_dir
        bne +
        clc
        lda los_x
        adc gp3
        sta sp0
        lda los_x+1
        adc gp3+1
        sta sp0+1
        rts
+       sec
        lda los_x
        sbc gp3
        sta sp0
        lda los_x+1
        sbc gp3+1
        sta sp0+1
        rts

; sp1 = 426 + kick_acc * A
acc_y:
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda kick_acc
        bpl +
        eor #$ff
        inc a
+       sta MULTINA
        lda kick_acc
        bmi +
        clc
        lda #<426
        adc MULTOUT
        sta sp1
        lda #>426
        adc MULTOUT+1
        sta sp1+1
        rts
+       sec
        lda #<426
        sbc MULTOUT
        sta sp1
        lda #>426
        sbc MULTOUT+1
        sta sp1+1
        rts

; |kick_acc| -> A
acc_abs:
        lda kick_acc
        bpl +
        eor #$ff
        inc a
+       rts

; sp1 = 426 +- 300 at random
rand_y:
        lda #240
        jsr rand_below
        asl a
        sta sp1
        lda #0
        rol a
        sta sp1+1
        clc
        lda sp1
        adc #<(426 - 240)
        sta sp1
        lda sp1+1
        adc #>(426 - 240)
        sta sp1+1
        rts

; punt or field goal, kick_t after the snap
do_kick:
        lda #1                          ; (the stats count only kicks that happened)
        sta kicked
        lda play_kind
        cmp #PK_FG
        bne +
        jmp _fg
+       lda kick_human
        beq _cpup
        jsr pow6                        ; 30 to 54 yards; a shank goes half as far
        clc
        lda gp3
        adc #<480
        sta gp3
        lda gp3+1
        adc #>480
        sta gp3+1
        jsr acc_abs
        cmp #25
        bcc +
        lsr gp3+1
        ror gp3
+       jsr ahead_los
        lda #8
        jsr acc_y
        bra _pfly
_cpup:  ; punt: 38 to 52 yards past the line of scrimmage
        lda #224
        jsr rand_below
        clc
        adc #<(38 * 16)
        sta gp3
        lda #>(38 * 16)
        adc #0
        sta gp3+1
        lda off_dir
        bne +
        clc
        lda los_x
        adc gp3
        sta sp0
        lda los_x+1
        adc gp3+1
        sta sp0+1
        bra ++
+       sec
        lda los_x
        sbc gp3
        sta sp0
        lda los_x+1
        sbc gp3+1
        sta sp0+1
+       jsr rand_y
_pfly:  lda #74
        sta b_T
        lda #64
        sta b_H
        lda #BK_PUNT
        jsr throw_to_pos
        lda #SFX_KICK
        jmp sfx_play
_fg:    lda kick_human
        beq +
        jsr fg_human
        jmp _fly
+       ; distance in yards: |goal line - los| / 16 + 17
        jsr fg_yards
        sta gp3
        jsr fg_chance                   ; A = chance out of 256
        sta gp3+1
        jsr rand
        ldx #0
        cmp gp3+1
        bcs +
        inx
+       stx b_good
        ; the uprights: end line, Y = 426 (+- 50 when good, wide by 70-150 when missed)
        lda off_dir
        bne +
        lda #<1920
        sta sp0
        lda #>1920
        sta sp0+1
        bra ++
+       lda #0
        sta sp0
        sta sp0+1
+       lda b_good
        beq _miss
        lda #100
        jsr rand_below
        clc
        adc #<(426 - 50)
        sta sp1
        lda #>(426 - 50)
        adc #0
        sta sp1+1
        bra _fly
_miss:  lda #80
        jsr rand_below
        clc
        adc #70
        sta gp3
        jsr rand
        and #1
        beq +
        clc
        lda #<426
        adc gp3
        sta sp1
        lda #>426
        adc #0
        sta sp1+1
        bra _fly
+       sec
        lda #<426
        sbc gp3
        sta sp1
        lda #>426
        sbc #0
        sta sp1+1
_fly:   lda #56
        sta b_T
        lda #48
        sta b_H
        ; a kick that reaches the end line (sp0 = 0 or 1920) goes on through the uprights: the
        ; flight lands 1/4 further along the same line, so at the end line (4/5 of the flight)
        ; its height is 4 H 0.8 0.2 = 0.64 H = 46 lines, between the crossbar (26) and the
        ; tops of the uprights (72), not down at the foot of the post. Short kicks come down
        ; at the goal line as before.
        lda sp0
        ora sp0+1
        beq _thru
        lda sp0
        cmp #<1920
        bne _kick
        lda sp0+1
        cmp #>1920
        bne _kick
_thru:  sec                             ; sp0 += (sp0 - ball_x) / 4
        lda sp0
        sbc ball_x
        sta gp2
        lda sp0+1
        sbc ball_x+1
        jsr _q4
        clc
        lda sp0
        adc gp2
        sta sp0
        lda sp0+1
        adc gp2+1
        sta sp0+1
        sec                             ; sp1 += (sp1 - ball_y) / 4
        lda sp1
        sbc ball_y
        sta gp2
        lda sp1+1
        sbc ball_y+1
        jsr _q4
        clc
        lda sp1
        adc gp2
        sta sp1
        lda sp1+1
        adc gp2+1
        sta sp1+1
        lda #70                         ; 56 * 5 / 4 ticks
        sta b_T
        lda #72
        sta b_H
_kick:  lda #BK_FG
        jsr throw_to_pos
        lda #SFX_KICK
        jmp sfx_play
; A:gp2 (signed 16 bits, A the high byte) / 4 -> gp2 (arithmetic shift)
_q4:    sta gp2+1
        ldx #2
-       lda gp2+1
        cmp #$80
        ror gp2+1
        ror gp2
        dex
        bne -
        rts

; a field goal from the kick meter: power gives the range (30 to 65 yards), and the aim
; must land within a window that narrows with distance -> b_good, sp0 / sp1
fg_human:
        jsr fg_yards
        sta gp3                         ; yards
        lda kick_pow
        sta MULTINA
        lda #9
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda MULTOUT
        sta gp2
        lda MULTOUT+1
        ldx #4
-       lsr a
        ror gp2
        dex
        bne -
        lda gp2
        clc
        adc #30
        sta gp2                         ; range
        lda #0
        sta b_good
        lda gp3
        cmp gp2
        bcc _in
        beq _in
        ; short: it comes down at the goal line
        lda off_dir
        bne +
        lda #<GOAL_R
        sta sp0
        lda #>GOAL_R
        sta sp0+1
        bra ++
+       lda #GOAL_L
        sta sp0
        lda #0
        sta sp0+1
+       lda #3
        jmp acc_y
_in:    lda off_dir                     ; it reaches the uprights (the end line)
        bne +
        lda #<1920
        sta sp0
        lda #>1920
        sta sp0+1
        bra ++
+       lda #0
        sta sp0
        sta sp0+1
+       ldx #0                          ; window = 14 - yards / 6 (at least 3)
        lda gp3
-       cmp #6
        bcc +
        sbc #6
        inx
        bra -
+       stx gp2+1
        sec
        lda #14
        sbc gp2+1
        bcc +
        cmp #3
        bcs ++
+       lda #3
+       sta gp2+1
        jsr acc_abs
        cmp gp2+1
        beq _good
        bcs _wide
_good:  lda #1
        sta b_good
        lda #3
        jmp acc_y
_wide:  jsr acc_abs                      ; 426 +- (60 + |acc| * 3)
        sta gp2
        asl a
        clc
        adc gp2
        clc
        adc #60
        sta gp2
        lda kick_acc
        bmi +
        clc
        lda #<426
        adc gp2
        sta sp1
        lda #>426
        adc #0
        sta sp1+1
        rts
+       sec
        lda #<426
        sbc gp2
        sta sp1
        lda #>426
        sbc #0
        sta sp1+1
        rts

; field goal distance in yards -> A
fg_yards:
        lda off_dir
        bne +
        sec
        lda #<GOAL_R
        sbc los_x
        sta gp0
        lda #>GOAL_R
        sbc los_x+1
        sta gp0+1
        bra ++
+       sec
        lda los_x
        sbc #<GOAL_L
        sta gp0
        lda los_x+1
        sbc #>GOAL_L
        sta gp0+1
+       ldx #4
-       lsr gp0+1
        ror gp0
        dex
        bne -
        lda gp0
        clc
        adc #17
        rts

; A = yards -> A = chance (of 256) of a good kick
fg_chance:
        lsr a
        lsr a
        lsr a                           ; 8-yard bands
        cmp #9
        bcc +
        lda #8
+       tax
        lda fg_tab,x
        rts
fg_tab: .byte 252, 252, 250, 240, 225, 205, 170, 110, 20   ; 0-7 .. 64+ yards

;=======================================================================================
; rules: touchdown, out of bounds, tackles
;=======================================================================================
rules:
        lda ball_state
        cmp #BS_HELD
        beq +
        rts
+       ldx carrier
        cpx #NP
        bcc +
        rts
+       stx sim_i
        ; out of bounds off a sideline first: a step that crosses the sideline and the
        ; goal line together is out, not a touchdown
        lda p_yh,x
        bmi _out
        cmp #>FIELD_W
        bcc +
        bne _out
        lda p_yl,x
        cmp #<FIELD_W
        bcs _out
+       lda p_xh,x                      ; behind the left end line (x < 0): out, whichever
        bmi _out                        ; way he attacks (a safety or touchback, not a TD)
        ; touchdown: across the goal line he's attacking
        lda carrier_team
        jsr dir_of_team
        bne _tdl
        lda p_xh,x
        cmp #>GOAL_R
        bcc _oob
        bne _td
        lda p_xl,x
        cmp #<GOAL_R
        bcc _oob
        bra _td
_tdl:   lda p_xh,x
        bne _oob
        lda p_xl,x
        cmp #GOAL_L + 1
        bcs _oob
_td:    lda #PR_TD
        jmp end_play
_oob:   ; out of bounds off an end line
        lda p_xh,x
        bmi _out
        cmp #>1920
        bcc _tackle
        bne _out
        lda p_xl,x
        cmp #<1920
        bcc _tackle
_out:   lda #PR_OOB
        jmp end_play
_tackle:
        ; the quarterback holding the ball before a throw can be sacked too
        ldy #0
_l:     tya
        jsr team_of
        cmp carrier_team
        beq _n
        lda p_state,y
        cmp #ST_DOWN
        beq _n
        cmp #ST_ENGAGED
        beq _n
        lda p_cool,y
        bne _n
        jsr dist_xy
        lda sp3+1
        bne _n
        lda sp3
        cmp #18
        bcs _n
        ; a tackle try
        lda p_state,y
        cmp #ST_DIVE
        bne +
        lda #245
        bra _spin
+       lda #170
        ldx carrier
        cpx qb_idx
        bne _spin
        lda #210                        ; QBs go down easily
_spin:  ldx spin_t                      ; (dives too)
        beq _try
        ldx carrier_team
        pha
        lda team_ctrl,x
        tax
        pla
        cpx #0
        beq _try
        lda #0                          ; a human's spin move: can't be tackled
_try:   sta gp3
        sty gp3+1
        jsr rand
        ldy gp3+1
        ldx sim_i
        cmp gp3
        bcs _miss
        ; a fumble? (a diving hit jars it loose twice as often)
        lda opt_fumble
        beq +
        lda #FUMBLE_CHANCE
        ldx p_state,y
        cpx #ST_DIVE
        bne +
        asl a
+       sta gp3
        jsr rand
        ldy gp3+1
        ldx sim_i
        cmp gp3
        bcs +
        jmp fumble
+       ; down he goes
        jsr pen_tackle_check            ; (a face mask now and then; keeps Y)
        lda #ST_DOWN
        sta p_state,y
        lda #$ff
        sta p_timer,y
        lda #PO_DOWN
        sta p_pose,y
        lda #SFX_HIT
        jsr sfx_play
        lda #PR_TACKLE
        jmp end_play
_miss:  lda p_state,y                   ; broken tackle: a person's man (his own or
        cmp #ST_HUMAN                   ; diving: only people dive) gets up still his;
        beq _hu                         ; the computer's pursue
        cmp #ST_DIVE
        bne _pu
_hu:    lda #ST_HUMAN
        bra _st
_pu:    lda #ST_PURSUE
_st:    sta p_after,y
        lda #ST_DOWN
        sta p_state,y
        lda #36
        sta p_timer,y
        lda #60
        sta p_cool,y
_n:     iny
        cpy #NP
        bne _l
        rts

; the play ends with result A at the carrier's spot
end_play:
        sta play_result
        ldx sim_i
        lda p_xl,x
        sta res_x
        lda p_xh,x
        sta res_x+1
        lda p_yl,x
        sta res_y
        lda p_yh,x
        sta res_y+1
        lda carrier_team
        sta res_team
        lda play_result
        cmp #PR_TACKLE
        bne +
        lda #ST_DOWN
        sta p_state,x
        lda #$ff
        sta p_timer,x
        lda #PO_DOWN
        sta p_pose,x
+       lda #BS_DEAD
        sta ball_state
        rts

engaged_push:
        rts

;=======================================================================================
; animation
;=======================================================================================
anim_player:
        lda p_vxh,x                     ; |vx|
        bpl +
        lda p_vxl,x
        eor #$ff
        clc
        adc #1
        sta gp0
        lda p_vxh,x
        eor #$ff
        adc #0
        sta gp0+1
        bra ++
+       lda p_vxl,x
        sta gp0
        lda p_vxh,x
        sta gp0+1
+       ; facing: only when clearly moving sideways
        lda gp0+1
        bne _face
        lda gp0
        cmp #$30
        bcc _spd
_face:  lda #0
        bit p_vxh,x
        bpl +
        lda #$40
+       sta p_face,x
        lda p_state,x                   ; a quarterback dropping back keeps facing
        cmp #ST_QB_DROP                 ; downfield
        beq +
        cmp #ST_QB_POCKET
        bne _spd
+       lda #0
        ldy off_dir
        beq +
        lda #$40
+       sta p_face,x
_spd:   lda p_vyh,x                     ; + |vy|
        bpl +
        lda p_vyl,x
        eor #$ff
        clc
        adc #1
        sta gp1
        lda p_vyh,x
        eor #$ff
        adc #0
        sta gp1+1
        bra ++
+       lda p_vyl,x
        sta gp1
        lda p_vyh,x
        sta gp1+1
+       clc
        lda gp0
        adc gp1
        sta gp0
        lda gp0+1
        adc gp1+1
        sta gp0+1
        bne _run
        lda gp0
        cmp #$50
        bcs _run
        lda #PO_STAND
        sta p_cur,x
        rts
_run:   ldy #5                          ; anim += speed >> 5
-       lsr gp0+1
        ror gp0
        dey
        bne -
        clc
        lda p_anim,x
        adc gp0
        sta p_anim,x
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        clc
        adc #PO_RUN
        sta p_cur,x
        rts

;=======================================================================================
; drawing
;=======================================================================================
sim_draw:
        ; project everyone
        ldx #0
_p:     stx sim_i
        lda p_xl,x
        sta pj_x
        lda p_xh,x
        sta pj_x+1
        lda p_yl,x
        sta pj_y
        lda p_yh,x
        sta pj_y+1
        jsr proj
        ldx sim_i
        lda pj_line
        sta p_line,x
        txa
        asl a
        tay
        lda pj_sx
        sta p_sx,y
        lda pj_sx+1
        sta p_sx+1,y
        inx
        cpx #NP
        bne _p
        ; insertion sort of order[] by line (far first)
        ldx #1
_s:     stx _si
        lda order,x
        sta gp0
        tay
        lda p_line,y
        sta gp0+1
        ldy _si
_s2:    cpy #0
        beq _s3
        lda order-1,y
        tax
        lda p_line,x
        cmp gp0+1
        bcc _s3
        beq _s3
        lda order-1,y
        sta order,y
        dey
        bra _s2
_s3:    lda gp0
        sta order,y
        ldx _si
        inx
        cpx #NP
        bne _s
        ; the first-down line and a flag on the ground, then the players far to near
        lda #0
        sta obj_force
        jsr draw_fd_line
        jsr draw_flag
        ldx #0
_d:     stx _di
        lda order,x
        sta sim_i
        jsr draw_player
        ldx _di
        inx
        cpx #NP
        bne _d
        jsr draw_arrow
        jsr draw_tri
        jsr draw_ball
        jmp draw_markers
_si:    .byte 1
_di:    .byte 0

; player sim_i (and his marker ring when a human runs him)
draw_player:
        ldx sim_i
        txa
        asl a
        tay
        sec
        lda p_sx,y
        sbc #8
        sta obj_x
        lda p_sx+1,y
        sbc #0
        sta obj_x+1
        ; ring under a human-controlled player
        lda human
        cmp sim_i
        beq _r0
        lda human+1
        cmp sim_i
        bne _body
        ldy #1
        bra _ring
_r0:    ldy #0
_ring:  lda team_ctrl,y                 ; 1 = player 1 (cyan), 2 = player 2 (orange)
        clc
        adc #4
        jsr misc_char
        lda p_line,x
        sec
        sbc #6
        sta obj_y
        lda #0
        sbc #0
        sta obj_y+1
        lda #1
        sta obj_h
        lda #0
        sta obj_flip
        jsr vid_obj
        ldx sim_i
_body:  ; pose
        lda p_pose,x
        cmp #$ff
        bne _pose
        lda p_state,x
        cmp #ST_DOWN
        bne +
        lda #PO_DOWN
        bra _pose
+       cmp #ST_DIVE
        bne +
        lda #PO_DIVE
        bra _pose
+       cmp #ST_CATCH
        bne +
        lda b_T
        sec
        sbc b_t
        cmp #12
        bcs +
        lda #PO_CATCH
        bra _pose
+       cpx qb_idx
        bne +
        lda throw_pose_t
        beq +
        lda #PO_THROW
        bra _pose
+       lda p_cur,x
_pose:  sta gp0
        txa
        jsr team_of
        beq +
        lda #PLAYER_FRAMES
+       clc
        adc gp0
        sta gp0                         ; frame * 9 (< 256)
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
        lda p_line,x
        sec
        sbc #22
        sta obj_y
        lda #0
        sbc #0
        sta obj_y+1
        lda #3
        sta obj_h
        lda p_face,x
        sta obj_flip
        jmp vid_obj

; A = misc frame -> obj_char
misc_char:
        sta gp0
        asl a
        asl a
        clc
        adc gp0                         ; * 5
        clc
        adc #<MISC_CHAR0
        sta obj_char
        lda #>MISC_CHAR0
        adc #0
        sta obj_char+1
        rts

; the target arrow over the receiver the human QB would throw to
draw_arrow:
        ldx target_pick
        cpx #NP
        bcs _out
        txa
        asl a
        tay
        sec
        lda p_sx,y
        sbc #8
        sta obj_x
        lda p_sx+1,y
        sbc #0
        sta obj_x+1
        lda p_line,x
        sec
        sbc #32
        sta obj_y
        lda #0
        sbc #0
        sta obj_y+1
        lda #7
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

; a shimmering triangle over the head of each player a human runs: green on the side
; with the ball, red on the side without it (one triangle in a 1-player game)
draw_tri:
        jsr shim_cycle
        ldy #0
_t:     sty tri_side
        lda team_ctrl,y
        beq _n
        ldx human,y
        cpx #NP
        bcs _n
        txa
        asl a
        tay
        sec
        lda p_sx,y
        sbc #8
        sta obj_x
        lda p_sx+1,y
        sbc #0
        sta obj_x+1
        lda p_line,x
        sec
        sbc #31
        sta obj_y
        lda #0
        sbc #0
        sta obj_y+1
        lda off_team                    ; the side with the ball: the carrier's, or the
        ldx carrier                     ; offense's while nobody has it
        cpx #NP
        bcs +
        lda carrier_team
+       ldx #MISC_TRI_GREEN
        cmp tri_side
        beq +
        ldx #MISC_TRI_RED
+       txa
        jsr misc_char
        lda #1
        sta obj_h
        sta obj_force
        lda #0
        sta obj_flip
        jsr vid_obj
        lda #0
        sta obj_force
_n:     ldy tri_side
        iny
        cpy #2
        bne _t
        ldx sim_i
        rts

MISC_TRI_GREEN  = 20
MISC_TRI_RED    = 21
tri_side:       .byte 0
shim_t:         .byte 0

; the shimmer: a bright band runs along the triangles' 4 diagonal stripes (palette
; entries PAL_SHIM + 0-3 green, + 4-7 red)
shim_cycle:
        inc shim_t
        lda shim_t
        lsr a
        sta tri_ph
        ldx #0
_e:     txa                             ; stripe k: phase - 4k (the band moves along)
        asl a
        asl a
        eor #$ff
        sec
        adc tri_ph
        and #15
        tay
        lda shim_gr,y
        sta pal_rgb
        lda shim_gg,y
        sta pal_rgb+1
        lda shim_gb,y
        sta pal_rgb+2
        phy
        txa
        clc
        adc #PAL_SHIM
        tay
        jsr pal_put
        ply
        lda shim_rr,y
        sta pal_rgb
        lda shim_rg,y
        sta pal_rgb+1
        lda shim_rb,y
        sta pal_rgb+2
        txa
        clc
        adc #PAL_SHIM + SHIM_N
        tay
        jsr pal_put
        inx
        cpx #SHIM_N
        bne _e
        rts
tri_ph:         .byte 0
shim_gr:  .byte 16, 35, 74, 132, 191, 210, 191, 132, 74, 35, 16, 16, 16, 16, 16, 16
shim_gg:  .byte 140, 152, 174, 209, 244, 255, 244, 209, 174, 152, 140, 140, 140, 140, 140, 140
shim_gb:  .byte 28, 46, 83, 137, 192, 210, 192, 137, 83, 46, 28, 28, 28, 28, 28, 28
shim_rr:  .byte 160, 170, 188, 217, 246, 255, 246, 217, 188, 170, 160, 160, 160, 160, 160, 160
shim_rg:  .byte 16, 35, 74, 132, 191, 210, 191, 132, 74, 35, 16, 16, 16, 16, 16, 16
shim_rb:  .byte 16, 34, 71, 126, 182, 200, 182, 126, 71, 34, 16, 16, 16, 16, 16, 16

draw_ball:
        lda #1
        sta obj_h
        sta obj_force
        lda #0
        sta obj_flip
        lda ball_state
        cmp #BS_AIR
        beq _air
        ldx carrier
        cpx #NP
        bcs _ground
        ; carried: at his hands
        txa
        asl a
        tay
        lda p_face,x
        sta obj_flip
        lda p_sx,y
        sta obj_x
        lda p_sx+1,y
        sta obj_x+1
        lda obj_flip
        bne +
        sec                             ; facing right: ball a little ahead
        lda obj_x
        sbc #3
        sta obj_x
        bcs ++
        dec obj_x+1
        bra ++
+       sec
        lda obj_x
        sbc #13
        sta obj_x
        bcs +
        dec obj_x+1
+       lda p_line,x
        sec
        sbc #15
        sta obj_y
        lda #0
        sbc #0
        sta obj_y+1
        lda #0
        jsr misc_char
        jmp _put
_ground:
        cpx #$fd                        ; (with a downed carrier: hidden under him)
        beq _out
        jsr ball_proj
        lda #0
        jsr misc_char
        jmp _put
_air:   jsr ball_proj
        ; shadow on the ground
        lda #4
        jsr misc_char
        jsr vid_obj
        sec
        lda obj_y
        sbc ball_h
        sta obj_y
        lda obj_y+1
        sbc #0
        sta obj_y+1
        lda ball_kind
        cmp #BK_KICKOFF
        bcs _tumble
        lda b_sx+1
        bpl +
        lda #$40
        sta obj_flip
+       lda b_t
        asl a
        cmp b_T
        lda #1                          ; rising: nose up
        bcc +
        lda #2
+       jsr misc_char
        bra _put
_tumble:
        lda b_t
        and #4
        beq +
        lda #3
+       jsr misc_char
_put:   jsr vid_obj
        lda #0
        sta obj_force
_out:   rts

; the ball's ground spot -> obj_x / obj_y (sprite of 16 x 8, centred, on the ground)
ball_proj:
        lda ball_x
        sta pj_x
        lda ball_x+1
        sta pj_x+1
        lda ball_y
        sta pj_y
        lda ball_y+1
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
        rts

; the yellow first-down line across the field (as on television), under the players:
; one 16 x 8 piece a character row, leaning with the perspective (misc frames 9-17 lean
; -4..4 pixels over the 8 lines; 18 and 19 are its ends on rows 3 and 22). Not when the
; line to gain is the goal line.
FDL_ROW0        = 3
FDL_ROW1        = 22
fdl_y_lo:       .byte <((range(FDL_ROW0, FDL_ROW1 + 2) * 8 - 30) * 256 / 45)
fdl_y_hi:       .byte >((range(FDL_ROW0, FDL_ROW1 + 2) * 8 - 30) * 256 / 45)
fdl_x:          .word 0                 ; screen x at the top of the row being drawn
fdl_r:          .byte 0
draw_fd_line:
        lda play_kind
        bne _out
        lda pat_mode
        bne _out
        lda fd_x+1
        cmp #$ff
        beq _out
        lda gstate
        cmp #GS_CALL
        beq +
        cmp #GS_LINEUP
        beq +
        cmp #GS_PRESNAP
        beq +
        cmp #GS_LIVE
        bne _out
+       jsr goal_to_go
        bcs _out
        lda fd_x
        sta pj_x
        lda fd_x+1
        sta pj_x+1
        lda #0
        sta fdl_r
        jsr _proj                       ; x at the top of row 3
        lda #1
        sta obj_h
        lda #0
        sta obj_flip
_row:   lda pj_sx
        sta fdl_x
        lda pj_sx+1
        sta fdl_x+1
        inc fdl_r
        jsr _proj                       ; x at the top of the next row
        ldx fdl_r
        lda #18                         ; the ends
        cpx #1
        beq _put
        lda #19
        cpx #FDL_ROW1 - FDL_ROW0 + 1
        beq _put
        sec                             ; lean = next - this, kept in -4..4
        lda pj_sx
        sbc fdl_x
        bpl +
        cmp #<-4
        bcs ++
        lda #<-4
        bra ++
+       cmp #5
        bcc +
        lda #4
+       clc
        adc #13                         ; frame 9 + 4 + lean
_put:   jsr misc_char
        sec
        lda fdl_x
        sbc #7
        sta obj_x
        lda fdl_x+1
        sbc #0
        sta obj_x+1
        lda fdl_r
        clc
        adc #FDL_ROW0 - 1
        asl a
        asl a
        asl a
        sta obj_y
        lda #0
        sta obj_y+1
        jsr vid_obj
        lda fdl_r
        cmp #FDL_ROW1 - FDL_ROW0 + 1
        bne _row
_out:   rts
_proj:  ldx fdl_r
        lda fdl_y_lo,x
        sta pj_y
        lda fdl_y_hi,x
        sta pj_y+1
        jmp proj

; first-down markers (yellow arrows) on both sidelines
draw_markers:
        lda play_kind
        bne _out
        lda fd_x+1
        cmp #$ff
        beq _out
        lda #<-20
        ldx #$ff
        jsr _one
        lda #<866
        ldx #>866
_one:   sta pj_y
        stx pj_y+1
        lda fd_x
        sta pj_x
        lda fd_x+1
        sta pj_x+1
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
        sbc #9
        sta obj_y
        lda pj_line+1
        sbc #0
        sta obj_y+1
        lda #7
        jsr misc_char
        lda #1
        sta obj_h
        lda #0
        sta obj_flip
        jmp vid_obj
_out:   rts

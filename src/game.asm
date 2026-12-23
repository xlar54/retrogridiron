;=======================================================================================
; game.asm - the game around the plays: title, play calling, downs, scoring, kicks,
; the clock, quarters, overtime, the scoreboard and the camera.
;
; Team 0 is the THUNDER (red and gold, player 1), team 1 the COMETS (white and blue,
; player 2 or the computer). Ends switch every quarter.
;=======================================================================================

GS_TITLE        = 0
GS_CALL         = 1                     ; play calling (HUD menus)
GS_LINEUP       = 2                     ; players walk to the formation
GS_PRESNAP      = 3                     ; set: fire hikes
GS_LIVE         = 4
GS_DEAD         = 5                     ; whistle: the result shows for a moment
GS_OVER         = 6
GS_OPTIONS      = 7                     ; the options screen (screens.asm)
GS_PENALTY      = 8                     ; the referee signals a foul (penalty.asm)
GS_BOOK         = 9                     ; the playbook pages (F1 while calling plays)
GS_HALF         = 10                    ; the HALF TIME! banner, until fire
GS_STATS        = 11                    ; the game stats (stats.asm): at half time, after the game
GS_FINAL        = 12                    ; the final score: helmets, FINAL and the score (stats.asm)

NX_SCRIM        = 0
NX_KICKOFF      = 1
NX_PAT          = 2

        .weak
DBG_AUTO        = 0                     ; 1: start a CPU-vs-CPU demo at once (tests)
DBG_ONSIDE      = 0                     ; 1: the computer always kicks onside (tests)
DBG_QLEN        = 0                     ; the demo's quarter length (qlen_tab index)
DBG_PLAY        = $ff                   ; tests: the computer always calls this play
DBG_DEF         = $ff                   ; tests: ... and this defense
        .endweak

gstate:         .byte GS_TITLE
gtimer:         .word 0
nplayers:       .byte 1                 ; 0 demo (CPU v CPU), 1, 2
qlen_i:         .byte 1
qlen_tab:       .byte 2, 3, 5, 8, 15    ; quarter minutes
score:          .byte 0, 0
quarter:        .byte 1
clock:          .word 0                 ; seconds left in the quarter
down:           .byte 1
dir0:           .byte 0                 ; attack direction of team 0
pat_mode:       .byte 0                 ; 1: this play is a try after a touchdown
kick_first:     .byte 1                 ; team that kicked off the first half
nx_kind:        .byte 0
nx_team:        .byte 0
nx_yards:       .byte 0
msg:            .word 0                 ; HUD row 1 message while dead
msg_ink:        .byte 4
sel:            .byte 0, 0              ; menu choice of each team
lock:           .byte 0, 0              ; menu choice made
p_in:           .byte 0, 0              ; player 1 / 2 stick
p_new:          .byte 0, 0
p_prev:         .byte 0, 0
dbg_joy2:       .byte 0                 ; test harness: player 2's stick
dbg_state:      .byte 0                 ; (copy of gstate for the harness)
plays_run:      .word 0                 ; (count, for tests)
cam_tx:         .word 0
timeouts:       .byte 3, 3              ; left this half
runoff:         .byte 0                 ; seconds the clock still runs between plays
runoff_t:       .byte 0                 ; frames to the next of those seconds
po_team:        .byte 0                 ; play_over: the offense at the snap
RUNOFF_FRAMES   = 10                    ; the clock ticks a second every 10 frames then
tmw_done:       .byte 0                 ; the two-minute warning was given this quarter
flash:          .word 0                 ; a short notice on HUD row 1 (timeout, warning)
flash_t:        .byte 0
meter_stage:    .byte 0                 ; kick meter: 0 power, 1 aim, 2 done
meter_half:     .byte 0                 ; (the aim's every-other-tick count)
huddled:        .byte 0
meter_p:        .byte 0
meter_pd:       .byte 2
meter_a:        .byte 0
meter_ad:       .byte 3
book_list:      .fill BOOK_PAGES        ; the playbook pages to show, in order
book_n:         .byte 0
book_i:         .byte 0
book_cam:       .word 0                 ; the camera, kept while the pages show

;---------------------------------------------------------------------------------------
game_init:
        ldx #0
        lda #0
        jsr set_team
        ldx #1
        lda #1
        jsr set_team
        lda #$ff
        sta fd_x
        sta fd_x+1
        .if DBG_AUTO
        lda #0
        sta nplayers
        lda #DBG_QLEN
        sta qlen_i
        jmp field_start
        .else
        jmp title_enter
        .endif

;---------------------------------------------------------------------------------------
; one frame of the game
game_frame:
        jsr read_players
        lda typ_team                    ; (keys typed in play pile up in the queue)
        bpl +
        jsr key_flush_q
+       lda flash_t
        beq +
        dec flash_t
+       lda banner_t
        beq +
        dec banner_t
+       lda attract                     ; fire stops the demo
        beq +
        lda p_new
        ora p_new+1
        and #JOY_FIRE
        beq +
        jmp attract_stop
+       jsr between_plays
        bcs +                           ; (the quarter ended before the snap)
        lda gstate
        sta dbg_state
        asl a
        tax
        jsr _go
        jsr hud_flash
+       jsr crowd_frame
        jmp crowd_volumes
_go:    jmp (gs_tab,x)

; the notice, if one is up, on the right of HUD row 1
hud_flash:
        lda flash_t
        beq _out
        lda gstate
        cmp #GS_TITLE
        beq _out
        cmp #GS_OVER
        beq _out
        cmp #GS_OPTIONS
        beq _out
        cmp #GS_STATS
        beq _out
        cmp #GS_FINAL
        beq _out
        ldx #46
        ldy #1
        jsr hud_at
        lda #' '
        ldx #34
        jsr hud_fill
        ldx #48
        ldy #1
        jsr hud_at
        lda #12
        sta hud_ink
        lda flash
        ldy flash+1
        jmp hud_puts
_out:   rts
gs_tab: .word gs_title, gs_call, gs_lineup, gs_presnap, gs_live, gs_dead, gs_over
        .word gs_options, gs_penalty, gs_book, gs_half, gs_stats, gs_final

;---------------------------------------------------------------------------------------
; the picture of one frame (main loop): the title / options over the title picture, or
; the field with the players, flag, referee, his words and a banner
game_draw:
        lda gstate
        cmp #GS_TITLE
        beq _menu
        cmp #GS_OPTIONS
        beq _menu
        cmp #GS_BOOK
        beq _menu
        cmp #GS_STATS
        beq _menu
        cmp #GS_FINAL
        beq _menu
        jsr cam_update
        jsr vid_begin
        jsr sim_draw
        jsr pen_draw
        lda banner_t
        beq +
        jsr ovl_banner
+       jmp vid_flip
_menu:  lda #0
        sta cam_x
        sta cam_x+1
        jsr vid_begin
        lda gstate
        cmp #GS_OPTIONS
        bne +
        jsr options_draw
+       lda gstate
        cmp #GS_STATS
        bne +
        jsr stats_draw
+       lda gstate
        cmp #GS_FINAL
        bne +
        jsr final_draw
+       jmp vid_flip

;---------------------------------------------------------------------------------------
read_players:
        lda joy_port2
        ora joy_keys
        sta p_in
        lda joy_port1
        ldx nplayers
        cpx #2
        beq +
        ora p_in                        ; one player: either port
        sta p_in
        lda #0
+       ora dbg_joy2
        sta p_in+1
        ldx #1
-       lda p_prev,x
        eor #$ff
        and p_in,x
        sta p_new,x
        lda p_in,x
        sta p_prev,x
        dex
        bpl -
        ldx #1
_t:     ldy team_ctrl,x
        beq _cpu
        dey
        lda p_in,y
        sta human_team_in,x
        lda p_new,y
        sta human_team_new,x
        bra _n
_cpu:   lda #0
        sta human_team_in,x
        sta human_team_new,x
_n:     dex
        bpl _t
        rts

;---------------------------------------------------------------------------------------
; between plays: the clock runs off (if it was left running), timeouts stop it, and the
; quarter can end before the snap. Carry set when the quarter just ended.
between_plays:
        lda gstate
        cmp #GS_DEAD
        beq _run
        cmp #GS_CALL
        beq _run
        cmp #GS_LINEUP
        beq _run
        cmp #GS_PRESNAP
        beq _run
        cmp #GS_BOOK                    ; reading the playbook: the clock still runs off,
        beq _tick                       ; and the quarter ends back at the play call
        clc
        rts
_run:   jsr timeout_check
_tick:  lda runoff
        beq _chk
        dec runoff_t
        bne _chk
        lda #RUNOFF_FRAMES
        sta runoff_t
        dec runoff
        lda #1
        sta gp0
        jsr clock_sub
_chk:   lda gstate
        cmp #GS_DEAD                    ; (after the whistle next_play looks)
        beq _no
        cmp #GS_BOOK
        beq _no
        lda pat_mode
        bne _no
        lda untimed                     ; the untimed down is still to be played
        bne _no
        lda nx_kind
        cmp #NX_SCRIM
        bne _no
        lda clock
        ora clock+1
        bne _no
        lda #0                          ; time ran out before the snap
        sta runoff
        jsr next_play
        sec
        rts
_no:    clc
        rts

; a timeout: a human pushes up while the clock runs between plays; the computer calls
; one when it is short of time
timeout_check:
        lda runoff
        beq _out
        ldx #1
_t:     lda timeouts,x
        beq _n
        lda team_ctrl,x
        beq _cpu
        lda human_team_new,x
        and #JOY_UP
        beq _n
        bra _call
_cpu:   jsr cpu_wants_timeout
        bcc _n
_call:  dec timeouts,x
        lda #0
        sta runoff
        jsr timeout_msg
        jsr set_flash
        lda #WH_DOUBLE
        jmp whistle
_n:     dex
        bpl _t
_out:   rts

; "TIMEOUT " and team X's name -> A/Y
flash_buf:      .fill 20
timeout_msg:
        ldy #0
-       lda m_to,y
        beq +
        sta flash_buf,y
        iny
        bra -
+       sty gp1
        jsr team_name_ptr
        sta gp0
        sty gp0+1
        ldy #0
        ldx gp1
-       lda (gp0),y
        sta flash_buf,x
        beq +
        inx
        iny
        bra -
+       lda #<flash_buf
        ldy #>flash_buf
        rts

; carry set when the computer's team X wants a timeout (keeps X)
cpu_wants_timeout:
        lda clock+1
        bne _no
        lda clock
        cmp #151
        bcs _no
        lda quarter
        cmp #2
        bne _late
        cpx off_team                    ; end of the half: with the ball
        bne _no
        sec
        rts
_late:  cmp #4                          ; end of the game: when behind
        bcc _no
        txa
        eor #1
        tay
        lda score,x
        cmp score,y
        bcs _no
        sec
        rts
_no:    clc
        rts

; clock -= gp0 seconds; in the 2nd and 4th quarters the clock stops once when it gets to
; 2:00 or below (the two-minute warning: after the play that crossed it, as in the NFL).
; clock_sub_ref: the same, but the clock "before" is clk_ref (run_clock: the clock at the
; snap, as the play's own seconds came off while it ran: live_clock_tick)
clk_ref:        .word 0
clock_sub:
        lda clock
        sta clk_ref
        lda clock+1
        sta clk_ref+1
clock_sub_ref:
        jsr clock_dec
        lda tmw_done
        bne _out
        lda quarter
        cmp #2
        beq +
        cmp #4
        bne _out
+       lda clk_ref+1                   ; at 2:01 or more before
        bne +
        lda clk_ref
        cmp #121
        bcc _out
+       lda clock+1                     ; and 2:00 or less now
        bne _out
        lda clock
        cmp #121
        bcs _out
        lda #0                          ; past 2:00: the clock stops (the time the play
        sta runoff                      ; took stays used)
        lda #1
        sta tmw_done
        lda #<m_tmw
        ldy #>m_tmw
        jsr set_flash
        lda #WH_DOUBLE
        jmp whistle
_out:   rts

; the play's clock: one second off every 50 frames while the ball is live, so the
; scoreboard counts down during the play (a try takes no time). live_clock_start at the
; snap (and setup_common), live_clock_tick each live frame (gs_live)
lc_sub:         .byte 0                 ; frames into this second
lc_secs:        .word 0                 ; seconds this play has taken off already
live_clock_start:
        lda #0
        sta lc_sub
        sta lc_secs
        sta lc_secs+1
        lda clock
        sta clk_ref
        lda clock+1
        sta clk_ref+1
        rts
live_clock_tick:
        lda pat_mode
        bne _out
        inc lc_sub
        lda lc_sub
        cmp #50
        bcc _out
        lda #0
        sta lc_sub
        inc lc_secs
        bne +
        inc lc_secs+1
+       lda #1
        sta gp0
        sta st_inplay                   ; (the stats give a kick's time to the receivers)
        jsr clock_dec
        lda #0
        sta st_inplay
_out:   rts

; clock -= gp0 seconds, nothing else (but the time of possession)
clock_dec:
        jsr stats_clock
        sec
        lda clock
        sbc gp0
        sta clock
        lda clock+1
        sbc #0
        sta clock+1
        bcs +
        lda #0
        sta clock
        sta clock+1
+       rts

set_flash:
        sta flash
        sty flash+1
        lda #100
        sta flash_t
        rts

;---------------------------------------------------------------------------------------
; the crowd: a base level, louder late in a close game, while a pass is in the air, as
; a runner breaks free or nears the goal line, and after big plays (crowd_bump)
crowd_frame:
        lda #36
        sta gp2
        lda gstate
        cmp #GS_TITLE
        beq +
        cmp #GS_OPTIONS
        bne ++
+       lda #20
        sta gp2
        jmp _tgt
+       cmp #GS_FINAL                   ; the final score: the loudest of the game
        bne +
        lda #255
        sta gp2
        jmp _tgt
+       lda quarter
        cmp #4
        bcc _live
        sec                             ; |score difference| <= 8?
        lda score
        sbc score+1
        bcs +
        eor #$ff
        inc a
+       cmp #9
        bcs _live
        lda quarter
        cmp #5
        bcc +
        lda #70                         ; overtime
        bra _addb
+       lda clock+1
        bne _live
        lda clock
        cmp #240
        bcs _live
        sta gp3                         ; the last 4 minutes: up to +60
        sec
        lda #240
        sbc gp3
        lsr a
        lsr a
_addb:  jsr add_gp2
_live:  lda gstate
        cmp #GS_LIVE
        bne _tgt
        lda ball_state
        cmp #BS_AIR
        bne +
        lda ball_kind
        bne +
        lda #40                         ; a pass in the air
        jsr add_gp2
+       ldx carrier
        cpx #NP
        bcs _tgt
        jsr carrier_goal_yards          ; inside the 25: up to +100
        cmp #25
        bcs +
        eor #$ff
        sec
        adc #25
        asl a
        asl a
        jsr add_gp2
+       lda play_kind
        bne _tgt
        lda carrier_team
        cmp off_team
        bne _tgt
        jsr carrier_gain                ; 2 a yard gained
        cmp #50
        bcc +
        lda #50
+       asl a
        jsr add_gp2
_tgt:   lda crowd_boost
        cmp gp2
        bcc +
        sta gp2
+       lda crowd_boost
        beq +
        dec crowd_boost
+       lda crowd_lvl                   ; up fast, down slowly
        cmp gp2
        bcs _down
        clc
        adc #5
        bcs _top
        cmp gp2
        bcc +
_top:   lda gp2
+       sta crowd_lvl
        rts
_down:  beq _out
        lda frame_count
        and #1
        bne _out
        dec crowd_lvl
_out:   rts

; gp2 += A, at most 255
add_gp2:
        clc
        adc gp2
        bcc +
        lda #255
+       sta gp2
        rts

; yards from the carrier (X) to the goal line he attacks -> A (0..255)
carrier_goal_yards:
        lda carrier_team
        jsr team_dir
        bne _l
        sec
        lda #<GOAL_R
        sbc p_xl,x
        sta gp0
        lda #>GOAL_R
        sbc p_xh,x
        sta gp0+1
        bra _d
_l:     sec
        lda p_xl,x
        sbc #<GOAL_L
        sta gp0
        lda p_xh,x
        sbc #>GOAL_L
        sta gp0+1
_d:     bpl +
        lda #0
        rts
+       ldy #4
-       lsr gp0+1
        ror gp0
        dey
        bne -
        lda gp0+1
        beq +
        lda #255
        rts
+       lda gp0
        rts

; yards the carrier (X, of the offense) is past the line of scrimmage -> A (0 behind)
carrier_gain:
        sec
        lda p_xl,x
        sbc los_x
        sta gp0
        lda p_xh,x
        sbc los_x+1
        sta gp0+1
gain_gp0:                               ; (the same for gp0 = x - los_x)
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
        bpl +
        lda #0
        rts
+       ldy #4
-       lsr gp0+1
        ror gp0
        dey
        bne -
        lda gp0+1
        beq +
        lda #255
        rts
+       lda gp0
        rts

;---------------------------------------------------------------------------------------
; the kick meter: power sweeps up and down, fire sets it (hold down on a kickoff for an
; onside kick); then the aim swings across, fire again sets it. Carry set when done.
meter_start:
        lda #0
        sta meter_stage
        sta meter_p
        lda #2
        sta meter_pd
        lda #<-30
        sta meter_a
        lda #3
        sta meter_ad
        rts

meter_tick:
        lda meter_stage
        bne _aim
        clc
        lda meter_p
        adc meter_pd
        sta meter_p
        cmp #62
        bne +
        lda #<-2
        sta meter_pd
+       lda meter_p
        bne +
        lda #2
        sta meter_pd
+       lda human_team_new,x
        and #JOY_FIRE
        beq _no
        lda meter_p
        sta kick_pow
        lda #0
        sta kick_onside
        lda play_kind
        cmp #PK_KICKOFF
        bne +
        lda human_team_in,x
        and #JOY_DOWN
        beq +
        lda #1
        sta kick_onside
+       inc meter_stage
        lda #SFX_BLIP
        jsr sfx_play
_no:    clc
        rts
_aim:   inc meter_half              ; the aim moves every other tick (0.8 s across)
        lda meter_half
        lsr a
        bcc _fire
        clc
        lda meter_a
        adc meter_ad
        sta meter_a
        cmp #30
        bne +
        lda #<-3
        sta meter_ad
+       lda meter_a
        cmp #<-30
        bne _fire
        lda #3
        sta meter_ad
_fire:  lda human_team_new,x
        and #JOY_FIRE
        beq _no
        lda meter_a
        sta kick_acc
        lda #2
        sta meter_stage
        sec
        rts

; HUD row 1: the meter
hud_meter:
        ldy #1
        jsr hud_clear_row
        lda #1
        sta hud_ink
        ldx #2
        ldy #1
        jsr hud_at
        lda #<t_power
        ldy #>t_power
        jsr hud_puts
        lda meter_p
        lsr a
        sta gp2                         ; 0..31 bars
        lda #7
        sta hud_ink
        ldx gp2
        beq +
        lda #'='
        jsr hud_fill
+       lda #14
        sta hud_ink
        sec
        lda #32
        sbc gp2
        tax
        lda #'-'
        jsr hud_fill
        ldx #43
        ldy #1
        jsr hud_at
        lda meter_stage
        bne _aim
        lda play_kind
        cmp #PK_KICKOFF
        bne _out
        lda #1
        sta hud_ink
        lda #<t_onside
        ldy #>t_onside
        jmp hud_puts
_aim:   lda #1
        sta hud_ink
        lda #<t_aim
        ldy #>t_aim
        jsr hud_puts
        clc                             ; marker = (aim + 30) / 3
        lda meter_a
        adc #30
        ldx #0
-       cmp #3
        bcc +
        sbc #3
        inx
        bra -
+       stx gp2
        lda #0
        sta gp3
-       lda #14
        sta hud_ink
        lda #'-'
        ldx gp3
        cpx #10
        bne +
        lda #1
        sta hud_ink
        lda #'|'
+       cpx gp2
        bne +
        lda #4
        sta hud_ink
        lda #'*'
+       jsr hud_putc
        inc gp3
        lda gp3
        cmp #21
        bne -
_out:   rts

;---------------------------------------------------------------------------------------
;---------------------------------------------------------------------------------------
start_game:
        lda #0
        sta score
        sta score+1
        sta pat_mode
        sta untimed
        sta plays_run
        sta plays_run+1
        jsr stats_clear
        lda #1
        sta quarter
        ldx nplayers
        lda #1
        cpx #0
        bne +
        lda #0
+       sta team_ctrl
        lda #0
        cpx #2
        bne +
        lda #2
+       sta team_ctrl+1
        jsr reset_clock
        lda #3
        jsr set_timeouts
        lda #0
        sta dir0
        sta crowd_boost
        lda #1                          ; the COMETS kick off to the THUNDER
        sta kick_first
        sta nx_team
        lda #NX_KICKOFF
        sta nx_kind
        lda #35
        sta nx_yards
        jsr mus_stop
        jmp next_play

reset_clock:
        ldx qlen_i
        lda qlen_tab,x
        sta MULTINA
        lda #60
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda MULTOUT
        sta clock
        lda MULTOUT+1
        sta clock+1
        lda #0
        sta tmw_done
        sta runoff
        rts

; A = timeouts for each team (a new half, overtime)
set_timeouts:
        sta timeouts
        sta timeouts+1
        rts

; direction of team A -> A
team_dir:
        eor dir0
        rts

; A = yards from the offense's own goal line -> los_x
yards_to_los:
        sta MULTINA
        lda #16
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        lda off_dir
        bne +
        clc
        lda MULTOUT
        adc #<GOAL_L
        sta los_x
        lda MULTOUT+1
        adc #>GOAL_L
        sta los_x+1
        rts
+       sec
        lda #<GOAL_R
        sbc MULTOUT
        sta los_x
        lda #>GOAL_R
        sbc MULTOUT+1
        sta los_x+1
        rts

set_off_dir:
        lda off_team
        jsr team_dir
        sta off_dir
        rts

; first down at los_x: fd_x = 10 yards ahead, or the goal line
first_down:
        lda #1
        sta down
        lda off_dir
        bne _l
        clc
        lda los_x
        adc #160
        sta fd_x
        lda los_x+1
        adc #0
        sta fd_x+1
        cmp #>GOAL_R
        bcc _out
        bne +
        lda fd_x
        cmp #<GOAL_R
        bcc _out
+       lda #<GOAL_R
        sta fd_x
        lda #>GOAL_R
        sta fd_x+1
        rts
_l:     sec
        lda los_x
        sbc #160
        sta fd_x
        lda los_x+1
        sbc #0
        sta fd_x+1
        bmi +
        bne _out
        lda fd_x
        cmp #GOAL_L
        bcs _out
+       lda #<GOAL_L
        sta fd_x
        lda #>GOAL_L
        sta fd_x+1
_out:   rts

;---------------------------------------------------------------------------------------
; start whatever comes next (after the quarter / game clock checks)
next_play:
        lda pat_mode
        bne start_next                  ; a try is played even at 0:00
        lda clock
        ora clock+1
        bne start_next
        lda untimed                     ; an untimed down after a defensive foul (cleared
        bne start_next                  ; at the snap: one down only)
        jsr end_quarter
        bcc start_next
        rts                             ; game over, or half time
start_next:
        lda nx_kind
        cmp #NX_KICKOFF
        beq _kick
        ; scrimmage or try: play calling, the teams in their huddles
        jsr set_off_dir
        jsr sim_huddle_setup
        lda #GS_CALL
        sta gstate
        lda #0
        sta lock
        sta lock+1
        sta sel
        sta sel+1
        rts
_kick:  lda nx_team
        sta off_team
        jsr set_off_dir
        lda nx_yards
        jsr yards_to_los
        lda #<426
        sta spot_y
        lda #>426
        sta spot_y+1
        lda #$ff
        sta fd_x
        sta fd_x+1
        lda #0
        sta pat_mode
        jsr sim_setup_kickoff
        jsr apply_difficulty
        lda #GS_LINEUP
        sta gstate
        rts

; the quarter ran out: carry set when the game is over
end_quarter:
        lda quarter
        cmp #4
        bcs _late
        cmp #2
        beq _half
        ; switch ends: mirror the spot
        inc quarter
        jsr reset_clock
        lda dir0
        eor #1
        sta dir0
        sec
        lda #<1920
        sbc los_x
        sta los_x
        lda #>1920
        sbc los_x+1
        sta los_x+1
        lda fd_x+1
        cmp #$ff
        beq +
        sec
        lda #<1920
        sbc fd_x
        sta fd_x
        lda #>1920
        sbc fd_x+1
        sta fd_x+1
+       lda #<m_endq
        ldy #>m_endq
        jsr set_msg
        lda #BN_SWITCH
        jsr banner_show
        clc
        rts
_half:  inc quarter
        jsr reset_clock
        lda #3
        jsr set_timeouts
        lda dir0
        eor #1
        sta dir0
        lda kick_first
        eor #1
        sta nx_team
        lda #NX_KICKOFF
        sta nx_kind
        lda #35
        sta nx_yards
        lda #GS_HALF                    ; the HALF TIME! banner, then the stats, then the
        sta gstate                      ; kickoff (start_next)
        lda #0
        sta gtimer
        sta gtimer+1
        lda #<m_half
        ldy #>m_half
        jsr set_msg
        lda #160
        jsr crowd_bump
        lda #BN_HALF
        jsr banner_show
        sec
        rts
_late:  cmp #5
        bcs _over                       ; overtime ran out: a tie
        lda score
        cmp score+1
        bne _over
        ; tied: sudden-death overtime
        inc quarter
        jsr reset_clock
        lda #2
        jsr set_timeouts
        lda dir0
        eor #1
        sta dir0
        lda kick_first
        sta nx_team
        lda #NX_KICKOFF
        sta nx_kind
        lda #35
        sta nx_yards
        lda #BN_SWITCH
        jsr banner_show
        clc
        rts
_over:  jsr game_over
        sec
        rts

; half time: the banner stays up until fire (a demo goes on by itself), then the stats
gs_half:
        jsr sim_dead_tick
        lda #BANNER_FRAMES
        sta banner_t
        inc gtimer
        bne +
        inc gtimer+1
+       jsr hud_score
        jsr hud_msg
        lda gtimer+1
        bne +
        lda gtimer
        cmp #50
        bcc _out
+       lda p_new
        ora p_new+1
        and #JOY_FIRE
        bne _go
        lda nplayers
        bne _out
        lda gtimer
        cmp #200
        bcc _out
_go:    lda #0
        jmp stats_open
_out:   rts

game_over:
        lda #GS_OVER
        sta gstate
        lda #0
        sta gtimer
        sta gtimer+1
        lda #SFX_BUZZER
        jsr sfx_play
        lda #255
        jsr crowd_bump
        lda #<song_end
        ldx #>song_end
        jmp mus_play

;---------------------------------------------------------------------------------------
; play calling: each human picks with left / right and fire; the computer picks at once
gs_call:
        lda key_new                     ; F1: the playbook
        and #KEY_F1
        beq +
        jsr book_open
        bcc +
        rts
+       jsr sim_huddle
        lda #0
        rol a
        sta huddled                     ; 1: the huddles have formed
        ldx #1
_t:     lda team_ctrl,x
        bne _h
        lda lock,x
        bne _n
        stx gp3
        jsr cpu_call
        ldx gp3
        sta sel,x
        lda #1
        sta lock,x
        bra _n
_h:     lda lock,x
        bne _n
        stx gp3
        jsr menu_count                  ; A = choices
        sta gp3+1
        ldx gp3
        lda human_team_new,x
        and #JOY_RIGHT
        beq +
        inc sel,x
        lda sel,x
        cmp gp3+1
        bcc +
        lda #0
        sta sel,x
+       lda human_team_new,x
        and #JOY_LEFT
        beq +
        dec sel,x
        bpl +
        lda gp3+1
        dec a
        sta sel,x
+       lda human_team_new,x
        and #(JOY_LEFT | JOY_RIGHT)
        beq +
        lda #SFX_BLIP
        jsr sfx_play
        ldx gp3
+       lda human_team_new,x
        and #JOY_FIRE
        beq _n
        lda #1
        sta lock,x
_n:     dex
        bpl _t
        lda lock
        and lock+1
        and huddled                     ; both called and the huddles formed: line up
        beq _hud
        jmp do_setup
_hud:   jsr hud_score
        jmp hud_menus

;---------------------------------------------------------------------------------------
; the playbook: the chalkboard pages (tools/playbook_art.py). One player sees his own
; side's pages, two players the offense's and then the defense's. Fire, F1 or right
; turns the page, left turns back; after the last page, back to the play call.
; book_open: carry set if the pages opened (not in a demo)
book_open:
        lda nplayers
        bne +
        clc
        rts
+       ldy #0
        cmp #2
        beq _off                        ; two players: both sides
        ldx #0                          ; one player: his side
        lda team_ctrl
        bne +
        inx
+       cpx off_team
        bne _def
_off:   ldx #0
-       txa
        sta book_list,y
        iny
        inx
        cpx #BOOK_OFF_PAGES
        bne -
        lda nplayers
        cmp #2
        bne _set
_def:   lda #BOOK_OFF_PAGES
        sta book_list,y
        iny
_set:   sty book_n
        lda #0
        sta book_i
        lda cam_x
        sta book_cam
        lda cam_x+1
        sta book_cam+1
        lda #GS_BOOK
        sta gstate
        lda #SFX_BLIP
        jsr sfx_play
        jsr book_show
        sec
        rts

book_show:
        ldx book_i
        lda book_list,x
        jmp vid_load_book

gs_book:
        lda p_new
        ora p_new+1
        sta gp0
        and #JOY_LEFT
        beq _fwd
        lda book_i
        beq _hud
        dec book_i
        bra _turn
_fwd:   lda key_new
        and #KEY_F1
        bne _next
        lda gp0
        and #(JOY_FIRE | JOY_RIGHT)
        beq _hud
_next:  inc book_i
        lda book_i
        cmp book_n
        bcs _close
_turn:  lda #SFX_BLIP
        jsr sfx_play
        jsr book_show
_hud:   jsr hud_score
        ldy #1
        jsr hud_clear_row
        lda #4
        sta hud_ink
        ldx #1
        ldy #1
        jsr hud_at
        lda #<t_book
        ldy #>t_book
        jmp hud_puts
_close: lda book_cam                    ; back to the play call, as it was
        sta cam_x
        lda book_cam+1
        sta cam_x+1
        lda #GS_CALL
        sta gstate
        lda #SFX_BLIP
        jsr sfx_play
        jmp vid_load_field

; A = number of menu choices for team gp3
menu_count:
        lda gp3
        cmp off_team
        bne _d
        lda #OPLAYS + 1                 ; try: KICK + the plays
        ldy pat_mode
        bne +
        lda #OPLAYS + 2                 ; the plays, PUNT, FIELD GOAL
+       rts
_d:     lda #DCALLS
        rts

; the computer's call for team gp3 -> A
cpu_call:
        lda gp3
        cmp off_team
        beq _off
        ; defense
        .if DBG_DEF != $ff
        lda #DBG_DEF
        rts
        .endif
        jsr togo_yards
        cmp #8
        bcc _short
        lda #3
        jsr rand_below
        tax
        lda _long_d,x
        rts
_short: cmp #4
        bcs _mid
        lda #2
        jsr rand_below
        tax
        lda _short_d,x
        rts
_mid:   lda #4
        jmp rand_below
_long_d:  .byte 0, 2, 4
_short_d: .byte 1, 3
_off:   lda pat_mode
        beq +
        lda #0                          ; always kick the extra point
        rts
+       lda down
        cmp #4
        bne _norm
        jsr fg_yards
        cmp #53
        bcs _nofg
        lda #OP_FG
        rts
_nofg:  jsr togo_yards
        cmp #3
        bcs _punt
        jsr past_mid
        bcc _punt
        bra _norm
_punt:  lda #OP_PUNT
        rts
_norm:  .if DBG_PLAY != $ff
        lda #DBG_PLAY
        rts
        .endif
        jsr togo_yards
        cmp #8
        bcc +
        lda #OPLAYS - RUN_PLAYS         ; long: a pass
        jsr rand_below
        clc
        adc #RUN_PLAYS
        rts
+       cmp #4
        bcs +
        lda #RUN_PLAYS                  ; short: a run
        jmp rand_below
+       lda #OPLAYS
        jmp rand_below

; yards to go -> A
togo_yards:
        sec
        lda fd_x
        sbc los_x
        sta gp0
        lda fd_x+1
        sbc los_x+1
        sta gp0+1
        bpl +
        sec
        lda #0
        sbc gp0
        sta gp0
        lda #0
        sbc gp0+1
        sta gp0+1
+       ldx #4
-       lsr gp0+1
        ror gp0
        dex
        bne -
        lda gp0
        bne +
        lda #1
+       rts

; carry set when the offense is past midfield
past_mid:
        lda off_dir
        bne _l
        lda los_x+1
        cmp #>960
        bne +
        lda los_x
        cmp #<960
+       rts
_l:     lda #>960
        cmp los_x+1
        bne +
        lda #<960
        cmp los_x
+       rts

; both calls made: set up the formation
do_setup:
        ldx off_team
        lda sel,x
        ldy pat_mode
        beq _norm
        cmp #0
        bne _two
        lda #85                         ; extra point from the 15
        jsr yards_to_los
        lda #OP_XP
        sta off_play
        jsr spot_mid
        jsr sim_setup_fg
        bra _done
_two:   dec a
        sta off_play
        lda #98
        jsr yards_to_los
        jsr spot_mid
        jsr first_down
        bra _scr
_norm:  sta off_play
        cmp #OP_PUNT
        bne +
        jsr sim_setup_punt
        bra _done
+       cmp #OP_FG
        bne _scr
        jsr sim_setup_fg
        bra _done
_scr:   ldx off_team
        txa
        eor #1
        tax
        lda sel,x
        sta def_call
        jsr sim_setup_scrimmage
_done:  jsr apply_difficulty
        lda #GS_LINEUP
        sta gstate
        rts

spot_mid:
        lda #<426
        sta spot_y
        lda #>426
        sta spot_y+1
        rts

;---------------------------------------------------------------------------------------
gs_lineup:
        jsr sim_lineup
        bcc +
        lda #GS_PRESNAP
        sta gstate
        lda #0
        sta gtimer
        sta dg_t
        sta dg_t+1
        lda #$ff                        ; a defending person starts on the middle linebacker
        sta pre_pick
        sta pre_pick+1
        jsr meter_start
+       jsr hud_score
        jmp hud_play_name

; set: a human hikes with fire, or kicks with the meter; the computer after a moment
gs_presnap:
        inc gtimer
        jsr sim_motion                  ; (a man in motion)
        jsr sim_presnap_human           ; (people move their men; a false start / offside)
        bcc +
        rts
+       ldx off_team
        lda team_ctrl,x
        beq _cpu
        lda play_kind
        beq _hike
        jsr meter_tick
        bcs _hk
        jmp _hud
_hike:  jsr pen_delay_tick              ; (too slow: delay of game)
        bcc +
        rts
+       ldx off_team
        lda human_team_new,x
        and #JOY_FIRE
        bne _hk
        jmp _hud
_hk:    lda #1
        sta kick_human
        bra _snap
_cpu:   txa                             ; X = off_team: is the defense a person's?
        eor #1
        tay
        lda #40                         ; (2 s against a person's defense: time to pick
        ldx team_ctrl,y                 ; and move his man)
        beq _cwait
        lda #100
_cwait: cmp gtimer                      ; gtimer < the wait: not yet
        beq _cgo
        bcs _cnot
_cgo:   jsr motion_ready                ; (snap as the man in motion gets across)
        bcs _csnap
_cnot:  jmp _hud
_csnap: lda #0
        sta kick_human
        jsr cpu_onside
_snap:  jsr pen_snap                    ; (a foul before the snap stops it)
        bcc +
        rts
+       lda #0                          ; the untimed down (if any) is being played
        sta untimed
        jsr sim_snap
        inc plays_run
        bne +
        inc plays_run+1
+
        lda #GS_LIVE
        sta gstate
        lda #0
        sta gtimer
_hud:   jsr hud_score
        ldx off_team
        lda team_ctrl,x
        beq +
        lda play_kind
        beq +
        jmp hud_meter
+       ldy #1
        jsr hud_clear_row
        ldx off_team
        lda team_ctrl,x
        beq +
        lda frame_count
        and #$10
        beq +
        lda #7
        sta hud_ink
        ldx #2
        ldy #1
        jsr hud_at
        lda #<t_hike
        ldy #>t_hike
        lda play_kind
        cmp #PK_KICKOFF
        bne _h
        lda #<t_kick
        ldy #>t_kick
        bra _p
_h:     lda #<t_hike
_p:     jsr hud_puts
+       jmp hud_play_name2

; the computer tries an onside kick when behind by 16 or less in the last 3 minutes
cpu_onside:
        lda #0
        sta kick_onside
        lda play_kind
        cmp #PK_KICKOFF
        bne _no
        .if DBG_ONSIDE
        jmp _yes
        .endif
        lda quarter
        cmp #4
        bne _no
        lda clock+1
        bne _no
        lda clock
        cmp #181
        bcs _no
        ldx off_team
        txa
        eor #1
        tay
        sec
        lda score,y
        sbc score,x
        bcc _no                         ; (ahead)
        beq _no                         ; (tied)
        cmp #17
        bcs _no
_yes:   lda #1
        sta kick_onside
_no:    rts

gs_live:
        jsr sim_tick
        jsr live_clock_tick
        jsr pen_live_tick
        lda play_result
        beq +
        jsr play_over
+       jmp hud_score

gs_dead:
        jsr sim_dead_tick
        inc gtimer
        lda gtimer
        cmp #110
        bcc +
        lda gstate
        cmp #GS_DEAD
        bne +
        lda flag_on                     ; a flag: the referee first
        beq _np
        jsr pen_ref_start
        bra +
_np:    jsr next_play
+       jsr hud_score
        jmp hud_msg

gs_over:
        inc gtimer
        bne +
        inc gtimer+1
+
        jsr hud_final
        lda gtimer                      ; the buzzer over the field, then (fire, or after
        cmp #50                         ; 4 seconds) the final score
        bcc _out
        lda p_new
        ora p_new+1
        and #JOY_FIRE
        bne _t
        lda gtimer
        cmp #200
        bcc _out
_t:     jmp final_open
_out:   rts

; players slow down after the whistle
sim_dead_tick:
        ldx #0
-       stx sim_i
        lda p_spd,x
        lsr a
        lsr a
        sta st_spd
        lda #4
        sta st_acc
        jsr ai_idle
        ldx sim_i
        jsr integrate
        jsr anim_player
        ldx sim_i
        inx
        cpx #NP
        bne -
        rts

;---------------------------------------------------------------------------------------
; the play ended: the rules
play_over:
        lda #GS_DEAD
        sta gstate
        lda #0
        sta gtimer
        lda #WH_PLAY
        jsr whistle
        lda pat_mode                    ; a try after a touchdown takes no time
        beq +
        lda #0
        sta runoff
        bra ++
+       jsr run_clock
+       lda #NX_SCRIM
        sta nx_kind
        lda flag_on                     ; a flag: taken (the play doesn't count) or not
        beq _play
        jsr pen_decide
        bcc +
        jsr pen_enforce
        lda #<m_flag
        ldy #>m_flag
        jmp set_msg
+       jsr pen_declined
_play:  lda off_team
        sta po_team
        jsr stats_play
        lda play_result
        asl a
        tax
        jsr _disp
        ; the clock stops on a change of possession or a score (a safety)
        lda nx_kind
        cmp #NX_SCRIM
        bne +
        lda off_team
        cmp po_team
        beq ++
+       lda #0
        sta runoff
+
        ; a fumble on the play: say who ended up with it
        lda fumbled
        beq _out
        lda play_result
        cmp #PR_TACKLE
        beq +
        cmp #PR_OOB
        bne _out
+       lda msg+1
        cmp #>m_safety
        bne +
        lda msg
        cmp #<m_safety
        beq _out
+       lda res_team
        cmp fumble_team
        beq +
        lda #<m_fumlost
        ldy #>m_fumlost
        jmp set_msg
+       lda #<m_fumrec
        ldy #>m_fumrec
        jmp set_msg
_out:   rts
_disp:  jmp (pr_tab,x)
pr_tab: .word pr_tackle, pr_tackle, pr_tackle, pr_incomplete, pr_td, pr_tackle
        .word pr_touchback, pr_fg_good, pr_fg_miss

; game clock at the whistle: whatever of the play's time live_clock_tick hasn't taken off
; yet (normally none), the two-minute warning, and 15 s between plays while the clock runs
run_clock:
        lda play_frame
        sta tmp4
        lda play_frame+1
        sta tmp4+1
        lda #50
        sta tmp5
        lda #0
        sta tmp5+1
        jsr div16
        sec
        lda tmp6
        sbc lc_secs
        sta gp0
        lda tmp6+1
        sbc lc_secs+1
        bcs +
        lda #0                          ; (taken already)
        sta gp0
+       beq +
        lda #255                        ; (more than 255 s: as much as it can)
        sta gp0
+       lda #0                          ; after a tackle in bounds the clock keeps
        sta runoff                      ; running between plays
        lda play_result
        cmp #PR_TACKLE
        bne +
        lda #15
        sta runoff
        lda #RUNOFF_FRAMES
        sta runoff_t
+       lda #1                          ; (the stats give a kick's time to the receivers)
        sta st_inplay
        jsr clock_sub_ref               ; (clk_ref: the clock at the snap)
        lda #0
        sta st_inplay
        rts

pr_td:
        lda #255
        jsr crowd_bump
        lda #SFX_CHEER
        jsr sfx_play
        lda #<song_td
        ldx #>song_td
        jsr mus_play
        ldx res_team
        lda pat_mode
        beq _six
        lda #2                          ; a two-point try
        jsr add_score
        lda #<m_two
        ldy #>m_two
        jsr set_msg
        jmp kick_after_try
_six:   lda #6
        jsr add_score
        lda #<m_td
        ldy #>m_td
        jsr set_msg
        lda #BN_TD
        jsr banner_show
        jsr sudden_death
        bcs +
        lda res_team                    ; the try
        sta off_team
        lda #1
        sta pat_mode
        lda #NX_PAT
        sta nx_kind
+       rts

pr_fg_good:
        lda #130
        jsr crowd_bump
        ldx off_team
        lda pat_mode
        beq _three
        lda #1
        jsr add_score
        lda #<m_good
        ldy #>m_good
        jsr set_msg
        jmp kick_after_try
_three: lda #210
        jsr crowd_bump
        lda #BN_FG
        jsr banner_show
        ldx off_team
        lda #3
        jsr add_score
        lda #<m_good
        ldy #>m_good
        jsr set_msg
        lda #SFX_CHEER
        jsr sfx_play
        jsr sudden_death
        bcs +
        jmp kick_after_score
+       rts

pr_fg_miss:
        lda #<m_nogood
        ldy #>m_nogood
        jsr set_msg
        lda pat_mode
        beq +
        jmp kick_after_try
+       ; the other team takes over at the spot
        lda off_team
        eor #1
        sta off_team
        jsr set_off_dir
        jsr clamp_los
        jmp first_down

pr_incomplete:
        lda pat_mode
        beq +
        lda #<m_inc
        ldy #>m_inc
        jsr set_msg
        jmp kick_after_try
+       lda #<m_inc
        ldy #>m_inc
        jsr set_msg
        jmp next_down

pr_touchback:
        lda #<m_tb
        ldy #>m_tb
        jsr set_msg
        lda res_team
        sta off_team
        jsr set_off_dir
        lda #35                         ; kickoff touchback: the 35
        ldx play_kind
        cpx #PK_KICKOFF
        beq +
        lda #20
+       jsr yards_to_los
        lda #<426
        sta spot_y
        lda #>426
        sta spot_y+1
        jmp first_down

pr_tackle:
        lda pat_mode
        beq +
        lda #<m_nogood
        ldy #>m_nogood
        jsr set_msg
        jmp kick_after_try
+       ; in his own end zone?
        jsr res_in_own_ez
        bcc _field
        lda res_change                  ; his own team's ball, or he took it over outside
        beq _safety                     ; the end zone and brought it back in: a safety
        lda res_ez_gain
        beq _safety
        lda #<m_tb                      ; (taken over in the end zone: touchback)
        ldy #>m_tb
        jsr set_msg
        lda res_team
        sta off_team
        jsr set_off_dir
        lda #20
        jsr yards_to_los
        jsr spot_mid
        jmp first_down
_safety:
        lda #230
        jsr crowd_bump
        lda #BN_SAFETY
        jsr banner_show
        lda res_team
        eor #1
        tax
        lda #2
        jsr add_score
        lda #<m_safety
        ldy #>m_safety
        jsr set_msg
        jsr sudden_death
        bcs +
        lda res_team                    ; free kick from the 20
        sta nx_team
        lda #NX_KICKOFF
        sta nx_kind
        lda #20
        sta nx_yards
+       rts
_field: lda play_kind                   ; a gain of 20 yards or more brings the crowd up
        bne +
        lda res_change
        bne +
        sec
        lda res_x
        sbc los_x
        sta gp0
        lda res_x+1
        sbc los_x+1
        sta gp0+1
        jsr gain_gp0
        cmp #20
        bcc +
        lda #180
        jsr crowd_bump
+       lda res_x
        sta los_x
        lda res_x+1
        sta los_x+1
        jsr clamp_los
        jsr spot_from_res
        lda res_change
        beq _same
        lda play_kind
        cmp #PK_SCRIM
        beq +
        lda #<m_ret                     ; a kick return
        ldy #>m_ret
        bra ++
+       lda #200
        jsr crowd_bump
        ldx #BN_INT
        lda intercepted
        bne _bn
        ldx #BN_FUMBLE                  ; (a lost fumble)
        lda fumbled
        beq +
_bn:    txa
        jsr banner_show
+       lda #<m_change
        ldy #>m_change
+       jsr set_msg
        lda res_team
        sta off_team
        jsr set_off_dir
        jmp first_down
_same:  lda play_kind                   ; the kicking team has its kickoff back
        cmp #PK_KICKOFF
        bne +
        lda #<m_onside
        ldy #>m_onside
        jsr set_msg
        jmp first_down
+       lda play_result
        cmp #PR_OOB
        bne +
        lda #<m_oob
        ldy #>m_oob
        jsr set_msg
        bra _gain
+       lda #<m_tackle
        ldy #>m_tackle
        jsr set_msg
_gain:  lda res_lost                     ; the defense had the ball and lost it again: the
        bne _fd                         ; series is over, a first down for the offense
        ; reached the first-down marker?
        lda off_dir
        bne _l
        lda los_x+1
        cmp fd_x+1
        bcc next_down
        bne _fd
        lda los_x
        cmp fd_x
        bcc next_down
        bra _fd
_l:     lda fd_x+1
        cmp los_x+1
        bcc next_down
        bne _fd
        lda fd_x
        cmp los_x
        bcc next_down
_fd:    jsr stats_fd
        lda #110
        jsr crowd_bump
        lda #<m_first
        ldy #>m_first
        jsr set_msg
        jmp first_down

next_down:
        inc down
        lda down
        cmp #5
        bcc +
        lda #<m_downs                   ; turnover on downs
        ldy #>m_downs
        jsr set_msg
        lda off_team
        eor #1
        sta off_team
        jsr set_off_dir
        jmp first_down
+       rts

; after a try (or a score in a try): the scoring team kicks off
kick_after_try:
        lda #0
        sta pat_mode
kick_after_score:
        lda off_team
        sta nx_team
        lda #NX_KICKOFF
        sta nx_kind
        lda #35
        sta nx_yards
        rts

; overtime: any score ends the game (carry set)
sudden_death:
        lda quarter
        cmp #5
        bcc +
        lda #0
        sta pat_mode
        jsr game_over
        sec
        rts
+       clc
        rts

; score[x] += A
add_score:
        clc
        adc score,x
        sta score,x
        rts

; carry set when res_x is in res_team's own end zone
res_in_own_ez:
        lda res_x
        sta gp1
        lda res_x+1
        sta gp1+1
        lda res_team
; carry set when x gp1 is in team A's own end zone
x_in_own_ez:
        jsr team_dir
        bne _r
        lda gp1+1                       ; attacking right: own end zone x < 160
        bmi _yes
        bne _no
        lda gp1
        cmp #GOAL_L
        bcc _yes
_no:    clc
        rts
_r:     lda gp1+1
        cmp #>GOAL_R
        bcc _no
        bne _yes
        lda gp1
        cmp #<GOAL_R
        bcc _no
_yes:   sec
        rts

; keep los_x a yard inside the goal lines
clamp_los:
        lda los_x+1
        bmi _lo
        bne +
        lda los_x
        cmp #GOAL_L + 16
        bcc _lo
+       lda los_x+1
        cmp #>(GOAL_R - 16)
        bcc _ok
        bne _hi
        lda los_x
        cmp #<(GOAL_R - 16)
        bcc _ok
_hi:    lda #<(GOAL_R - 16)
        sta los_x
        lda #>(GOAL_R - 16)
        sta los_x+1
_ok:    rts
_lo:    lda #GOAL_L + 16
        sta los_x
        lda #0
        sta los_x+1
        rts

; spot_y = res_y kept between the hash marks
spot_from_res:
        lda res_y
        sta spot_y
        lda res_y+1
        sta spot_y+1
        bmi _lo
        cmp #>SPOT_MIN_Y
        bcc _lo
        bne +
        lda spot_y
        cmp #<SPOT_MIN_Y
        bcc _lo
+       lda spot_y+1
        cmp #>SPOT_MAX_Y
        bcc _ok
        bne _hi
        lda spot_y
        cmp #<SPOT_MAX_Y
        bcc _ok
_hi:    lda #<SPOT_MAX_Y
        sta spot_y
        lda #>SPOT_MAX_Y
        sta spot_y+1
_ok:    rts
_lo:    lda #<SPOT_MIN_Y
        sta spot_y
        lda #>SPOT_MIN_Y
        sta spot_y+1
        rts

set_msg:
        sta msg
        sty msg+1
        rts

;---------------------------------------------------------------------------------------
; camera: follow the ball, a little ahead of the play
cam_update:
        lda gstate
        cmp #GS_PENALTY
        bne _ball
        lda ref_phase                   ; follow the referee out, then keep still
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
        jmp _proj
_ball:  lda ball_x
        sta pj_x
        lda ball_x+1
        sta pj_x+1
        lda ball_y
        sta pj_y
        lda ball_y+1
        sta pj_y+1
        lda gstate
        cmp #GS_LIVE
        beq +
        cmp #GS_DEAD
        beq +
        lda los_x                       ; before the snap: the line of scrimmage
        sta pj_x
        lda los_x+1
        sta pj_x+1
+
_proj:  jsr proj
        sec
        lda pj_px
        sbc #<320
        sta cam_tx
        lda pj_px+1
        sbc #>320
        sta cam_tx+1
        ; cam += (target - cam) / 8
        sec
        lda cam_tx
        sbc cam_x
        sta gp0
        lda cam_tx+1
        sbc cam_x+1
        sta gp0+1
        ldx #3
-       lda gp0+1
        cmp #$80
        ror gp0+1
        ror gp0
        dex
        bne -
        lda gp0                         ; (move at least a pixel when off target)
        ora gp0+1
        bne +
        lda cam_tx
        cmp cam_x
        beq _c
        lda #1
        sta gp0
        lda cam_tx+1
        cmp cam_x+1
        bcs +
        lda #$ff
        sta gp0
        sta gp0+1
+       clc
        lda cam_x
        adc gp0
        sta cam_x
        lda cam_x+1
        adc gp0+1
        sta cam_x+1
_c:     jmp clamp_cam

;---------------------------------------------------------------------------------------
; scoreboard (HUD row 0)
hud_score:
        ldy #0
        jsr hud_clear_row
        ldx #0
_tm:    stx gp3
        lda hs_col,x                    ; name (up to 10), score, timeouts
        tax
        ldy #0
        jsr hud_at
        lda gp3
        clc
        adc #9
        sta hud_ink
        ldx gp3
        jsr team_name_ptr
        jsr hud_puts
        lda #1
        sta hud_ink
        ldx gp3
        lda hs_col,x
        clc
        adc #11
        tax
        ldy #0
        jsr hud_at
        ldx gp3
        lda score,x
        jsr hud_num
        lda #4
        sta hud_ink
        ldx gp3
        lda hs_col,x
        clc
        adc #14
        tax
        ldy #0
        jsr hud_at
        ldx gp3
        lda timeouts,x
        beq +
        tax
        lda #'o'
        jsr hud_fill
+       ldx gp3
        inx
        cpx #2
        bne _tm
        ; possession marker
        ldx off_team
        lda hs_col,x
        dec a
        tax
        ldy #0
        jsr hud_at
        lda #4
        sta hud_ink
        lda #'*'
        jsr hud_putc
        ; quarter and clock
        lda #1
        sta hud_ink
        ldx #38
        ldy #0
        jsr hud_at
        lda gstate                      ; half time (the clock is already the 3rd quarter's)
        cmp #GS_HALF
        beq _half
        cmp #GS_STATS
        bne _q
        lda st_final
        bne _q
_half:  lda #<t_halft
        ldy #>t_halft
        jmp hud_puts
_q:     lda quarter
        cmp #5
        bcc +
        lda #<t_ot
        ldy #>t_ot
        jsr hud_puts
        bra _clk
+       clc
        adc #'0'
        jsr hud_putc
        ldx quarter
        lda t_ord_lo-1,x
        ldy t_ord_hi-1,x
        jsr hud_puts
        lda #<t_q
        ldy #>t_q
        jsr hud_puts
_clk:   ldx #47
        ldy #0
        jsr hud_at
        lda clock                       ; minutes : seconds
        sta tmp4
        lda clock+1
        sta tmp4+1
        lda #60
        sta tmp5
        lda #0
        sta tmp5+1
        jsr div16
        lda tmp6
        sta gp2
        lda MULTOUT                     ; (the inputs again: minutes * 60)
        lda tmp6
        sta MULTINA
        lda #60
        sta MULTINB
        lda #0
        sta MULTINA+1
        sta MULTINB+1
        sec
        lda clock
        sbc MULTOUT
        sta gp2+1
        lda gp2
        jsr hud_num
        lda #':'
        jsr hud_putc
        lda gp2+1
        jsr hud_dec2
        ; down and distance
        lda play_kind
        bne _out
        lda gstate
        cmp #GS_CALL
        beq +
        cmp #GS_LINEUP
        beq +
        cmp #GS_PRESNAP
        bne _out
+       lda pat_mode
        bne _try
        lda #7
        sta hud_ink
        ldx #54
        ldy #0
        jsr hud_at
        lda down
        clc
        adc #'0'
        jsr hud_putc
        ldx down
        lda t_ord_lo-1,x
        ldy t_ord_hi-1,x
        jsr hud_puts
        lda #<t_and
        ldy #>t_and
        jsr hud_puts
        jsr goal_to_go
        bcc +
        lda #<t_goal
        ldy #>t_goal
        jsr hud_puts
        bra _ball
+       jsr togo_yards
        jsr hud_num
_ball:  lda #1
        sta hud_ink
        ldx #66
        ldy #0
        jsr hud_at
        lda #<t_on
        ldy #>t_on
        jsr hud_puts
        jmp hud_ball_on
_try:   lda #7
        sta hud_ink
        ldx #54
        ldy #0
        jsr hud_at
        lda #<t_try
        ldy #>t_try
        jsr hud_puts
_out:   rts

; carry set when the first-down marker is the goal line
goal_to_go:
        lda fd_x
        cmp #<GOAL_R
        bne +
        lda fd_x+1
        cmp #>GOAL_R
        beq _y
+       lda fd_x
        cmp #GOAL_L
        bne _n
        lda fd_x+1
        bne _n
_y:     sec
        rts
_n:     clc
        rts

; "THU 35" / "50" for los_x
hs_col:         .byte 1, 20

hud_ball_on:
        sec
        lda los_x
        sbc #<GOAL_L
        sta tmp4
        lda los_x+1
        sbc #>GOAL_L
        sta tmp4+1
        lda #16
        sta tmp5
        lda #0
        sta tmp5+1
        jsr div16
        lda tmp6                        ; yards from the left goal line
        cmp #50
        beq _fifty
        ldx #0                          ; whose half: the team defending the left goal
        bcc +
        eor #$ff                        ; 100 - yards
        sec
        adc #100
        ldx #1
+       sta gp2
        txa                             ; team with its own goal on that side:
        eor dir0                        ; left side = team attacking right
        tax
        jsr team_abbr_ptr
        jsr hud_puts
        lda #' '
        jsr hud_putc
        lda gp2
        jmp hud_num
_fifty: lda #50
        jmp hud_num

; HUD row 1: the menus
hud_menus:
        ldy #1
        jsr hud_clear_row
        ldx #0
_t:     stx gp3
        lda team_ctrl,x
        beq _n
        lda #1
        sta hud_ink
        txa
        beq +
        lda #41
+       tax
        ldy #1
        jsr hud_at
        ldx gp3
        lda team_ctrl,x
        clc
        adc #'0'
        pha
        lda #'P'
        jsr hud_putc
        pla
        jsr hud_putc
        ldx gp3
        lda #<t_off
        ldy #>t_off
        cpx off_team
        beq +
        lda #<t_def
        ldy #>t_def
+       jsr hud_puts
        ldx gp3
        lda lock,x
        beq +
        lda #11
        sta hud_ink
        lda #<t_ready
        ldy #>t_ready
        jsr hud_puts
        bra _n
+       lda #4
        sta hud_ink
        lda #'<'
        jsr hud_putc
        lda #' '
        jsr hud_putc
        ldx gp3
        jsr choice_name
        jsr hud_puts
        lda #' '
        jsr hud_putc
        lda #'>'
        jsr hud_putc
_n:     ldx gp3
        inx
        cpx #2
        bne _t
        ; the playbook hint, where the menus leave room
        lda nplayers
        beq _nob
        lda #8
        sta hud_ink
        lda nplayers
        cmp #2
        bne _one
        ldx #73                         ; two players: in the corner
        ldy #1
        jsr hud_at
        lda #<t_bookhint2
        ldy #>t_bookhint2
        jmp hud_puts
_one:   ldx #66                         ; one player: in the computer's half
        lda team_ctrl
        bne +
        ldx #26
+       ldy #1
        jsr hud_at
        lda #<t_bookhint
        ldy #>t_bookhint
        jmp hud_puts
_nob:   rts

; name of team x's current choice -> A/Y
choice_name:
        lda sel,x
        cpx off_team
        bne _d
        ldy pat_mode
        beq _o
        cmp #0
        bne +
        lda #OP_XP
        bra _o
+       dec a
_o:     tax
        lda off_names_lo,x
        ldy off_names_hi,x
        rts
_d:     tax
        lda def_names_lo,x
        ldy def_names_hi,x
        rts

; HUD row 1: the play being run
hud_play_name:
        ldy #1
        jsr hud_clear_row
hud_play_name2:
        lda #1
        sta hud_ink
        ldx #50
        ldy #1
        jsr hud_at
        lda play_kind
        cmp #PK_KICKOFF
        bne +
        lda #<t_kickoff
        ldy #>t_kickoff
        jmp hud_puts
+       lda off_play
        tax
        lda off_names_lo,x
        ldy off_names_hi,x
        jmp hud_puts

hud_msg:
        ldy #1
        jsr hud_clear_row
        lda msg+1
        beq +
        lda #4
        sta hud_ink
        ldx #2
        ldy #1
        jsr hud_at
        lda msg
        ldy msg+1
        jsr hud_puts
+       rts

hud_final:
        jsr hud_score
        ldy #1
        jsr hud_clear_row
        lda #4
        sta hud_ink
        ldx #2
        ldy #1
        jsr hud_at
        lda #<t_final
        ldy #>t_final
        jsr hud_puts
        lda score
        cmp score+1
        beq _tie
        ldx #0
        bcs +
        ldx #1
+       jsr team_name_ptr
        jsr hud_puts
        lda #<t_win
        ldy #>t_win
        jmp hud_puts
_tie:   lda #<t_tie
        ldy #>t_tie
        jmp hud_puts

; A = 0..255 as a number without leading zeros
hud_num:
        cmp #10
        bcc _one
        cmp #100
        bcc _two
        ldx #0
-       cmp #100
        bcc +
        sbc #100
        inx
        bra -
+       pha
        txa
        clc
        adc #'0'
        jsr hud_putc
        pla
        jmp hud_dec2
_two:   jmp hud_dec2
_one:   clc
        adc #'0'
        jmp hud_putc

; A = 0..99 as two digits
hud_dec2:
        ldx #0
-       cmp #10
        bcc +
        sbc #10
        inx
        bra -
+       pha
        txa
        clc
        adc #'0'
        jsr hud_putc
        pla
        clc
        adc #'0'
        jmp hud_putc

;---------------------------------------------------------------------------------------
t_ord_lo:       .byte <t_st, <t_nd, <t_rd, <t_th
t_ord_hi:       .byte >t_st, >t_nd, >t_rd, >t_th
t_st:           .null "ST"
t_nd:           .null "ND"
t_rd:           .null "RD"
t_th:           .null "TH"
t_q:            .null " QTR"
t_ot:           .null "OVERTIME"
t_halft:        .null "HALF TIME"
t_and:          .null " & "
t_goal:         .null "GOAL"
t_on:           .null "BALL ON "
t_try:          .null "TRY FOR POINTS"
t_off:          .null " OFFENSE: "
t_def:          .null " DEFENSE: "
t_ready:        .null "READY"
t_book:         .null "PLAYBOOK      FIRE, F1 OR RIGHT: NEXT PAGE      LEFT: PAGE BACK"
t_bookhint:     .null "F1: PLAYBOOK"
t_bookhint2:    .null "F1 BOOK"
t_hike:         .null "FIRE TO HIKE"
t_kick:         .null "FIRE TO KICK OFF"
t_kickoff:      .null "KICKOFF"
t_final:        .null "FINAL - "
t_win:          .null " WIN!   PRESS FIRE"
t_tie:          .null "A TIE!   PRESS FIRE"
m_td:           .null "TOUCHDOWN!"
m_two:          .null "TWO-POINT CONVERSION IS GOOD!"
m_good:         .null "THE KICK IS GOOD!"
m_nogood:       .null "NO GOOD"
m_inc:          .null "INCOMPLETE"
m_tb:           .null "TOUCHBACK"
m_safety:       .null "SAFETY!"
m_change:       .null "TURNOVER!"
m_ret:          .null "RETURN"
m_oob:          .null "OUT OF BOUNDS"
m_tackle:       .null "TACKLED"
m_first:        .null "FIRST DOWN!"
m_downs:        .null "TURNOVER ON DOWNS"
m_endq:         .null "END OF THE QUARTER"
m_half:         .null "FIRE: THE FIRST HALF'S STATS"
m_tmw:          .null "TWO-MINUTE WARNING"
m_fumlost:      .null "FUMBLE - TURNOVER!"
m_fumrec:       .null "FUMBLE - RECOVERED"
m_onside:       .null "THE KICKING TEAM RECOVERS!"
m_to:           .null "TIMEOUT "
t_power:        .null "POWER "
t_aim:          .null "AIM "
t_onside:       .null "HOLD DOWN + FIRE: ONSIDE KICK"

;=======================================================================================
; playbook.asm - formations, routes, offensive plays and defensive calls (data).
;
; Distances are in world units (1/16 yard) unless noted. "back" = behind the line of
; scrimmage (toward the offense's own goal), "depth" = in front of it (the defense's
; side), dy = across the field, screen-down positive (toward the near sideline).
; Waypoints are signed bytes in half yards (8 units): forward, dy; $80 ends a list,
; and the byte after it says what happens next: 0 keep running that way, 1 stop there.
;
; Offense slots: 0 QB, 1 RB, 2 C, 3 LG, 4 RG, 5 LT, 6 RT, 7 TE, 8 WR1 (far side),
;                9 WR2 (near side), 10 WR3 (slot, far side)
; Defense slots: 0-3 DL, 4-6 LB, 7 CB (far), 8 CB (near), 9 FS, 10 SS
;=======================================================================================

; --- offensive formations (scrimmage plays): back and dy of each slot ---
; PRO: TE on the near side, WR1 wide far, WR2 wide near, WR3 in the far slot.
; I-FORM: WR3 is a fullback, lined up between the QB and the RB.
; TRIPS: TE, WR3 (slot) and WR2 all on the near side.
; SPREAD: shotgun; the RB beside the QB, the TE flexed out in the far slot, WR3 near slot.
FM_PRO          = 0
FM_I            = 1
FM_TRIPS        = 2
FM_SPREAD       = 3
FORMATIONS      = 4
form_back:
        .byte 14, 96, 6, 8, 8, 10, 10, 12, 8, 20, 20       ; PRO
        .byte 14, 96, 6, 8, 8, 10, 10, 12, 8, 20, 56       ; I-FORM
        .byte 14, 96, 6, 8, 8, 10, 10, 12, 8, 20, 20       ; TRIPS
        .byte 14, 82, 6, 8, 8, 10, 10, 20, 8, 8, 20        ; SPREAD
FD_PRO          = [0, 0, 0, -26, 26, -52, 52, 80, -270, 250, -150]
FD_I            = [0, 0, 0, -26, 26, -52, 52, 80, -270, 250, 0]
FD_TRIPS        = [0, 0, 0, -26, 26, -52, 52, 80, -270, 270, 160]
FD_SPREAD       = [0, 36, 0, -26, 26, -52, 52, -170, -280, 280, 150]
form_dy_lo:     .byte <FD_PRO, <FD_I, <FD_TRIPS, <FD_SPREAD
form_dy_hi:     .byte >FD_PRO, >FD_I, >FD_TRIPS, >FD_SPREAD
off_speed:      .byte 140, 170, 112, 112, 112, 110, 110, 146, 178, 178, 174
SHOTGUN_BACK    = 80
MOTION_SPEED    = 150                   ; the man in motion

; --- defensive formation ---
def_depth:      .byte 14, 12, 12, 14, 70, 76, 70, 96, 96, 210, 150
def_dy_lo:      .byte <[-66, -20, 20, 66, -70, 0, 70, -270, 250, -60, 60]
def_dy_hi:      .byte >[-66, -20, 20, 66, -70, 0, 70, -270, 250, -60, 60]
def_speed:      .byte 136, 130, 130, 136, 152, 152, 152, 176, 176, 168, 168

; --- kickoff: kicking team (back = behind the kick spot) and receiving team (depth =
;     in front of the kick spot, i.e. toward the receivers' goal) ---
ko_k_back:      .byte 80, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16
ko_k_dy_lo:     .byte <[0, -380, -300, -220, -140, -60, 60, 140, 220, 300, 380]
ko_k_dy_hi:     .byte >[0, -380, -300, -220, -140, -60, 60, 140, 220, 300, 380]
ko_r_depth:     .word 160, 1040, 400, 400, 400, 400, 400, 640, 640, 640, 640
ko_r_dy_lo:     .byte <[0, 0, -260, -130, 0, 130, 260, -300, -100, 100, 300]
ko_r_dy_hi:     .byte >[0, 0, -260, -130, 0, 130, 260, -300, -100, 100, 300]
KO_RETURNER     = 1                     ; receiving slot that fields the kick

; --- punt formation: offense (back) and defense (depth) ---
pu_o_back:      .byte 240, 80, 6, 8, 8, 10, 10, 12, 8, 8, 12
pu_o_dy_lo:     .byte <[0, 0, 0, -26, 26, -52, 52, 80, -330, 330, -80]
pu_o_dy_hi:     .byte >[0, 0, 0, -26, 26, -52, 52, 80, -330, 330, -80]
pu_d_depth:     .word 14, 12, 12, 14, 40, 60, 40, 120, 120, 640, 200
pu_d_dy_lo:     .byte <[-66, -20, 20, 66, -90, 0, 90, -300, 300, 0, 0]
pu_d_dy_hi:     .byte >[-66, -20, 20, 66, -90, 0, 90, -300, 300, 0, 0]
PUNT_RETURNER   = 9

; --- field goal / extra point: holder slot 1, kicker slot 0 ---
fg_o_back:      .byte 150, 112, 6, 8, 8, 10, 10, 12, 12, 12, 30
fg_o_dy_lo:     .byte <[-30, 0, 0, -26, 26, -52, 52, 78, -78, 104, -104]
fg_o_dy_hi:     .byte >[-30, 0, 0, -26, 26, -52, 52, 78, -78, 104, -104]

; --- offensive plays ---
; type: 0 hand-off, 1 pass, 2 pitch; drop: QB drop (units, from his set spot);
; path: run path for the RB (hand-off / pitch); then assignments of RB, TE, WR1, WR2,
; WR3: A_BLOCK, A_CARRY or A_ROUTE + route; shotgun: 1 = QB starts SHOTGUN_BACK deep;
; formation (FM_*); motion: the slot who goes in motion before the snap (0: nobody) and
; how far across he jogs (signed half yards, + toward the near sideline). He runs his
; assignment from wherever he is at the snap.
A_BLOCK         = 0
A_CARRY         = 1
A_QB            = 2
A_KICK          = 3                     ; kick plays: the kicker (set by sim.asm, not in plays)
A_COVER         = 4                     ; kick plays: coverage
A_ROUTE         = $10
PT_HANDOFF      = 0
PT_PASS         = 1
PT_PITCH        = 2
PLAY_BYTES      = 12
OPLAYS          = 12                    ; scrimmage plays (runs 0-5, passes 6-11); then PUNT, FIELD GOAL
RUN_PLAYS       = 6
OP_PUNT         = 12
OP_FG           = 13
OP_XP           = 14                    ; (PAT menu: kick)
OP_2PT          = 15                    ; (PAT menu: go for two -> a scrimmage play)
PATH_DRAW       = 3                     ; (the RB waits for the late hand-off)
playbook:
        ;     type        drop path RB          TE          WR1         WR2         WR3         gun form       motion
        .byte PT_HANDOFF, 0,   0,   A_CARRY,    A_BLOCK,    A_BLOCK,    A_BLOCK,    A_BLOCK,    0, FM_I,      0, 0    ; DIVE
        .byte PT_HANDOFF, 0,   4,   A_CARRY,    A_BLOCK,    A_BLOCK,    A_BLOCK,    A_BLOCK,    0, FM_I,      0, 0    ; POWER
        .byte PT_PITCH,   0,   1,   A_CARRY,    A_BLOCK,    A_BLOCK,    A_BLOCK,    A_BLOCK,    0, FM_PRO,    0, 0    ; SWEEP UP
        .byte PT_PITCH,   0,   2,   A_CARRY,    A_BLOCK,    A_BLOCK,    A_BLOCK,    A_BLOCK,    0, FM_PRO,    10, 34  ; JET SWEEP
        .byte PT_HANDOFF, 40,  3,   A_CARRY,    A_ROUTE+10, A_ROUTE+2,  A_ROUTE+2,  A_BLOCK,    0, FM_PRO,    0, 0    ; DRAW
        .byte PT_HANDOFF, 0,   5,   A_CARRY,    A_BLOCK,    A_BLOCK,    A_BLOCK,    A_BLOCK,    1, FM_SPREAD, 0, 0    ; STRETCH
        .byte PT_PASS,    40,  0,   A_ROUTE+9,  A_ROUTE+10, A_ROUTE+0,  A_ROUTE+1,  A_ROUTE+1,  1, FM_SPREAD, 0, 0    ; SLANTS
        .byte PT_PASS,    60,  0,   A_ROUTE+8,  A_ROUTE+3,  A_ROUTE+3,  A_ROUTE+5,  A_ROUTE+10, 1, FM_PRO,    10, 37  ; CURLS
        .byte PT_PASS,    40,  0,   A_BLOCK,    A_ROUTE+9,  A_ROUTE+6,  A_ROUTE+2,  A_ROUTE+5,  1, FM_TRIPS,  0, 0    ; FLOOD
        .byte PT_PASS,    90,  0,   A_BLOCK,    A_ROUTE+12, A_ROUTE+6,  A_ROUTE+2,  A_ROUTE+2,  0, FM_PRO,    0, 0    ; DEEP BOMB
        .byte PT_PASS,    40,  0,   A_ROUTE+9,  A_ROUTE+12, A_ROUTE+2,  A_ROUTE+14, A_ROUTE+10, 1, FM_PRO,    9, -19 & $ff ; MOTION CROSS
        .byte PT_PASS,    40,  0,   A_ROUTE+11, A_BLOCK,    A_ROUTE+2,  A_ROUTE+7,  A_ROUTE+2,  0, FM_PRO,    0, 0    ; SCREEN
        .cerror * - playbook != OPLAYS * PLAY_BYTES, "playbook rows"
off_names_lo:   .byte <on_dive, <on_power, <on_sweepu, <on_jet, <on_draw, <on_stretch
                .byte <on_slants, <on_curls, <on_flood, <on_bomb, <on_cross, <on_screen
                .byte <on_punt, <on_fg, <on_xp, <on_2pt
off_names_hi:   .byte >on_dive, >on_power, >on_sweepu, >on_jet, >on_draw, >on_stretch
                .byte >on_slants, >on_curls, >on_flood, >on_bomb, >on_cross, >on_screen
                .byte >on_punt, >on_fg, >on_xp, >on_2pt
on_dive:        .null "DIVE"
on_power:       .null "POWER"
on_sweepu:      .null "SWEEP UP"
on_jet:         .null "JET SWEEP"
on_draw:        .null "DRAW"
on_stretch:     .null "STRETCH"
on_slants:      .null "SLANTS"
on_curls:       .null "CURLS"
on_flood:       .null "FLOOD"
on_bomb:        .null "DEEP BOMB"
on_cross:       .null "MOTION CROSS"
on_screen:      .null "SCREEN"
on_punt:        .null "PUNT"
on_fg:          .null "FIELD GOAL"
on_xp:          .null "KICK EXTRA POINT"
on_2pt:         .null "GO FOR TWO"

; --- routes (waypoint lists) ---
routes_lo:      .byte <rt0, <rt1, <rt2, <rt3, <rt4, <rt5, <rt6, <rt7, <rt8, <rt9, <rt10, <rt11, <rt12, <rt13, <rt14
routes_hi:      .byte >rt0, >rt1, >rt2, >rt3, >rt4, >rt5, >rt6, >rt7, >rt8, >rt9, >rt10, >rt11, >rt12, >rt13, >rt14
rt0:    .char 6, 0, 18, 16, $80, 0      ; slant in (far side)
rt1:    .char 6, 0, 18, -16, $80, 0     ; slant in (near side)
rt2:    .char 80, 0, $80, 0             ; go
rt3:    .char 24, 0, 20, 0, $80, 1      ; curl
rt4:    .char 14, 0, 16, -16, $80, 0    ; out (far)
rt5:    .char 14, 0, 16, 16, $80, 0     ; out (near)
rt6:    .char 26, 0, 56, 26, $80, 0     ; post (far side)
rt7:    .char 26, 0, 56, -26, $80, 0    ; post (near side)
rt8:    .char 2, -14, 8, -30, $80, 0    ; flat (far)
rt9:    .char 2, 14, 8, 30, $80, 0      ; flat (near)
rt10:   .char 12, 0, 11, 2, $80, 1      ; hook (6 yards)
rt11:   .char -4, 14, -3, 22, $80, 1    ; screen (behind the line, near side)
rt12:   .char 44, 0, $80, 0             ; seam
rt13:   .char 8, 0, 14, 30, 16, 60, $80, 0 ; crossing (slot, far to near)
rt14:   .char 8, 0, 14, -30, 16, -60, $80, 0 ; crossing (near to far)

; --- run paths (RB, relative to his start) ---
paths_lo:       .byte <ph0, <ph1, <ph2, <ph3, <ph4, <ph5
paths_hi:       .byte >ph0, >ph1, >ph2, >ph3, >ph4, >ph5
ph0:    .char 6, 0, 24, 0, $80, 0       ; dive
ph1:    .char 2, -22, 8, -42, 30, -46, $80, 0 ; sweep up
ph2:    .char 2, 22, 8, 42, 30, 46, $80, 0    ; sweep down
ph3:    .char 0, 0, 14, 0, 34, 0, $80, 0      ; draw (after the late hand-off)
ph4:    .char 4, -4, 12, -10, 34, -12, $80, 0  ; power (off tackle, far side, behind the fullback)
ph5:    .char 4, 14, 10, 34, 34, 40, $80, 0    ; stretch (from the shotgun, wide to the near side)

; --- defensive calls ---
; assignments: D_RUSH, D_SPY (read, then pursue), D_MAN + offense slot, D_ZONE + zone
D_RUSH          = 0
D_SPY           = 1
D_KBLOCK        = 2                     ; kick plays (set by sim.asm): block for the returner
D_KRET          = 3                     ; the returner
D_KRUSH         = 4                     ; rush the kicker
D_MAN           = $10
D_ZONE          = $20
DCALLS          = 5
defcalls:
        ;      DL x4                              LB x3                             CB far     CB near    FS          SS
        .byte D_RUSH,D_RUSH,D_RUSH,D_RUSH,        D_ZONE+3,D_SPY,D_ZONE+4,          D_MAN+8,   D_MAN+9,   D_ZONE+2,   D_MAN+10 ; 4-3 BASE
        .byte D_RUSH,D_RUSH,D_RUSH,D_RUSH,        D_SPY,D_SPY,D_SPY,                D_MAN+8,   D_MAN+9,   D_ZONE+2,   D_SPY    ; RUN STUFF
        .byte D_RUSH,D_RUSH,D_RUSH,D_RUSH,        D_MAN+7,D_ZONE+5,D_MAN+1,         D_MAN+8,   D_MAN+9,   D_ZONE+0,   D_MAN+10 ; NICKEL
        .byte D_RUSH,D_RUSH,D_RUSH,D_RUSH,        D_RUSH,D_RUSH,D_RUSH,             D_MAN+8,   D_MAN+9,   D_MAN+7,    D_MAN+10 ; BLITZ
        .byte D_RUSH,D_SPY,D_RUSH,D_RUSH,         D_ZONE+3,D_ZONE+5,D_ZONE+4,       D_ZONE+0,  D_ZONE+1,  D_ZONE+2,   D_ZONE+6 ; PREVENT
def_names_lo:   .byte <dn_base, <dn_run, <dn_nickel, <dn_blitz, <dn_prevent
def_names_hi:   .byte >dn_base, >dn_run, >dn_nickel, >dn_blitz, >dn_prevent
dn_base:        .null "4-3 BASE"
dn_run:         .null "RUN STUFF"
dn_nickel:      .null "NICKEL"
dn_blitz:       .null "BLITZ"
dn_prevent:     .null "PREVENT"

; zones: depth (units in front of the line), dy (from the ball)
zone_depth:     .word 230, 230, 270, 100, 100, 110, 60, 60
zone_dy_lo:     .byte <[-190, 190, 0, -120, 120, 0, -280, 280]
zone_dy_hi:     .byte >[-190, 190, 0, -120, 120, 0, -280, 280]

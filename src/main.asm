;=======================================================================================
; Retro GridIron - main program
;
; A side-view American football game for the MEGA65: 640x200 in 256 colours, the field
; drawn in perspective (the 50-yard line upright, the other lines leaning away from it)
; and scrolled sideways under RRB sprite players.
;=======================================================================================
        .cpu "45gs02"

        .include "platform.asm"
        .include "lib/core/zp.asm"
        .include "zp.asm"
        .include "gen/assets.asm"

; sound library settings (lib/sound/sid.asm)
SFX_TABLES_OWN  = 1
SFX_PRIO        = 1
SID_MIRROR      = $D440
MUS_SID         = $D420
MUS_MIRROR      = $D460
MUS_VOICE0      = 0
AUD_RING        = CROWD0_CHIP           ; (lib/sound/audio.asm streaming: not used)

        * = $2001                       ; BASIC stub: BANK 0 : SYS 8210
        .word (+), 2026
        .byte $fe, $02, $30
        .byte ':'
        .byte $9e
        .text "8210"
        .byte 0
+       .word 0

        * = $2012
entry:
        cld
        lda #<l_msg_load
        ldy #>l_msg_load
        jsr print
        jsr load_manifest
        bcc +
        lda #<l_msg_fail
        ldy #>l_msg_fail
        jsr print
-       bra -
+
        #TAKEOVER
        jsr rom_unprotect
        jsr vid_load_assets
        jsr vid_init
        jsr snd_init
        jsr crowd_init
        lda #<frame_irq
        sta irq_hook
        lda #>frame_irq
        sta irq_hook+1
        jsr irq_install
        cli
        lda #<(1056 - 320)
        sta cam_x
        lda #>(1056 - 320)
        sta cam_x+1
        jsr game_init

main_loop:
        jsr wait_frame
        jsr tick50                      ; NTSC: every 6th frame has no tick, so the game
        bcs main_loop                   ; (clocks, physics, sound) runs at PAL speed; the
        inc frames_done                 ; screen just shows the last frame once more
        jsr read_input
        jsr vid_mode_key
        jsr sfx_frame
        jsr mus_tick
        jsr whistle_frame
        jsr game_frame
        jsr game_draw
        bra main_loop

frames_done:    .byte 0                 ; frames the main loop got through (tests)

clamp_cam:
        lda cam_x+1
        bpl l_cc_pos
        lda #0
        sta cam_x
        sta cam_x+1
        rts
l_cc_pos:
        cmp #>CAM_MAX
        bcc l_cc_ok
        bne l_cc_max
        lda cam_x
        cmp #<CAM_MAX
        bcc l_cc_ok
l_cc_max:
        lda #<CAM_MAX
        sta cam_x
        lda #>CAM_MAX
        sta cam_x+1
l_cc_ok:
        rts

frame_irq:
        jmp vid_irq

l_msg_load:     .null 13, "LOADING..."
l_msg_fail:     .null 13, "LOAD FAILED"

        .include "lib/core/system.asm"
        .include "lib/core/dma.asm"
        .include "lib/core/math.asm"
        .include "lib/files/loader.asm"
        .include "lib/files/unpack.asm"
        .include "lib/files/manifest.asm"
        .include "lib/input/input.asm"
        .include "lib/draw/font8.asm"
        .include "lib/sound/sid.asm"
        .include "lib/sound/audio.asm"
        .include "video.asm"
        .include "proj.asm"
        .include "playbook.asm"
        .include "sim.asm"
        .include "sim_ai.asm"
        .include "game.asm"
        .include "sound.asm"
        .include "screens.asm"
        .include "penalty.asm"
        .include "stats.asm"
        .include "fireworks.asm"
        .include "gen/manifest.asm"
        .include "gen/palette.asm"
        .include "gen/tables.asm"

        .dsection bss
        .cerror * > $cfff, "program overflows into I/O space at $D000"

;=======================================================================================
; Project base-page variables, after the library's (lib/core/zp.asm). Keep below $90 (the
; program loads files with the KERNAL at boot).
;=======================================================================================
        .virtual LIB_ZP_END
vptr0:          .dword ?                ; video: 32-bit pointers
vptr1:          .dword ?
gp0:            .word ?                 ; general words (video / HUD / game; not across calls)
gp1:            .word ?
gp2:            .word ?
gp3:            .word ?
sp0:            .word ?                 ; sim scratch
sp1:            .word ?
sp2:            .word ?
sp3:            .word ?
zp_end:
        .endv
        .cerror zp_end > $90, "base page variables overflow into KERNAL space"

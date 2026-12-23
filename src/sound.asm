;=======================================================================================
; sound.asm - the game's SID effects and jingles (tables for lib/sound/sid.asm).
; Effects play on SID 1 ($D400) mirrored to SID 3 ($D440), music on SID 2 ($D420)
; mirrored to SID 4 ($D460), so both come out of both speakers.
;=======================================================================================

SFX_WHISTLE     = 0
SFX_HIKE        = 1
SFX_HIT         = 2
SFX_KICK        = 3
SFX_CATCH       = 4
SFX_CHEER       = 5
SFX_BLIP        = 6
SFX_BUZZER      = 7
SFX_POP         = 8                     ; a firework bursts (fireworks.asm): a bang that
SFX_POP2        = 9                     ; falls away; two voices so bursts can overlap
;               whistle hike  hit   kick  catch cheer blip  buzzer pop    pop2
sfx_voice:  .byte 0,    7,    7,    14,   14,   0,    14,   0,     7,     14
sfx_wave:   .byte $11,  $81,  $81,  $11,  $81,  $81,  $41,  $21,   $81,   $81
sfx_fhi:    .byte $68,  $1c,  $0a,  $14,  $38,  $28,  $30,  $07,   $30,   $28
sfx_fstep:  .byte $02,  $fe,  $ff,  $fe,  $00,  $00,  $02,  $00,   $fd,   $fd
sfx_len:    .byte 28,   6,    12,   8,    3,    110,  5,    60,    14,    14
sfx_ad:     .byte $00,  $00,  $00,  $00,  $00,  $6a,  $00,  $00,   $09,   $09
sfx_sr:     .byte $f0,  $a0,  $a8,  $a6,  $80,  $a9,  $a0,  $f0,   $09,   $09
sfx_prio:   .byte 2,    0,    1,    1,    0,    3,    0,    3,     1,     1

; init all four SIDs, volume up
snd_init:
        ldx #$7f
        lda #0
-       sta SID1,x
        dex
        bpl -
        lda #$0f
        sta SID1 + $18
        sta SID1 + $38
        sta SID1 + $58
        sta SID1 + $78
        rts

;---------------------------------------------------------------------------------------
; the crowd: two loops on audio DMA, a murmur (channel 0) and a roar (channel 1), mixed by
; crowd_lvl (0..255). Audio DMA reads chip RAM only: the loops are copied from attic.
CROWD0_CHIP     = $50000
CROWD1_CHIP     = $56000
CROWD_FREQ      = (CROWD_RATE * 16777216 + 20250000) / 40500000
        .cerror TILE_CHIP + TILE_BYTES > CROWD0_CHIP, "the field tiles run into the crowd loops"
        .cerror CROWD0_LEN > CROWD1_CHIP - CROWD0_CHIP || CROWD1_LEN > MAP_CHIP - CROWD1_CHIP, "crowd loops too long"

crowd_lvl:      .byte 0                 ; how loud the crowd is now
crowd_boost:    .byte 0                 ; a reaction to an event, fading away

crowd_init:
        lda #0
        sta ptr1+3
        sta ptr2+3
        lda #<ATTIC_CROWD0
        sta ptr1
        lda #>ATTIC_CROWD0
        sta ptr1+1
        lda #(ATTIC_CROWD0 >> 16) & $ff
        sta ptr1+2
        lda #ATTIC_CROWD0 >> 24
        sta ptr1+3
        lda #<CROWD0_CHIP
        sta ptr2
        lda #>CROWD0_CHIP
        sta ptr2+1
        lda #`CROWD0_CHIP
        sta ptr2+2
        lda #<CROWD0_LEN
        sta tmp5
        lda #>CROWD0_LEN
        sta tmp5+1
        jsr dma_copy_far
        lda #<ATTIC_CROWD1
        sta ptr1
        lda #>ATTIC_CROWD1
        sta ptr1+1
        lda #(ATTIC_CROWD1 >> 16) & $ff
        sta ptr1+2
        lda #ATTIC_CROWD1 >> 24
        sta ptr1+3
        lda #<CROWD1_CHIP
        sta ptr2
        lda #>CROWD1_CHIP
        sta ptr2+1
        lda #`CROWD1_CHIP
        sta ptr2+2
        lda #0
        sta ptr2+3
        lda #<CROWD1_LEN
        sta tmp5
        lda #>CROWD1_LEN
        sta tmp5+1
        jsr dma_copy_far
        jsr audio_init
        lda #<CROWD_FREQ
        sta aud_rate
        lda #>CROWD_FREQ
        sta aud_rate+1
        lda #`CROWD_FREQ
        sta aud_rate+2
        lda #$c2                        ; enable, loop, signed, 8 bit
        sta aud_ctrl
        lda #0
        sta aud_vol
        lda #<CROWD0_CHIP
        sta aud_addr
        lda #>CROWD0_CHIP
        sta aud_addr+1
        lda #`CROWD0_CHIP
        sta aud_addr+2
        lda #<CROWD0_LEN
        sta aud_len
        lda #>CROWD0_LEN
        sta aud_len+1
        ldx #0
        jsr audio_play
        lda #<CROWD1_CHIP
        sta aud_addr
        lda #>CROWD1_CHIP
        sta aud_addr+1
        lda #`CROWD1_CHIP
        sta aud_addr+2
        lda #<CROWD1_LEN
        sta aud_len
        lda #>CROWD1_LEN
        sta aud_len+1
        ldx #1
        jsr audio_play
        jmp whistle_init

;---------------------------------------------------------------------------------------
; the referee's whistle: a 0.25 s pea-whistle loop (gen WHSTL) on audio channel 2, always
; running; each blast is a frame-by-frame loudness shape, and the pitch sags a little as
; the breath runs out (a real whistle does the same)
WHISTLE_CHIP    = $5F000
WHISTLE_FREQ    = (WHISTLE_RATE * 16777216 + 20250000) / 40500000
WH_PLAY         = 0                     ; end of a play: one firm blast
WH_LONG         = 1                     ; end of a quarter / the game
WH_DOUBLE       = 2                     ; timeout, flag: two quick blasts
WH_SHORT        = 3                     ; a short pip
        .cerror MAP_CHIP + MAP_BYTES > WHISTLE_CHIP, "the field map runs into the whistle"
        .cerror WHISTLE_CHIP + WHISTLE_LEN > $60000, "the whistle is past chip RAM"
wh_pos:         .word 0                 ; the shape being played (0: none)
wh_vol:         .byte 0

whistle_init:
        #SET_PTR1 ATTIC_WHISTLE
        #SET_PTR2 WHISTLE_CHIP
        #SET_LEN WHISTLE_LEN
        jsr big_copy
        lda #<WHISTLE_FREQ
        sta aud_rate
        lda #>WHISTLE_FREQ
        sta aud_rate+1
        lda #`WHISTLE_FREQ
        sta aud_rate+2
        lda #0
        sta aud_vol
        lda #<WHISTLE_CHIP
        sta aud_addr
        lda #>WHISTLE_CHIP
        sta aud_addr+1
        lda #`WHISTLE_CHIP
        sta aud_addr+2
        lda #<WHISTLE_LEN
        sta aud_len
        lda #>WHISTLE_LEN
        sta aud_len+1
        ldx #2
        jmp audio_play

; A = WH_*: start a blast (shapes: loudness 0-254 a frame, $ff ends)
whistle:
        tax
        lda wh_lo,x
        sta wh_pos
        lda wh_hi,x
        sta wh_pos+1
        rts

; once a frame: the next step of the blast
whistle_frame:
        lda wh_pos+1
        beq _out
        sta gp0+1
        lda wh_pos
        sta gp0
        ldy #0
        lda (gp0),y
        cmp #$ff
        bne +
        lda #0
        sta wh_pos+1
+       sta wh_vol
        inc wh_pos
        bne +
        inc wh_pos+1
+
        lda wh_vol
        sta AUD_CH0 + 32 + 9
        sta AUD_RVOL + 2
        ; pitch: base - (base / 16) * (255 - vol) / 256
        eor #$ff
        sta MULTINA
        lda #0
        sta MULTINA+1
        sta MULTINA+2
        sta MULTINA+3
        sta MULTINB+2
        sta MULTINB+3
        lda #<(WHISTLE_FREQ / 16)
        sta MULTINB
        lda #>(WHISTLE_FREQ / 16)
        sta MULTINB+1
        sec
        lda #<WHISTLE_FREQ
        sbc MULTOUT+1
        sta AUD_CH0 + 32 + 4
        lda #>WHISTLE_FREQ
        sbc MULTOUT+2
        sta AUD_CH0 + 32 + 5
_out:   rts

wh_lo:  .byte <wh_play, <wh_long, <wh_double, <wh_short
wh_hi:  .byte >wh_play, >wh_long, >wh_double, >wh_short
wh_play:
        .byte 110, 220, 250, 254, 254, 250, 245, 250, 254, 254, 250, 245, 250, 250, 240, 225
        .byte 190, 130, 70, 25, 0, $ff
wh_long:
        .byte 120, 230, 254
        .fill 44, 250
        .byte 245, 240, 230, 210, 180, 140, 90, 45, 15, 0, $ff
wh_double:
        .byte 130, 240, 254, 250, 245, 200, 110, 30, 0, 0, 0, 0
        .byte 130, 240, 254, 254, 250, 250, 240, 210, 150, 80, 25, 0, $ff
wh_short:
        .byte 140, 240, 250, 230, 160, 60, 0, $ff

; a reaction: the crowd gets at least this loud (A), then calms down
crowd_bump:
        cmp crowd_boost
        bcc +
        sta crowd_boost
+       rts

; volumes from crowd_lvl: the murmur 40..135, the roar from level 60 up
crowd_volumes:
        lda opt_crowd
        bne +
        lda #0
        sta AUD_CH0 + 9
        sta AUD_RVOL
        sta AUD_CH0 + 16 + 9
        sta AUD_RVOL + 1
        rts
+       lda crowd_lvl
        lsr a
        lsr a
        lsr a
        sta tmp0
        lda crowd_lvl
        lsr a
        lsr a
        clc
        adc tmp0                        ; lvl * 3 / 8
        adc #40
        sta AUD_CH0 + 9
        sta AUD_RVOL
        lda crowd_lvl
        sec
        sbc #60
        bcs +
        lda #0
+       sta tmp0                        ; (lvl - 60) * 1.25
        lsr a
        lsr a
        clc
        adc tmp0
        bcc +
        lda #255
+       ldx gstate                      ; the final score: louder than ever (full roar)
        cpx #GS_FINAL
        bne +
        ldx crowd_lvl
        cpx #250
        bcc +
        lda #255
+       sta AUD_CH0 + 16 + 9
        sta AUD_RVOL + 1
        rts

; the touchdown fanfare (3 voices)
song_td:
        .byte 3
        .byte $21, $08, $a8, $08
        .byte $41, $08, $a8, $06
        .byte $11, $08, $a8, $08
        .word 0
        .byte 8,  56, 52, 49            ; G4 E4 C4
        .byte 8,  61, 56, 52            ; C5 G4 E4
        .byte 4,  0, 0, 0
        .byte 6,  56, 52, 49
        .byte 6,  61, 56, 52
        .byte 30, 65, 61, 56            ; E5 C5 G4
        .byte 10, 0, 0, 0
        .byte 0

; a short "charge" for the title and kickoffs
song_charge:
        .byte 2
        .byte $41, $08, $98, $08
        .byte $21, $08, $98, $08
        .word 0
        .byte 7,  49, 37                ; C4 C3
        .byte 7,  53, 41                ; E4
        .byte 7,  56, 44                ; G4
        .byte 14, 61, 49                ; C5
        .byte 5,  0, 0
        .byte 7,  56, 44
        .byte 24, 61, 49
        .byte 8,  0, 0
        .byte 0

; the final buzzer / game over
song_end:
        .byte 2
        .byte $21, $09, $a9, $08
        .byte $21, $09, $a9, $08
        .word 0
        .byte 12, 49, 42
        .byte 12, 47, 40
        .byte 30, 44, 37
        .byte 10, 0, 0
        .byte 0

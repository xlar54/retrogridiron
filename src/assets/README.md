# Assets

`tools/art.py` draws these PNGs. Edit them by hand, or change `art.py` and run it again;
running it overwrites hand edits. `tools/build_assets.py` converts them on every build.

| File | What |
|---|---|
| `field.png` | The whole field picture, 2112x184 pixels: crowd and the MEGA65 wall (lines 0-23), then the grass in perspective. World (1/16 yard; X 0-1920 along, Y 0-853 across) to picture: line = 30 + (Y*45)>>8, x = 1056 + (X-960)*(236 + (Y*6)>>8)/256 (also `src/proj.asm`) |
| `field.png` (end zones) | The end zones are painted in the key colour magenta (255, 0, 255) mixed toward white; the build turns those pixels into two 8-step ramps (left end zone entries 16-23, right 24-31) that the game sets from the two kits' `ez` colours |
| `players.png` | 16x24 cells, facing right. Columns: stand, run 0-3, stance, throw, dive, down, catch. One row per kit, in the order of `KITS` in `art.py` (12 rows) |
| `misc.png` | 16x8 cells: ball flat, nose up, nose down, end over end, shadow, player 1 ring, player 2 ring, arrow, penalty flag, the first-down line leaning -4 to +4 pixels (9 cells), its top and bottom stubs, then the green and red triangles over the controlled player (frames 20 and 21: their inside is 4 diagonal stripes in marker colours that the build maps to palette entries 176-183, which the game cycles every frame for the shimmer) |
| `referee.png` | 32x32 cells, front view: walk 0-1, stand, false start 0-1, offside, holding 0-1, pass interference 0-1, personal foul 0-1, face mask 0-1, delay, point (`REF_POSES` in `art.py`) |
| `banners.png` | 568x48 each, one under the other: TOUCHDOWN!, FIELD GOAL!, SAFETY!, INTERCEPTION!, FUMBLE!, SWITCH SIDES, HALF TIME! (white letters, red outline, dark shadow) |
| `title.png` | 640x184 title picture (quantised to 168 colours with dithering) |
| `helmets.png` | 96x48 cells, facing right, one row per kit (the kit's helmet, stripe and mask colours) |
| `logos_src.png` | The computer makers' logos (supplied picture, 2172x724). `art.py` cuts each team's logo out of it (`DECALS`: a box per team, or a text) |
| `decals.png` | 64x24 cells, one per team in `screens.asm`'s order: the logo fitted into 62x22 with a dark 1-pixel outline. The decals share 23 colours of their own |
| `whistle.wav` | The referee's whistle: mono, 8-bit, 16000 Hz, a 4000-sample loop (`tools/crowd.py`) |
| `crowd_murmur.wav`, `crowd_roar.wav` | Crowd loops: mono, 8-bit, 10000 Hz, at most 24576 samples (24 KB), and the end must join the start smoothly. `tools/crowd.py` synthesises them (running it again overwrites them); any WAV in this format can replace them. Make the rate match `CROWD_RATE` in `build_assets.py` |

## What the build makes

* Palette: entries 0-15 are fixed colours (`FIXED` in `build_assets.py`: HUD, team
  colours, rings). 16-31 are the end-zone ramps, the field's colours start at 32 (144
  of them), 176-183 are the triangle's shimmer (4 green, 4 red, set every frame), the home kit is 184-207, the away kit 208-231, and the ball, markers, flag and
  referee 232-254 (the decals' colours there while the options screen shows). 255
  stays unused, because FCM pixel `$FF` takes the cell's colour-RAM colour, which the HUD
  glyphs use.
* `FTILE0`-`FTILE3`: the field's unique 8x8 FCM tiles (64 bytes each), loaded to attic
  `$8000000` and copied to chip `$20000`. `FMAP0`: 264x23 words, row-major, the final
  character number of each cell (`$20000/64 + tile`), attic `$8040000`.
* `SPRCHR0`: the sprite frames, attic `$8050000`. A frame is stored column by column:
  one blank character, then the column's characters plus a blank under them, for each
  8-pixel column (1 + W*(H+1) characters). That way a sprite at any pixel height is the
  GOTOX Y offset into the column.
* `CRWDM`, `CRWDR`: the two crowd loops as signed bytes, attic `$8060000` and `$8070000`,
  copied to chip `$50000` and `$56000` for audio DMA.
* `KITS`: each kit's players (and the same with the away base colours), attic `$8080000`.
  `REFCHR` (referee frames, `$80B0000`), `BANNR` (banners, `$8140000`: a 71x6 map padded to
  512 bytes, then the tiles), `TTILE`/`TMAP` (title, `$80D0000`/`$80F0000`), `WHSTL`
  (`$80F8000`), `HELMS` (`$8100000`), `DECAL` (`$8130000`).
* `BOOK0`..`BOOK4`: the playbook pages, drawn by `tools/playbook_art.py` from
  `src/playbook.asm` (not from a PNG here), then the game stats board (`BOOK_STATS`: only
  chalk lines; the game prints the stats over it), then the final score screen
  (`BOOK_FINAL`, from `final.png`), attic `$8160000` + page * `$20000`. Each page:
  its 81x23 word map (like `TMAP`), padded to `$1000`, then its tiles, copied over the field
  tiles at chip `$20000` while the page shows. They use only the fixed colours 0-15.
  The final page's tiles are followed by the digits' tiles, unshared and in order (digit d,
  row r, column c at `FIN_DCHAR0 + d * FIN_DSTEP + r * FIN_DW + c`); the game writes the
  score's characters into the map at rows `FIN_ROW0`.. and draws the helmets and decals
  over the page. Its tiles must end before the overlay area (the helmets go there).
* `final.png` (made by `tools/art.py final`, editable): 640x136, FINAL in the top 40 rows,
  then the digits 0-9 in 64x48 cells, then the dash in the first 64x48 cell (put on the
  page between the scores, centred on the middle line). White, red (230,50,40) and near black (8,8,12) are
  kept; anything see-through becomes the board's colour.
* `src/gen/assets.asm` (sizes, frame counts, offsets), `palette.asm`, `manifest.asm`
  (the files to load into attic at boot), `tables.asm` (kit palettes, end-zone and text
  colours, kit names, the decal palette, banner sizes; included at the end as data).

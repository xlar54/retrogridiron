Retro GridIron
==============

An American football game for the MEGA65: eleven against eleven, NFL rules, one player
against the computer or two players against each other. The field is drawn in perspective
at 640x200 in 256 colours: the 50-yard line stands upright and the yard lines lean away
from it on either side. About 35 yards are on screen at once, and the field scrolls sideways
to follow the ball. The players are side-on sprites that the VIC-IV draws with its raster
rewrite buffer (RRB).

Build
-----

Run `build.bat`. It runs `tools/build_assets.py` (the field, players and palette from
`src/assets/` into `src/gen/` and the packed files in `target/assets/`), assembles
`src/main.asm` with 64tass and writes `target/RetroGridIron.d81` with c1541.

`tools/art.py` draws the editable PNGs in `src/assets/`: the field, players, ball and markers,
the referee, the banners, the title picture, the helmets and the helmet decals. The decals are
cut from `src/assets/logos_src.png`. It isn't part of the build. Run it again only to
regenerate the art (`python tools\art.py [part ...]`, for example `decals`); it overwrites hand
edits to those PNGs.

Run
---

`run.bat` builds the game and starts it in mega65-emu (set `M65EMU` to the emulator's
path if it lives elsewhere). On a real MEGA65, mount the D81: `AUTOBOOT.C65` starts the game.

Controls
--------

Player 1 uses the joystick in port 2 (or the cursor keys / W A S D with SPACE or RETURN
for fire). Player 2 uses the joystick in port 1. With one player, either joystick works.
The player you control has a shimmering triangle over his head: green while your side has
the ball, red while it doesn't (one triangle with one player, one each with two).

| Where | Control |
|---|---|
| Title | fire: the options screen (after 30 seconds the computer plays a demo game; fire stops it) |
| Options | up / down: choose a line; left / right: change it; fire on START GAME kicks off; fire on a team name types your own (RETURN ends, DEL deletes) |
| Play calling (the teams walk into their huddles, each a ring 8 yards back on its own side; once both calls are in and the huddles have formed, they break and line up) | left / right through the plays (offense: 12 plays, PUNT, FIELD GOAL; after a touchdown: KICK EXTRA POINT or a play to go for two); fire to choose |
| The playbook (F1 while calling plays) | chalkboard diagrams of the plays, Xs and Os with routes, run paths, blocks, rushes, man and zone coverage. One player sees their own side (offense: 2 pages of 6 plays; defense: 1 page of the 5 calls and a key); two players see the offense's pages, then the defense's. Fire, F1 or right turns the page, left turns back; after the last page you are back at the play call with your choice unchanged. The clock still runs off while the pages show |
| Before the snap | fire hikes the ball |
| Between plays | up calls a timeout (3 a half, 2 in overtime; the "o"s on the scoreboard) |
| Kicks (kickoff, punt, field goal, extra point) | the kick meter: fire stops the power bar, fire again stops the aim marker (nearer the centre is straighter; it swings across in 0.8 s). Hold down as you set the power on a kickoff for an onside kick |
| Quarterback | fire throws. Hold up to throw to the receiver highest on the screen, down for the lowest, neither for the most open one. A yellow arrow marks the target. Run with the stick: past the line he is a runner |
| Ball carrier | stick runs; fire is a spin move (an unbreakable tackle for a moment, then a short wait) |
| Defense | stick moves your player (the one with the ring and the triangle); fire dives at the carrier when he is close, otherwise switches to the defender nearest the ball |

Before the snap you already have your man (the triangle shows him): the quarterback on
offense, the middle linebacker on defense. The quarterback can shuffle back or along the
line, up to 2½ yards from his spot, but a step toward the line is a false start. The
linebacker can move anywhere on his side, but going into the neutral zone is offside. On
defense, fire switches to the next defender (line, linebackers, corners, safeties, and round
again); you keep the one you pick at the snap. Against a person's defense the computer's
offense waits 2 seconds before it snaps. With penalties off (or on a try) players just stop
at the line.

The computer runs the other ten players on both sides: blocking, routes, coverage and
pursuit.

Plays
-----

| Play | Formation | What happens |
|---|---|---|
| DIVE | I-form | Hand-off straight up the middle behind the fullback |
| POWER | I-form | Hand-off off tackle to the far side, the fullback leading |
| SWEEP UP | Pro | Pitch wide to the far side |
| JET SWEEP | Pro | The slot receiver goes in motion across to the near side, then the pitch goes that way with him blocking |
| DRAW | Pro | The QB drops as if to pass, then hands off late |
| STRETCH | Spread (shotgun) | Hand-off from beside the QB, wide to the near side |
| SLANTS | Spread (shotgun) | Quick slants, a hook and a flat |
| CURLS | Pro (shotgun) | The slot receiver goes in motion to the near side; curls, an out, a hook and a flat |
| FLOOD | Trips (shotgun) | Three near-side receivers at three depths (flat, out, go), a post on the far side |
| DEEP BOMB | Pro | Long drop, a post and two go routes |
| MOTION CROSS | Pro (shotgun) | The near-side receiver goes in motion in toward the ball, then runs a crossing route |
| SCREEN | Pro | Screen pass to the back behind the line |

Formations: **Pro** (TE on the near side, two wide receivers, a slot receiver on the far
side), **I-form** (the slot receiver lines up as a fullback in front of the running back),
**Trips** (TE, slot and wide receiver all on the near side) and **Spread** (shotgun, the
back beside the QB, the TE flexed out wide).

Motion: on JET SWEEP, CURLS and MOTION CROSS one receiver jogs across the field before the
snap, parallel to the line, after the offense has been set for a moment. A defender in man
coverage on him follows him across; against a zone nobody does. That's how real offenses
read the coverage, and it works here too. A person can snap at any moment, even while the
man in motion is still moving, so he gets a running start into his assignment; the
computer snaps as he gets across.

Options
-------

| Option | Choices |
|---|---|
| Players | 1 player v CPU, 2 players, demo (CPU v CPU) |
| Home team, away team | MEGA65, COMMODORE, SINCLAIR, ACORN, MSX, IBM, ATARI, APPLE, SPECTRUM, MACINTOSH, AMIGA, AMSTRAD, TANDY, CPC, TRS-80, or a name you type (up to 10 letters) |
| Home colours, away colours | 12 kits (RED/GOLD, WHITE/BLUE, GREY/SILVER, BLACK/ORANGE, PURPLE/WHITE, ICE/NAVY, ORANGE/BLACK, GREEN/GOLD, YELLOW/BLACK, MAROON/TAN, TEAL/ORANGE, NAVY/GOLD). Each team has a default kit; the two sides can't wear the same one |
| Quarter length | 2, 3, 5, 8 or 15 minutes |
| Difficulty | Rookie (the computer's players 1/8 slower), Pro, All-Pro (1/16 faster); only against a person |
| Penalties, fumbles, crowd noise | on / off |

The options screen shows each team's helmet in its kit's helmet colour with the team's logo
decal, and a player in the full kit. The kit colours the players, the scoreboard names and
the end zones (the left one in the home kit's colour, the right one in the away kit's).

Rules
-----

* Four downs to gain ten yards. Touchdown 6, extra point kick 1, two-point try 2, field
  goal 3, safety 2 (then a free kick from the 20).
  A returner who catches the ball in his own end zone and is downed there gets a
  touchback; one who carries it back into his end zone from the field and is tackled there
  gives up a safety. When the ball changes hands twice on one play, the original offense
  gets a new first down.
  A pass caught beyond an end line is incomplete. A quarter can't end on an accepted
  defensive foul: the offense gets one untimed down.
* Kickoffs from the 35. A kickoff that comes down in the end zone is a touchback to the
  35, and a punt there is a touchback to the 20. Interceptions and kick returns change
  possession.
* Onside kicks travel 11-14 yards and either team can recover them. The computer tries one
  late in the fourth quarter when it is behind by up to 16 points.
* Fumbles: a tackle can knock the ball loose (twice as likely on a dive). The ball
  bounces and the nearest player recovers it; a recovery by the defense is a turnover.
* A punt or field goal kicked by a person goes as far and as straight as the meter says. A
  punt aimed far from the centre is shanked (half the distance). A field goal needs enough
  power for the distance, and the aim window gets narrower the longer the kick.
* The clock runs during plays (the scoreboard counts down as the play goes), then 15
  seconds after an in-bounds tackle, counted down while the teams line up. It stops for incomplete passes, going out of bounds, scores
  (safeties too), changes of possession and timeouts. A quarter can end between plays.
* Receivers whose routes would take them out the back of the end zone stop 1.5 yards
  inside the end line and weave across it, waiting for the ball.
* A runner who steps over the sideline is out there, even if the same step takes him over
  the goal line. A quarterback who crosses the line of scrimmage is a runner and can't
  throw.
* Pursuit: defenders chasing the carrier run a little faster than their usual speed (1/16),
  and more (1/8) once he is past them, so a long run gets caught from behind now and then.
* The two-minute warning stops the clock once in the second and fourth quarters, at the end
  of the play that takes it to 2:00 or below. Tries after a touchdown take no time.
  The computer calls its timeouts late in the second quarter when it has the ball, and late
  in the fourth when it is behind.
* Penalties (when on): false start and offside before the snap (the play is stopped; the
  computer's men commit them now and then, and a person's man can too);
  holding (offense, 10 yards, repeat the down), defensive holding (5 yards, automatic first
  down), defensive pass interference (spot foul, first down), face mask and roughing (15
  yards, first down). A flag drops on the play; after it the referee walks out, gives the
  signal with the foul, the team and the result written above him (drawn over the players),
  and points at the team
  that fouled. The other side may decline: the computer declines an offensive foul on a 3rd
  or 4th down that came up short (the down is used up, or the ball is its own), and
  otherwise whenever the play itself turned out better for it,
  and the offense keeps a touchdown scored on a defensive foul. Fouls near the goal line are
  half the distance to the goal.
* Teams switch ends every quarter. A tie after the fourth quarter goes to sudden-death
  overtime (any score wins). A tie after overtime stands. A SWITCH SIDES banner marks the
  change of ends after the 1st and 3rd quarters and before overtime.
* Half time: a HALF TIME! banner stays up until fire, then the game stats screen, then fire
  again for the second-half kickoff. After the game the buzzer sounds over the field, then
  (fire, or after 4 seconds) the final score screen: both helmets with their logos, the
  names, a big FINAL and the score in the banners' lettering (a dash between), fireworks
  going off over it (RRB objects, each burst with a bang) and the crowd at its loudest.
  Fire there shows the final stats; fire again goes back to the title. (A computer-only
  demo moves on by itself at half time and after the final score, and skips the final
  stats.)
* Game stats, home team on the left, away team on the right: first downs (by gain and by
  penalty), total yards (rushing + passing - sacks), rushing (attempts for yards), passing
  (completions/attempts for yards), times sacked for yards lost, interceptions thrown,
  fumbles lost, penalties against (count for yards), third downs made/played, punts, field
  goals made/tried and time of possession. A play wiped out by an accepted foul counts only
  as the penalty; tries after touchdowns count nothing; a lost fumble counts the play with
  no yards; a quarterback brought down behind the line before he throws is a sack, one who
  runs is a rush; one stripped behind the line is a sack to where the ball came loose,
  whichever team recovers (and however far it is carried after). A fumble is lost by whichever team fumbled it to the other (kick returns
  and an interceptor's fumble included); an interception stays one even if the offense
  gets the ball back. A punt or field goal counts only if it was kicked (not when the
  punter or holder is brought down first). Kickoff returns count toward the receivers'
  possession; a whole punt play stays with the punting team. Returns count no yards.

Architecture
------------

| File | What |
|---|---|
| `src/main.asm` | Boot (KERNAL loads into attic), takeover, the frame loop: one game tick per frame on PAL; on NTSC `tick50` skips every 6th frame, so clocks, movement and sound run at the same speed |
| `src/video.asm` | 640x200 FCM + RRB: two screen buffers built from a template, the field map DMA'd per frame at the camera's column, fine scroll in TEXTXPOS, sprites as GOTOX slots (24 a row) with the GOTOX Y offset for pixel-exact heights, the 2-row scoreboard |
| `src/proj.asm` | World (1/16 yard) to screen. It is the same projection `tools/art.py` draws the field with |
| `src/playbook.asm` | The 4 formations, routes, run paths, the 12 plays (with formation and motion) and 5 defensive calls (data). `tools/playbook_art.py` reads it on every build and draws the playbook pages from it, so the diagrams always match the plays (`python tools/playbook_art.py` writes previews to `target/`) |
| `src/sim.asm` | The 22 players: steering with the hardware multiplier and divider, the huddles, formations, the snap |
| `src/sim_ai.asm` | Player behaviour (blocking, routes, the quarterback, runners, man and zone coverage, pursuit, humans), the ball in flight, catches and interceptions, kicks, tackles, drawing in depth order |
| `src/game.asm` | Game states, play calling, downs, scoring, kicks, clock, quarters, overtime, scoreboard, camera, the first-down line's data |
| `src/screens.asm` | Title picture, options screen, typing team names, helmets, kit colours (sprites, palette, end zones), difficulty |
| `src/penalty.asm` | Fouls, the flag, accepting / declining and enforcement, the referee's walk and signals with the text box, the TOUCHDOWN / FIELD GOAL / SAFETY / INTERCEPTION / FUMBLE / SWITCH SIDES / HALF TIME banners |
| `src/stats.asm` | The game stats: counted from each play's result, accepted penalties and the clock; the stats screen at half time and after the game (its board is a page drawn by `tools/playbook_art.py`, the text printed over it each frame); the final score screen (helmets and decals from `screens.asm`, the score's big digits written into the page's map) |
| `src/fireworks.asm` | The final score screen's fireworks: rockets that burst into sparks with a bang (two SID voices), up to 7 at a time with 16 sparks each, drawn as RRB objects after the helmets; each burst fades through two palette entries of its own (borrowed from the field's range while the page shows) |
| `src/sound.asm` | SID effects (SID 1, mirrored to SID 3), jingles (SID 2, mirrored to SID 4), the crowd and the referee's whistle (audio DMA) |

Library modules used (`src/lib/`): `core/system`, `core/dma`, `core/math`, `files/loader`,
`files/unpack`, `files/manifest`, `input/input`, `draw/font8`, `sound/sid`, `sound/audio`.

* Crowd: two looping 8-bit samples at 10 kHz, a murmur and a roar (24 KB each, in chip
  RAM at `$50000` and `$56000`), play on audio DMA channels 0 and 1 all game. Each frame
  `crowd_frame` (in `game.asm`) works out how excited the crowd is: a close game late in the
  fourth quarter or in overtime, a pass in the air, a runner near the goal line, a long gain.
  Big moments (touchdowns, turnovers, long gains, field goals) call `crowd_bump`, which
  decays over a few seconds. `crowd_volumes` mixes the two loops from that level: the
  murmur is always there, the roar comes in above it. `tools/crowd.py` synthesises the two
  WAVs in `src/assets/`. It isn't part of the build; running it again overwrites them.

* Whistle: a 0.25 s pea-whistle loop (2900 Hz with the pea's warble and breath noise, from
  `tools/crowd.py`) plays on audio DMA channel 2 all the time at volume 0. `whistle` starts a
  frame-by-frame loudness shape (end of play, long, double, short pip; 254 is the loudest,
  `$ff` ends a shape) and the pitch sags a little as the loudness falls.
* Overlays: the referee's frames, the banner tiles and the options screen's helmets and decals
  are copied on demand into one shared chip-RAM area after the field tiles (`OVL_CHIP`). A
  banner is 71 characters in the sprite slots of six rows (players in those rows are hidden
  while it shows). The decals have their own 23 colours, loaded into the misc palette entries
  while the options screen is up.
* Boot: the tiles, the field map and the sprite characters are KERNAL-loaded once, in the
  untouched BASIC65 state, into attic RAM. After the takeover they are DMA'd to chip RAM
  (the tiles at `$20000`, the crowd loops at `$50000`, the map at `$5C000`, the sprites
  at `$18000`).
* The field picture is 2112x184 pixels (264x23 characters, 2858 unique tiles). Each frame
  copies 81 map entries per row into the back buffer at the camera's column and adds the
  sprites. An IRQ flips the buffers and sets the fine scroll.
* Test hooks: `-D DBG_AUTO=1` starts a CPU-v-CPU game with 2-minute quarters at once.
  `dbg_joy` and `dbg_joy2` are players 1 and 2's sticks. `gstate`, `plays_run`, `score`,
  `quarter`, `clock`, `frames_done` (against `frame_count`) are useful to peek. Test scripts
  for mega65-emu are in `private/temp/*.txt`. Other test defines: `DBG_QLEN=n` (the demo's
  quarter length, as an index into the quarter-length list), `DBG_ONSIDE=1` (the computer
  always kicks onside), `FUMBLE_CHANCE=n` (out of 256 per tackle; default 7), `DBG_PEN=n`
  (the same foul on every snap: 1 false start, 2 offside, 4 holding, 5 defensive holding),
  `DBG_PLAY=n` and `DBG_DEF=n` (the computer always calls play n / defense n).

Note: this is a 45GS02 target. `STZ` stores the Z register, not zero; use `LDA #0 / STA`. See
`docs/MEGA65_NOTES.md` for MEGA65 programming notes.

Known differences and limits
----------------------------

* The RRB rows are 155 characters wide (81 background, 24 sprite slots of 3, and a GOTOX 640 +
  blank character at the end: the VIC-IV shows each line only up to the last pixel painted, so
  a full row ending in a sprite mid-screen showed black from there to the edge). On a real MEGA65
  that was too much for the first raster line of each text row (it also copies the row's
  screen bytes), which showed as a black line across every row. DBLRR (`$D051` bit 6) gives
  the VIC-IV twice the time; it needs CHRYSCL (`$D05B`) = 0, and in V200 that still repeated
  one text row on hardware. NORRDEL (`$D051` bit 7) must be clear as well, or the VIC-IV shows
  a line while it is still drawing it and players on the left of crowded rows get stripes.
  **For now F7 steps through five video setups** (`vid_mode` in `src/video.asm`; the border
  stays black) to find the one that is right on hardware; the default is mode 3 (V400 + DBLRR
  + CHRYSCL 0, NORRDEL clear), the one the tests called cyan. Then the switch goes.
* No fair catches or muffed punts (see `TODO.md`). Pass interference, face mask and
  roughing come from game situations and can't be forced with `DBG_PEN`.
* The helmet decals are the computer makers' logos (from `src/assets/logos_src.png`).
  They are trademarks of their owners; replace them before publishing the game.
* Scores in computer-against-computer games run high (around 40-50 points a side).

Bundled tools
-------------

The repo root includes three Windows command-line tools that `build.bat` runs:

| Tool | Used for | Project | Source |
|---|---|---|---|
| `64tass.exe` (v1.60.3243) | Assembler | [64tass](https://tass64.sourceforge.net/) | [SourceForge](https://sourceforge.net/projects/tass64/) |
| `c1541.exe` (VICE 3.9) | Writes the D81 | [VICE](https://vice-emu.sourceforge.io/) | [GitHub mirror](https://github.com/VICE-Team/svn-mirror) |
| `petcat.exe` (VICE 3.6.1) | Tokenises BASIC 65 programs (`src/basic/*.bas`, `-w65`) | [VICE](https://vice-emu.sourceforge.io/) | [GitHub mirror](https://github.com/VICE-Team/svn-mirror) |

These are separate projects by their own authors, distributed under the GNU GPL, and included
unmodified so that the project builds without installing anything else. Their licences apply to them,
not to this project.

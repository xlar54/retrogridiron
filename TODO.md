# TODO

## Check on real hardware
- RRB budget: 153 characters a row (81 background + 24 sprite slots) at H640. If rows
  break up, lower `SLOTS` in `src/video.asm` (each slot is 3 characters).
- Fine scroll and buffer flips; the sound mix (effects on SID 1/3, music on SID 2/4, the
  crowd on audio DMA channels 0/1 and its levels against the SIDs).

## Not yet tested
- A human onside kick and a good human field goal (the CPU onside kick, a missed human field
  goal and a human punt were tested).
- Two-player mode with the new kick meter and timeouts.
- Listening to the crowd mix and the whistle (only measured from a WAV recording).
- Penalties from game situations: pass interference, face mask, roughing, delay of game
  (false start, offside, holding and defensive holding were forced with `DBG_PEN`; holding
  tested end to end).
- The FIELD GOAL, SAFETY and INTERCEPTION banners (TOUCHDOWN tested), the attract demo.

## Rules
- More penalties: illegal formation, intentional grounding, offensive pass interference,
  kick-return fouls; offsetting fouls.
- The clock stopping on first downs late in a half.
- Kickoffs out of bounds; fair catches; muffed punts.
- Missed field goals from the spot of the kick (now: the line of scrimmage).
- Forward progress / sideline spots; the sticks for "inches" are only shown as whole yards.

## Play
- Smarter CPU play calling (score and clock aware, two-minute drill, going for it on 4th).
- Lower the scoring in CPU games (defense too weak).
- Audibles and flipping a play's side.
- Human control of the kick returner before the catch; picking a receiver to control
  after the throw.
- Players should not overlap so much; blocking pushes (`engaged_push` is empty).
- Pass rush and blocking strength by player.

## Presentation
- Replay overlays.
- Recorded crowd and whistle samples instead of synthesised ones.
- More player frames: blocking, tackling (two players), celebrating.
- Sideline figures; the chains and down marker on the near sideline.
- Replace the trademark logos in `logos_src.png` before publishing.
- Pause (RUN/STOP).

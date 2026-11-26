# Milestone 3 plan: statistics (D205, D208–D223)

Decided 2026-11-25 in rounds 45–49 of `DECISIONS.md`. This file is the working plan; decisions stay in
DECISIONS.md, small choices made while building go to PROVISIONAL.md for review.

## Goal

Play pieces **scored**: your notes are judged in tempo, a **results screen** sums up each run, and a **run history**
keeps every finished run, shown in song select and on a history screen per piece (D205).

Before milestone 3 (done 2026-11-25): the count-in is gone (D204), the blocks-view action too (D207), the control
bar opens with Enter for the keyboard (D212–D215), and the play screen was redesigned around runs (D224–D239): set up
first, then the segment or the whole piece plays once, with a progress percentage at the top.

## What is in it

- **Play hand mode (D208):** a fourth mode per hand next to Wait / Listen / Muted. The music runs in tempo and never
  waits; that hand's notes are judged. A run is scored when at least one hand is on Play and no hand waits.
- **Judging** as decided: osu!-style timing per note (D11, D27), one fixed set of windows (D211: Perfect ±35 ms,
  Great ±70, Good ±120, Miss beyond ±180), accuracy from the continuous curve (D51, D63: 100 % within ±15 ms, 0 % at
  ±180 ms), judgement labels and combo (D52; misses and wrong notes break it), pedal judged with doubled windows
  (D54), ornaments judged leniently (D71).
- **Live view (D219):** judgement pop-ups at the notes, a hit-error bar, combo and accuracy, noteheads tinted by
  their judgement once played.
- **Runs (D224–D236):** everything is set up before Start; the segment (or the whole piece) then plays once without
  interruptions, Retry starts it again (D226); only the keyboard strip, volumes, metronome and sheet size change
  during a run (D228). Runs left before their end aren't recorded (D217). Wait-mode runs are rated for correctness:
  wrong notes, chords right on the first try, time taken, kept apart from timed runs (D232).
- **Results screen (D79)** without what moved out: score summary (grade, accuracy, max combo, judgement counts
  including wrong notes, tempo %, ± vs personal best), timing analysis (hit-error histogram, average offset),
  timeline graph across the piece or segment, weak spots of the run (jump to practise them). No replay buttons
  (D209) and no difficulty (D206, D211).
- **Personal bests** per piece/segment, mode and tempo (D56, D65 as changed by D211).
- **Run history:** one global append-only CSV, `~/.local/share/mtrain/runs.csv` (D221); song select's details panel
  shows the best result and the last runs, a history screen per piece lists all runs with accuracy and tempo graphs
  (D218, D13).
- **Practice time** logged per piece and day while playing in any mode (D222); nothing shows it yet.
- **Calibration wizard (D210, D72):** tap along to a click (audio/input offset), then to a flash (visual offset);
  both saved and editable in ms (D19).

Not in milestone 3 (later): Rhythm-only mode (D64), replays (D38/D55/D56), the weak-spot heatmap (D69), the tempo
ramp (D53), the stats dashboard (D81), player level / pp (D67, D84: needs a new basis without a difficulty rating,
D206), edit mode (D82), page view (D08), beat tracking (D155).

## Build order (D223: thin slice first)

Each step ends usable and tested (unit tests, self-test screenshots).

1. **Play hand mode + judging + live view.**
2. **Results screen** (for timed runs and Wait runs, D232).
3. **Run history:** runs.csv, personal bests, song select's details panel, the history screen with graphs;
   practice time log.
4. **Calibration wizard** and the offsets in Settings.

## To propose to the owner when the step is built

- What "mode" means for personal bests now: which hands are on Play (right, left, both)?
- The step 1 choices PV191–PV198 (ornament windows, the live view's look and place).
- runs.csv columns; what counts as practice time (only while running, an idle cutoff?).
- Calibration: number of taps, outliers, where the wizard is reached.

## Status

- **Run setup built (2026-11-25, D224–D247):** set up in song select's panel (hands, tempo, metronome, rubato, bars
  on a sheet preview, segments), then the play screen plays the bars once after a silent lead-in, showing only them;
  Retry, the reduced bar, piano volume, the progress percentage, symbol info while paused; the preview scrolls at
  its edges while marking, no minimap (D248, D249). PV170–PV190.
- **Step 1 built (2026-11-26, D250–D253):** the Play hand mode (never with Wait), judging per note at the written
  positions with the D211/D250 windows, wrong notes, ornaments leniently, the live view (tinted notes, labels,
  hit-error bar, combo, accuracy). PV191–PV198. Left from step 1: pedal judging (D54), and for ornaments (D71)
  checking that a trill keeps alternating and an arpeggio's order.
- **Step 2 built (2026-11-26, D254–D257):** the results screen for timed and Wait runs: grade, accuracy, counts,
  timing histogram, accuracy per bar, weak spots with Practise; judgement colours re-picked for colour-blind
  players. PV199–PV206. The ± against the personal best comes with step 3.
- **Step 3 built (2026-11-26, D258–D261):** runs.csv and practice.csv written, personal bests (± on the results),
  song select's best and last runs, the history screen with accuracy and tempo charts. PV207–PV211.
- **Step 4 built (2026-11-26, D262–D263):** the calibration wizard in Settings → Timing (click, then flash; Save),
  the visual offset applied to the sheet. PV212–PV215.
- **Milestone 3 is built** (pending the owner's review). Left from step 1: pedal judging (D54), and for ornaments
  (D71) checking that a trill keeps alternating and an arpeggio's order. The provisional choices PV164–PV215 are
  open for review.

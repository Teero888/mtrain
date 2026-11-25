# Milestone 3 plan: statistics (D205, D208–D223)

Decided 2026-11-25 in rounds 45–49 of `DECISIONS.md`. This file is the working plan; decisions stay in
DECISIONS.md, small choices made while building go to PROVISIONAL.md for review.

## Goal

Play pieces **scored**: your notes are judged in tempo, a **results screen** sums up each run, and a **run history**
keeps every finished run, shown in song select and on a history screen per piece (D205).

Before milestone 3 (done 2026-11-25): the count-in is gone (D204), the blocks-view action too (D207), and the
control bar opens with Enter for the keyboard (D212–D215).

## What is in it

- **Play hand mode (D208):** a fourth mode per hand next to Wait / Listen / Muted. The music runs in tempo and never
  waits; that hand's notes are judged. A run is scored when at least one hand is on Play and no hand waits.
- **Judging** as decided: osu!-style timing per note (D11, D27), one fixed set of windows (D211: Perfect ±35 ms,
  Great ±70, Good ±120, Miss beyond ±180), accuracy from the continuous curve (D51, D63: 100 % within ±15 ms, 0 % at
  ±180 ms), judgement labels and combo (D52; misses and wrong notes break it), pedal judged with doubled windows
  (D54), ornaments judged leniently (D71).
- **Live view (D219):** judgement pop-ups at the notes, a hit-error bar, combo and accuracy, noteheads tinted by
  their judgement once played.
- **Runs:** with a loop or segment each pass is a run (D216, a short result per pass); runs left before their end
  aren't recorded (D217); changing tempo, a hand mode or rubato mid-run ends that run's scoring (D220).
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
2. **Results screen**, including the short result per loop pass.
3. **Run history:** runs.csv, personal bests, song select's details panel, the history screen with graphs;
   practice time log.
4. **Calibration wizard** and the offsets in Settings.

## To propose to the owner when the step is built

- A Play hand's notes outside the keyboard's range (D196): played for you and not judged?
- What "mode" means for personal bests now: which hands are on Play (right, left, both)?
- Look and place of the pop-ups, hit-error bar, combo/accuracy; the per-pass result.
- Wrong and extra notes: which hand a wrong key counts against; a key struck twice; keys held over from earlier.
- runs.csv columns; what counts as practice time (only while running, an idle cutoff?).
- Calibration: number of taps, outliers, where the wizard is reached.

## Status

- **Next:** step 1.

# mtrain: planning and decision record

This is the **single source of truth** for what mtrain is and how it is built.
It was written for future AI agents (and humans) starting without any chat history.

- Planning session: **2026-11-23**. Decisions were made by the project owner (GitHub: Teero888)
  through multiple-choice rounds. "(rec)" marks the option the assistant recommended.
  Rounds 1–12 produced D01–D48; the follow-up proposals P01–P12 were decided the same day in
  rounds 13–16 (D49–D62).
- Status of the whole project at the time of writing: `c3c init` skeleton + hello world, one commit
  (`30d3208 Initial commit`, made by the owner). No application code yet.

---

## 0. Rules for anyone working on mtrain (read first)

1. **The owner decides every design and technology choice.** Their words: *"i want to be part of every
   decision made"* and *"ask me questions until you are 100% sure what to build and how to build it"*.
   Never pick a default silently. Offer options with a recommendation, wait for the answer, then record it
   here (section 3 log format: question, options, choice, date).
2. **Never change a decided item without asking.** If something decided turns out to be a problem, explain
   it and ask.
3. **Git:** commit or push only when the owner asks. Commits are authored by the owner alone: **no
   `Co-Authored-By` trailer, no "Generated with ..." or any AI attribution** in commits or PRs.
4. **sudo needs the owner's password.** Hand them `sudo pacman ...` / `paru ...` commands to run themselves.
5. **Shell is zsh:** unquoted variables are not word-split, and unmatched globs are errors (quote patterns
   like `--include='*.rs'`).
6. Pending items in section 4 are **not decided**. Ask before relying on them.

---

## 1. Vision (owner's words)

> The plan is basically a modern "game-like" software where you can track your progress. the application
> should have a similar style to osu!. We need both a fleshed out music sheet mode where we can train
> individual parts over and over again and also the falling blocks visualization. basically we want 2
> visualization modes: the sheet music and the falling blocks. We need to be able to import any midi file
> and all keybindings that exist will need to be able to bound to midi keys too, not just the keyboard.

Background: the owner is a piano beginner who wants to **learn classical pieces**. They tried Neothesia,
PianoBooster, Midiano, Sightread and similar trainers and rejected them all, hence building their own.

---

## 2. Decision summary

| # | Area | Decision |
|---|---|---|
| D01 | Platforms | Linux first; use only portable libraries/abstractions so Windows/macOS ports are cheap later |
| D02 | Graphics | **Own renderer** on **GLFW** (no raylib/SDL) |
| D03 | Sound | **Built-in FluidSynth** (libfluidsynth) **+ optional MIDI out** to an external synth |
| D04 | Notation source | **MIDI and MusicXML.** MIDI → auto-generated (approximate) notation; MusicXML → exact notation |
| D05 | GPU API | **OpenGL 3.3 core** |
| D06 | Text / music glyphs | **stb_truetype**, single-channel **SDF** atlases generated at startup (no extra deps) |
| D07 | MIDI I/O | **Own ALSA sequencer layer** behind a platform-neutral interface |
| D08 | Sheet layout | **Both, switchable:** horizontal scroll *and* page view with cursor |
| D09 | Engraving | **Own engraver in C3** (no Verovio) |
| D10 | Play modes | **Wait, Realtime scored, Listen/autoplay, Rhythm-only, Segmented runs** (see 3.10) |
| D11 | Scoring (realtime) | **osu!-style timing judgement** (no dynamics/release judging) |
| D12 | Practice tools | **Loop bar range, Saved sections with own stats, Tempo ramp, Hands separately** |
| D13 | Progress tracking | **Run history + graphs, Weak-spot heatmap, Practice time & streaks, Mastery/levels** |
| D14 | Storage | **Plain text files** (no SQLite) |
| D15 | Library | **Import into own library** (osu!-style, hash-keyed copies) |
| D16 | MIDI binding clash | **Anything, anywhere:** any MIDI message bindable at any time; a bound piano key never counts as a played note |
| D17 | Look | **One built-in osu!-like theme, configurable colours** (no skin system) |
| D18 | Key range shown | **Fit to piece/segment**; notes outside the configured physical keyboard range are marked |
| D19 | Latency | **Calibration wizard + manual ms offset** |
| D20 | Timing aids | **Metronome, Count-in, Live timing feedback.** No visual beat pulse |
| D21 | Audio output | **miniaudio**; mtrain mixes FluidSynth + metronome + UI sounds itself |
| D22 | File syntax | **INI** (settings, bindings, per-piece data) **+ append-only CSV** (run history) |
| D23 | Hands for MIDI | **Auto + editable:** tracks/channels if present, else pitch/voice-continuity split; manual reassignment saved per piece |
| D24 | MIDI → sheet | **Own converter + manual fixes** (edit mode, corrections saved per piece) |
| D25 | Piece model | **One file = one piece** (no MIDI+MusicXML linking) |
| D26 | Tempo | **Steady by default, rubato optional** (per-piece toggle for the file's tempo map) |
| D27 | Chord / wrong-note judging | **Per note; wrong notes = miss and break combo** |
| D28 | Wait-mode advance | **All chord notes held down together** (any order); wrong notes shown red, never block |
| D29 | UI toolkit | **Own immediate-mode UI + Dear ImGui developer overlay** |
| D30 | Frame pacing | **VSync off by default; FPS capped by default at monitor refresh rate + 100** |
| D31 | Third-party code | **Committed into the repo** (`lib/`) with licences; GLFW, FluidSynth, ALSA linked from the system |
| D32 | UI font | **Nunito** |
| D33 | Notation v1 scope | Basics **+ voices & tuplets + grace notes & ornaments + expression marks + ottava, cross-staff, fingering** |
| D34 | Music font | **Bravura** (SMuFL) |
| D35 | Sustain pedal | **Shown and judged** against the score's pedal marks |
| D36 | Testing | **C3 unit tests + layout snapshot tests** |
| D37 | Dear ImGui build | **Debug builds only** (imgui + cimgui compiled to a static lib by a script) |
| D38 | Replays | **"Save replay" button on the results screen**; nothing kept unless chosen; personal bests can be auto-saved (setting) |
| D39 | Repeats / jumps | **Followed** (repeat signs, voltas, D.C., D.S., Coda) |
| D40 | First milestone | **All foundations first**, before any play mode |
| D41 | Licence | **AGPL-3.0**; variant **AGPL-3.0-only** (D49) |
| D42 | Data location | **XDG:** `~/.config/mtrain`, `~/.local/share/mtrain` |
| D43 | UI language | **English, translatable later** (all strings through a lookup table) |
| D44 | Hit windows | **Difficulty slider, medium default:** Perfect ±35 ms, Great ±70, Good ±120, Miss beyond ±180; windows saved with each run |
| D45 | Mastery definition | **Best grade only:** mastery = best grade (SS/S/A/...) at full tempo |
| D46 | Master clock | **Audio clock** |
| D47 | Threads | **Main + audio + MIDI** (+ short-lived import workers) |
| D48 | Language & project | **C3** (c3c 0.8.6), project `mtrain` at `~/software/mtrain`, git |
| D49 | Licence variant | **AGPL-3.0-only** (SPDX text in `LICENSE`) |
| D50 | Window modes | **Windowed + borderless fullscreen**; no exclusive fullscreen |
| D51 | Accuracy % and grades | **Continuous timing error**, curve **plateau + linear**: 100 % within ±15 ms, falling linearly to 0 % at the Miss boundary (±180 ms at medium); the curve scales with the difficulty slider. Wrong notes score 0 %. Grades: **SS 100 %, S ≥ 95 %, A ≥ 90 %, B ≥ 80 %, C ≥ 70 %, D below** |
| D52 | Judgement labels | **Kept:** Perfect/Great/Good/Miss pop up per note (windows from D44) as feedback and decide combo; **Miss and wrong notes break combo**. Accuracy % comes only from the D51 curve |
| D53 | Tempo ramp | **Adaptive both ways:** start 70 %, +2.5 % after 3 runs in a row with ≥ 95 % accuracy, −5 % after 2 runs in a row below 85 %. Lower and upper limits **configurable** (globally and per segment), defaults **40 %–100 %** |
| D54 | Pedal judging | Pedal down/up windows **2× the note windows**; counts toward accuracy; **never breaks combo** |
| D55 | Replay file format | **Plain-text CSV:** header (piece hash, segment, mode, tempo, offsets) + one line per input event (song-timeline µs, raw MIDI bytes); export to `.mid` on demand |
| D56 | Auto-save PB replays | **On by default** (setting). A personal best is per piece/segment, mode and tempo |
| D57 | Sounds | No SoundFont in the repo; a setting points to an `.sf2`, default Salamander if found, else FluidR3/freepats. Metronome click **synthesized in code**. Synthesized UI sounds (menu clicks, hit feedback, combo break) **on by default** |
| D58 | Default keyboard bindings | Space play/pause · Esc pause menu/back · R restart run/segment · ← previous segment · → next segment · ↑ tempo +5 % · ↓ tempo −5 % · Tab switch view (sheet ↔ blocks) · 1/2/3 left/right/both hands · L loop on/off · M metronome on/off · F12 debug overlay (debug builds). **No MIDI bindings by default** |
| D59 | Source layout | **Feature folders** in `src/` (see round 15); `test/` mirrors `src/` |
| D60 | Milestone 1 order | **Visual first:** (a) window + GL 3.3 renderer + frame limiter → (b) SDF text (Nunito, Bravura) → (c) own UI + ImGui debug overlay → (d) ALSA MIDI + event monitor screen → (e) miniaudio + FluidSynth + metronome → (f) storage (INI/CSV), XDG paths, string table → (g) bindings + binding editor screen → (h) MIDI/MusicXML import into the score model. **Done** = every part works through debug/test screens and has unit tests; no play modes |
| D61 | HiDPI | **Monitor content scale × a manual UI-scale multiplier** (setting, e.g. 90 %–150 %) |
| D62 | Wait-mode stats | **Not scored:** no score, no run-history entry, no replay; only practice time is recorded |

---

## 3. Decision log (questions, options offered, choice)

Options are listed as offered; the chosen one is **bold**. Option descriptions are condensed.

### Round 0: project setup (before the rounds)
- Language **C3**, project name **mtrain**, location **`~/software/mtrain`**, **git**. Owner ran
  `c3c init` (standard layout: `project.json`, `src/main.c3`, `lib/`, `docs/`, `scripts/`, `test/`,
  `resources/`, `build/` git-ignored) and made the initial commit. Compiler: Arch package `c3c` 0.8.6 (extra).

### Round 1
- **D01 Platforms:** **Linux first, portable libs (rec)** · Linux only (ALSA/PipeWire directly) ·
  Cross-platform from day one.
- **D02 Graphics/window framework:** raylib 6 (rec) · SDL3 + SDL3_ttf ·
  **Own renderer (OpenGL/Vulkan on GLFW)**.
- **D03 Sound:** **Built-in FluidSynth + optional MIDI out (rec)** · Built-in FluidSynth only · MIDI out only.
- **D04 Notation source:** **MIDI + MusicXML (rec)** · MIDI only · MusicXML only for sheet mode.

### Round 2
- **D05 GPU API:** **OpenGL 3.3 core (rec)** · OpenGL 4.6 with DSA (no macOS) · Vulkan.
- **D06 Text/glyphs:** MSDF atlas built offline with msdf-atlas-gen (rec) · FreeType at runtime ·
  **stb_truetype SDF (no dependencies)**. Note: single-channel SDF rounds sharp corners at large sizes;
  accepted.
- **D07 MIDI library:** PortMidi (rec) · **Own ALSA sequencer layer** (instant hot-plug, precise
  timestamps, an `mtrain` port other apps can see; Windows/macOS backends later behind the same interface) ·
  RtMidi (C API).
- **D08 Sheet layout:** Horizontal scroll (rec) · Page view with cursor · **Both, switchable** (could build
  scroll first, page later; build order not decided).

### Round 3
- **D09 Engraver:** **Own engraver in C3 (rec)**: parse MusicXML into our own score model and place glyphs
  ourselves for both layouts · Verovio library · Hybrid (own scroll + Verovio page).
- **D10 Play modes (multi-select):** **Wait mode** · **Realtime scored mode** · **Listen/autoplay** ·
  **Rhythm-only mode** (timing judged, any key counts) · plus the owner's own answer, verbatim:
  > "segmented runs where you select a segment that you can practice over and over again and you should be
  > able to bind keys to move to different sections of a piece so you can practice it, those should also be
  > saved per piece you play"
- **D11 Scoring:** **osu!-style timing (rec)**: Perfect/Great/Good/Miss by ms early/late, wrong extra notes
  penalised, accuracy %, combo, grade SS/S/A/B/C/D per run · osu!-style + dynamics & release ·
  Simple correctness.
- **D12 Practice tools (multi-select):** **Loop a bar range** (with count-in before each pass) ·
  **Saved sections with own stats** (named per piece, own scores and history) · **Tempo ramp** (start slow,
  speed up automatically after N clean runs) · **Hands separately** (other hand auto-played, muted, or shown
  greyed out). *Saved sections and D10's segmented runs are treated as the same feature.*

### Round 4 (asked twice; the first prompt was declined by accident)
- **D13 Progress (multi-select):** **Run history + graphs** (piece, segment, mode, tempo %, accuracy, grade,
  date; graphs per piece and segment) · **Weak-spot heatmap** (most-missed bars/notes coloured on sheet and
  blocks) · **Practice time & streaks** (daily/weekly time, day streaks, dashboard) · **Mastery / levels**
  (per segment and piece; overall player level/XP like osu! ranks).
- **D14 Storage:** SQLite (rec) · **Plain text files** · Own binary format.
- **D15 Library:** Watched folders (rec) · **Import into own library** (copy into mtrain's songs folder,
  hash-keyed) · Both.
- **D16 MIDI bindings vs playing:** Controls anytime, piano keys only in menus (rec) · **Anything, anywhere**
  · Modifier layer. Bindings store device + channel + message.

### Round 5
- **D17 Skins:** **Built-in theme, configurable colours (rec)** · Full skin system · Theme now, skins later.
- **D18 Key range:** **Fit to piece/segment (rec)** · Always 88 keys · Your 49 keys + octave hints.
- **D19 Latency:** **Calibration wizard + manual offset (rec)** (play along to a click for ~30 s, average
  offset saved, adjustable in ms) · Manual offset only · No correction.
- **D20 Timing aids (multi-select):** **Metronome click** (accented downbeat, volume adjustable, follows
  tempo changes) · **Count-in** · Visual beat pulse *(not chosen)* · **Live timing feedback** (early/late per
  note, e.g. ms values or an osu!-style hit-error bar).

### Round 6
- **D21 Audio out:** **miniaudio, we mix (rec)** (single-header C; pull samples from FluidSynth, mix
  metronome/UI sounds, sample-accurate) · FluidSynth's own driver · Own PipeWire/ALSA layer.
- **D22 File syntax:** **INI + CSV logs (rec)** · JSON everywhere · Own text format.
  The C3 stdlib already has `std::encoding::ini` and `std::encoding::csv`.
- **D23 Hands for MIDI:** **Auto + editable (rec)** · Pick tracks manually · Pitch split only.
  (MusicXML: upper staff = right hand, lower staff = left hand.)
- **D24 MIDI → sheet:** **Own converter + manual fixes (rec)**: quantize to beat grid, spell from key
  signature, infer voices; edit mode for spelling/rhythm/voices, saved per piece · Own converter, no
  editing · MuseScore CLI at import.

### Round 7
- **D25 Piece model:** **One file = one piece (rec)** · Link MIDI + MusicXML (note-by-note alignment).
- **D26 Tempo:** **Steady by default, rubato optional (rec)**: steady tempo from the score at the chosen
  speed %; per-piece toggle to use the file's original tempo changes · Always follow the file · Always steady.
- **D27 Judging:** **Per note, wrong notes break combo (rec)**: every chord note judged on its own timing;
  an extra wrong note = miss + combo break, like osu!mania · Chords as one unit · Per note, wrong notes ignored.
- **D28 Wait mode:** **All chord notes held together (rec)** · Notes collected over time · Strict.

### Round 8
- **D29 UI toolkit:** Own immediate-mode UI (rec) · microui · **Own UI + Dear ImGui debug** (own UI for
  everything user-facing; Dear ImGui via its C wrapper cimgui as developer overlay).
- **D30 Frame pacing:** options offered: VSync default, uncapped optional (rec) · Uncapped by default ·
  VSync always. **Owner's own answer, verbatim:**
  > "vsync should always be disabled by default but the FPS should be capped by default at monitors
  > refreshrate + 100"

  Judging uses MIDI timestamps, not frames, so frame pacing only affects visual latency.
- **D31 Dependencies:** **Commit into the repo (rec)** · Fetch script · Git submodules.
- **D32 UI font:** **Nunito (rec)** · Inter · Exo 2.

### Round 9
- **D33 Notation v1 (multi-select; basics always included: notes, rests, accidentals, clefs, key/time
  signatures, beams, ties, dots, barlines):** **Voices + tuplets** · **Grace notes & ornaments** (grace
  notes, trills, turns, mordents, arpeggio marks; need special timing rules for judging) · **Expression
  marks** (dynamics, articulations, slurs, pedal marks, tempo text) · **Ottava, cross-staff, fingering**.
- **D34 Music font:** **Bravura (rec)** · Leland · Petaluma.
- **D35 Pedal:** Show, don't judge (rec) · **Judge it too** (pedal presses/releases judged against the
  score's pedal marks; only where the file contains pedal data) · Sound only.
- **D36 Testing:** **Unit + layout snapshot tests (rec)** (`c3c test` for parsers, MIDI→score conversion,
  judging, timing; snapshot tests dump engraving positions as text and compare) · Unit tests only · Manual.

### Round 10
- **D37 Dear ImGui:** **Debug builds only (rec)** (build script compiles imgui + cimgui to a static library,
  linked only by the debug target; release builds have no C++ runtime) · Always included, hidden.
- **D38 Replays (part 1):** options: Every run, auto-pruned (rec) · Best runs only · No replays.
  **Owner's own answer, verbatim:**
  > "this should be configurable by the user so they can choose what to save and what not."

  See D38 part 2 in round 11.
- **D39 Repeats:** **Follow them (rec)**: playback and judging follow the real playing order; page view shows
  the score as printed with the cursor jumping back; scroll view and falling blocks show playing order
  (repeated parts appear twice) · Unroll everything · Ignore repeats.
- **D40 Milestone 1:** Falling blocks first (rec) · Sheet mode first · **All foundations first** (renderer,
  UI toolkit, storage, bindings, library and import all finished before any play mode).

### Round 11
- **D41 Licence:** options: MIT · GPL-3.0 · No licence for now. **Owner's own answer:**
  "we want to use AGPL-3.0". Variant decided in round 13: **AGPL-3.0-only** (D49); `LICENSE` holds the
  SPDX text copied from `/usr/share/licenses/spdx/AGPL-3.0-only.txt`.
- **D42 Data dir:** **XDG standard dirs (rec)** · One folder `~/.mtrain` · Portable next to the binary.
- **D43 UI language:** English only (rec) · **English, translatable later**.
- **D38 Replays (part 2):** Global policy + per-piece override (rec) · Global policy only ·
  **Ask after each run**: "The results screen has a 'save replay' button; nothing is kept unless you choose it
  (bests can be auto-saved)." Auto-saving personal bests is a user setting, **on by default** (D56, round 14).

### Round 12
- **D44 Hit windows:** **Difficulty slider, medium default (rec)**: osu!-style "overall difficulty" scales
  all windows; default Perfect ±35 ms, Great ±70, Good ±120, Miss beyond ±180; saved with each run so scores
  stay comparable · Fixed tight (±25/50/90/140) · Fixed lenient (±50/100/160/240).
- **D45 Mastery:** Thresholds on different days with decay (rec) · Accuracy + tempo thresholds ·
  **Best grade only**: mastery = best grade (SS/S/A/...) at full tempo.
- **D46 Master clock:** **Audio clock (rec)**: song position = samples actually sent to the sound card;
  ALSA MIDI timestamps converted onto that timeline minus the calibrated offset · System monotonic clock.
- **D47 Threads:** **Main + audio + MIDI (rec)**: main thread = window, input, logic, UI, rendering; audio
  callback = FluidSynth + metronome mixing; MIDI thread = reads ALSA, timestamps events into a lock-free
  queue; short-lived workers for importing · Separate render thread.

### Round 13 (pending proposals P01–P04)
- **D49 (P01) Licence variant:** AGPL-3.0-or-later (rec) · **AGPL-3.0-only**.
- **D50 (P02) Window modes:** **Windowed + borderless fullscreen (rec)** · Also exclusive fullscreen ·
  Borderless fullscreen only.
- **D51 (P03) Accuracy and grades:** osu!mania-like weights (rec): Perfect 100 / Great 67 / Good 33 / Miss 0 %,
  grades SS 100, S ≥ 95, A ≥ 90, B ≥ 80, C ≥ 70, D below · Stricter: weights 100/50/20/0, grades SS 100,
  S ≥ 98, A ≥ 94, B ≥ 88, C ≥ 80 · **Continuous timing error**: each note scores by its exact ms error on a
  smooth curve (10 ms beats 30 ms even inside "Perfect"), **same grade thresholds as the osu!mania-like
  option**. Curve shape decided in round 16.
- **D53 (P04) Tempo ramp:** 60 % start, +5 % after 3 clean runs (rec) · Faster: 50 % start, +10 % after 2 ·
  **Adaptive both ways**: start 70 %, +2.5 % after 3 clean runs (≥ 95 %), −5 % after 2 runs in a row
  below 85 %. Limits decided in round 16.

### Round 14 (P05–P07)
- **D54 (P05) Pedal judging:** **Wider windows, no combo break (rec)** (2× note windows, counts toward
  accuracy) · Same as notes (breaks combo) · Separate pedal score.
- **D55 (P06) Replay file:** **Plain-text CSV (rec)** · Standard MIDI file + INI sidecar · Own compact text format.
- **D56 (P06b) Auto-save personal-best replays:** **On by default (rec)** · Off by default.
- **D57 (P07) Sounds:** System SF2, synthesized click, UI sounds off (rec) · **Same, UI sounds on** (menu
  clicks, hit feedback, combo-break sound on by default for the osu! feel) · Bundle a small piano SF2.

### Round 15 (P08–P11)
- **D58 (P08) Default keyboard bindings:** **Proposed set (rec)** (list in D58) · Proposed set + first-start
  MIDI binding wizard · osu!-flavoured set (backtick quick retry, Esc pause menu Continue/Retry/Quit).
- **D59 (P09) Source layout:** **Feature folders (rec)** · Layered (`platform/`, `engine/`, `core/`, `app/`) ·
  Flat, split later. Chosen layout:
  ```
  src/
    app/      main loop, screens
    gfx/      GL renderer, shaders, SDF text
    ui/       immediate-mode UI
    midi/     interface + ALSA backend
    audio/    miniaudio, mixer, FluidSynth, metronome
    score/    score model
    import/   MIDI, MusicXML, MIDI->score
    engrave/  scroll + page layout
    play/     modes, judging, clock, segments
    store/    INI, CSV, XDG paths
    library/  import, hashing, songs
    bind/     bindings
    i18n/     string table
    stats/    history, mastery, heatmap
  ```
- **D60 (P10) Milestone 1 order:** **Visual first (rec)** (order in D60) · Data first (storage, score model and
  import before graphics) · Thin slices (minimal version of everything wired end to end, then deepen).
- **D61 (P11) HiDPI:** **Auto + manual multiplier (rec)** · Auto only · Manual only.

### Round 16 (P12 + follow-ups)
- **D62 (P12) Wait-mode stats:** Accuracy + time, saved (rec) · Plus hesitation per chord (feeds heatmap) ·
  **Not scored** ("Wait mode is pure learning: no score, nothing saved except practice time").
- **D51 follow-up, curve shape:** **Plateau + linear (rec)**: 100 % within ±15 ms (absorbs USB/MIDI jitter
  and natural chord spread), straight line to 0 % at the Miss boundary · Linear from 0 ms · Smooth bell curve.
  The question stated the values are for medium difficulty and **the curve scales with the difficulty slider**.
- **D52 follow-up, labels:** **Keep labels (rec)**: labels pop up per note and decide combo (Miss and wrong
  notes break combo); accuracy % from the curve · No labels, ms only.
- **D53 follow-up, ramp limits:** options offered: 40–100 % (rec) · 40–120 % · 10–100 %.
  **Owner's own answer, verbatim:** "the low and high should be configurable". Follow-up question on the
  defaults: **40 % – 100 % (rec)** · 40 % – 120 % · 10 % – 100 %. Limits are configurable globally and per segment.

---

## 4. Pending proposals

None. All proposals from the planning session (P01–P12) were decided in rounds 13–16 (D49–D62).

### Not yet discussed at all (raise these before building the affected part)
- Player level / XP formula (D13 mentions osu!-like overall level).
- Hands separately: default behaviour of the other hand (auto-played / muted / greyed) and whether it is per segment.
- Weak-spot heatmap metric (miss rate? timing error? per note or per bar? decay over time?).
- Segment actions to bind beyond next/previous (jump to segment N? set start/end from current position?).
- Notation edit mode UX (MIDI→sheet corrections, hand reassignment).
- Calibration wizard procedure; results screen and song-select design; stats dashboard layout.
- Build details: GLFW binding (official C3 vendor `glfw`/`glfw34` vs own), OpenGL function loading
  (vendor `opengl` vs own loader), C++ compiler and script for cimgui, SDF atlas parameters.
- Grace-note / ornament judging rules (how trills and grace notes are timed and scored).
- Launchkey button support: what its transport buttons/pads actually send has not been captured yet.
- Rhythm-only mode scoring: whether it uses the D51 curve and D52 labels like realtime mode.
- Personal bests across difficulty settings: is a run at a harder hit-window setting comparable with,
  or ranked separately from, an easier one (windows are saved with each run, D44)?
- How "AGPL-3.0-only" is declared: the licence text is identical for both variants, so the "-only" lives in
  `SPDX-License-Identifier: AGPL-3.0-only` lines (in every source file? only README/project.json?).
- Whether the D51 ±15 ms plateau also scales with the difficulty slider (the round-16 question said the
  curve scales; confirm the plateau is part of that).

---

## 5. Environment and context (as of 2026-11-23)

### Owner's setup
- Arch Linux, zen kernel, **i3 on X11** (started from a tty via startx), terminal **alacritty**, launcher
  **dmenu** (`Mod+Shift+D`).
- Audio: **PipeWire 1.6** (pipewire-pulse, pipewire-jack, pipewire-alsa, wireplumber); owner is in the
  `realtime` group. Default output: Creative BT-L3 USB dongle.
- MIDI controller: **Novation Launchkey MK4 49** (49 keys, 4 octaves; semi-weighted, velocity-sensitive;
  16 RGB pads with polyphonic aftertouch; 8 endless encoders; 9 faders; transport buttons; sustain jack;
  5-pin MIDI out). ALSA client "Launchkey MK4 49" with port 0 **"Launchkey MK4 49 MIDI In"** (keys, channel 1)
  and port 1 **"Launchkey MK4 49 DAW In"**. Pads in drum mode are probably channel 10 (unverified).
- Sustain pedal: none at the moment. A racing-pedal bridge exists (`~/.local/bin/pedal-sustain`, systemd
  user service `pedal-sustain`, sends CC64 from ALSA port "Racing Pedal") but the wheel's controller board
  broke, so it currently idles.
- SoundFonts: `/usr/share/soundfonts/SalamanderGrandPiano-V3+20200602.sf2` (1.2 GB; in FluidSynth, gain 0.4
  gives about -6.7 dBFS peak on a loud 5-note chord; gain 1.0 clips), `/usr/share/soundfonts/freepats-general-midi.sf2`.
- Existing helper: `~/.local/bin/piano` (FluidSynth + Salamander, auto-connects to the Launchkey).

### Toolchain and libraries available
- **c3c 0.8.6** (`/usr/lib/c3c`). Relevant stdlib modules: `std::encoding::xml` (MusicXML),
  `std::compression::zip` / `inflate` (`.mxl`), `std::encoding::ini`, `std::encoding::csv`,
  `std::encoding::json`, `std::threads` (threads, pools, channels).
- Official C3 vendor libraries (`c3c vendor-fetch <name>`): glfw, glfw34, opengl, sqlite3, tinyfiledialogs,
  microui, raylib5/55/6, sdl2/sdl3(+image, ttf), vulkan, webgpu, tracy, curl, box2d, ...
- System packages present: glfw 3.5.1, fluidsynth 2.6.x (libfluidsynth), alsa-lib, sdl3, portmidi, sqlite,
  libsmf, clang, git, musescore 4.7.7 (`mscore` CLI), alsa-utils (`aconnect`, `aseqdump`), xdotool,
  python-rtmidi.

### Test material
- `~/midi/liz_rhap02.mid`: Liszt Hungarian Rhapsody No. 2, sequenced by Bernd Krueger (piano-midi.de);
  piano-midi.de files usually have separate right/left-hand tracks and encode rubato as tempo changes.
- `~/midi/liz_rhap15.mid`: Liszt Hungarian Rhapsody No. 15 (piano-midi.de).
- `~/downloads/Liszt - Hungarian Rhapsody No. 2.pdf`: 19-page scan (no text layer) of the original solo
  version in C♯ minor (scholarly edition, printed pp. 21–39, with Liszt's optional Schmalhausen/Raab cadenzas
  in footnotes). Useful as the reference for engraving and for OMR (Audiveris) experiments.
- The owner's keyboard has 49 keys; this piece spans almost the full 88-key range (motivation for D18).

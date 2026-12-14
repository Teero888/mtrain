# mtrain: planning and decision record

This is the **single source of truth** for what mtrain is and how it is built.
It was written for future AI agents (and humans) starting without any chat history.

- Planning session: **2026-11-23**. Decisions were made by the project owner (GitHub: Teero888)
  through multiple-choice rounds. "(rec)" marks the option the assistant recommended.
  Rounds 1–12 produced D01–D48; the follow-up proposals P01–P12 were decided the same day in
  rounds 13–16 (D49–D62); the "not yet discussed" items were decided in rounds 17–22 (D63–D86).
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
   **Commit messages are a few words on one line, no body** (e.g. `Add planning doc and AGPL license`).
4. **sudo needs the owner's password.** Hand them `sudo pacman ...` / `paru ...` commands to run themselves.
5. **Shell is zsh:** unquoted variables are not word-split, and unmatched globs are errors (quote patterns
   like `--include='*.rs'`).
6. Pending items in section 4 are **not decided**. Ask before relying on them.
7. **Current state:** milestone 1 is implemented, plus the follow-ups D87–D120 — see `planning/M1_STATUS.md`.
   Milestone 2 (D121–D142, D143–D177) is built; symbol info is D178–D186, colours and folders D187–D190, playback D191–D192, play screen D193–D194, key range D195–D202 — see `planning/M2_PLAN.md`.
   The owner declared milestone 2 complete (D203); bug fixes from it come along the way. Milestone 3 is statistics:
   judging, results screen and run history (D205), after removing the count-in (D204): D208–D211 and D216–D223,
   plan in `planning/M3_PLAN.md`; the keyboard control bar is D212–D215; the play screen's redesign into set up, then
   play it through is D224–D239, with the setup in song select D240–D249 (built); judging rules D250–D253
   (step 1 built), the results screen D254–D257 (step 2 built), the run history D258–D261 (step 3 built), the calibration
   wizard D262–D263 (step 4 built): milestone 3 is built. Speed in Wait runs and the one history chart are
   D264–D267 (built); keeping the monitor on is D268 (built); the chart's tempo colour
   and axis D269 (built); what a Wait run times and how it plays is D272–D274 (built);
   playtime and attempts are D275–D280 (built); the German translation is
   D281–D285 (built). The Android port (D323–D338): desktop moved from GLFW to SDL3 behind mtrain's own layer (built); the Android build (scripts/android/build.sh) and its choices are PV272–PV289; it runs on the owner's phone (round 78, D339). 32-bit ARM (armeabi-v7a) is D367–D372 (round 86): every build uses the c3c fork with the android-arm target (git@github.com:Teero888/c3c.git, branch android-arm), see PV342–PV347. Sight-reading as a scrolling row of notes is D373–D379 (round 87, built; PV349–PV358); its Listen mode D380–D386
   and the Size slider D387, the note heard let go at a key D388 (round 88, built; PV359–PV365).
   The file name on song select's piece cards is D389 (round 89, built; PV366–PV368).
   osu!'s judgement colours are D390 and sight-reading's speed in them D391 (round 90, built; PV369).
   The playhead through the middle of the noteheads is D392, silent keys in the calibration wizard D393 (round 91, built; PV370–PV372).
   Hidden notes in sight-reading are D397–D401 (round 92, built; PV373–PV376).
   Space for song select's preview is D402 (round 93, built; PV377–PV379).
   Choices made without asking are logged in `planning/PROVISIONAL.md`; they are **not** decisions until the
   owner confirms them. PV01–PV69 were reviewed in round 27 (confirmed ones count as decisions, their details
   stay in PROVISIONAL.md; changed ones became D114–D119).

---

## 1. Vision (owner's words)

> The plan is basically a modern "game-like" software where you can track your progress. the application
> should have a similar style to osu!. We need both a fleshed out music sheet mode where we can train
> individual parts over and over again and also the falling blocks visualization. basically we want 2
> visualization modes: the sheet music and the falling blocks. We need to be able to import any midi file
> and all keybindings that exist will need to be able to bound to midi keys too, not just the keyboard.

Later change (D207, 2026-11-25): **there will be no falling-blocks visualization**; the sheet music is the only view.

Background: the owner is a piano beginner who wants to **learn classical pieces**. They tried Neothesia,
PianoBooster, Midiano, Sightread and similar trainers and rejected them all, hence building their own.

---

## 2. Decision summary

| # | Area | Decision |
|---|---|---|
| D01 | Platforms | Linux first; use only portable libraries/abstractions so Windows/macOS ports are cheap later |
| D02 | Graphics | **Own renderer** on **GLFW** (no raylib/SDL); the platform layer is **SDL3** since D324 |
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
| D19 | Latency | **Calibration wizard + manual ms offset** (both in milestone 3, D210) |
| D20 | Timing aids | **Metronome, Count-in, Live timing feedback.** No visual beat pulse (count-in removed by D204) |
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
| D31 | Third-party code | **Committed into the repo** (`lib/`) with licences; GLFW, FluidSynth, ALSA linked from the system (SDL3 instead of GLFW since D324) |
| D32 | UI font | **Nunito** |
| D33 | Notation v1 scope | Basics **+ voices & tuplets + grace notes & ornaments + expression marks + ottava, cross-staff, fingering** |
| D34 | Music font | ~~Bravura~~ (SMuFL) → **Leland**, see D148 |
| D35 | Sustain pedal | **Shown and judged** against the score's pedal marks |
| D36 | Testing | **C3 unit tests + layout snapshot tests** |
| D37 | Dear ImGui build | **Debug builds only** (imgui + cimgui compiled to a static lib by a script) |
| D38 | Replays | **"Save replay" button on the results screen**; nothing kept unless chosen; personal bests can be auto-saved (setting) |
| D39 | Repeats / jumps | **Followed** (repeat signs, voltas, D.C., D.S., Coda) |
| D40 | First milestone | **All foundations first**, before any play mode |
| D41 | Licence | **AGPL-3.0**; variant **AGPL-3.0-only** (D49) |
| D42 | Data location | **XDG:** `~/.config/mtrain`, `~/.local/share/mtrain` |
| D43 | UI language | **English, translatable later** (all strings through a lookup table) |
| D44 | Hit windows | **Difficulty slider, medium default:** Perfect ±35 ms, Great ±70, Good ±120, Miss beyond ±180; windows saved with each run (**no slider: fixed medium windows, D211**) |
| D45 | Mastery definition | **Best grade only:** mastery = best grade (SS/S/A/...) at full tempo |
| D46 | Master clock | **Audio clock** |
| D47 | Threads | **Main + audio + MIDI** (+ short-lived import workers) |
| D48 | Language & project | **C3** (c3c 0.8.6), project `mtrain` at `~/software/mtrain`, git |
| D49 | Licence variant | **AGPL-3.0-only** (SPDX text in `LICENSE`) |
| D50 | Window modes | **Windowed + borderless fullscreen**; no exclusive fullscreen |
| D51 | Accuracy % and grades | **Continuous timing error**, curve **plateau + linear**: 100 % within ±15 ms, falling linearly to 0 % at the Miss boundary (±180 ms at medium); the slope/Miss boundary scales with the difficulty slider, the ±15 ms plateau is fixed (D63). Wrong notes score 0 %. Grades: **SS 100 %, S ≥ 95 %, A ≥ 90 %, B ≥ 80 %, C ≥ 70 %, D below** (no slider since D211: always ±180 ms) |
| D52 | Judgement labels | **Kept:** Perfect/Great/Good/Miss pop up per note (windows from D44) as feedback and decide combo; **Miss and wrong notes break combo**. Accuracy % comes only from the D51 curve |
| D53 | Tempo ramp | **Adaptive both ways:** start 70 %, +2.5 % after 3 runs in a row with ≥ 95 % accuracy, −5 % after 2 runs in a row below 85 %. Lower and upper limits **configurable** (globally and per segment), defaults **40 %–100 %** |
| D54 | Pedal judging | Pedal down/up windows **2× the note windows**; counts toward accuracy; **never breaks combo** |
| D55 | Replay file format | **Plain-text CSV:** header (piece hash, segment, mode, tempo, offsets) + one line per input event (song-timeline µs, raw MIDI bytes); export to `.mid` on demand |
| D56 | Auto-save PB replays | **On by default** (setting). A personal best is per piece/segment, mode and tempo |
| D57 | Sounds | No SoundFont in the repo; a setting points to an `.sf2`, default Salamander if found, else FluidR3/freepats. Metronome click **synthesized in code**. Synthesized UI sounds (menu clicks, hit feedback, combo break) **on by default** |
| D58 | Default keyboard bindings | Space play/pause · Esc pause menu/back · R restart run/segment · ← previous segment · → next segment · ↑ tempo +5 % · ↓ tempo −5 % · Tab switch view (sheet ↔ blocks; dropped, no blocks view, D207) · H cycle hands left → right → both (originally 1/2/3; changed by D86) · L loop on/off · M metronome on/off · F12 debug overlay (debug builds). **No MIDI bindings by default** |
| D59 | Source layout | **Feature folders** in `src/` (see round 15); `test/` mirrors `src/` |
| D60 | Milestone 1 order | **Visual first:** (a) window + GL 3.3 renderer + frame limiter → (b) SDF text (Nunito, Bravura) → (c) own UI + ImGui debug overlay → (d) ALSA MIDI + event monitor screen → (e) miniaudio + FluidSynth + metronome → (f) storage (INI/CSV), XDG paths, string table → (g) bindings + binding editor screen → (h) MIDI/MusicXML import into the score model. **Done** = every part works through debug/test screens and has unit tests; no play modes |
| D61 | HiDPI | **Monitor content scale × a manual UI-scale multiplier** (setting, e.g. 90 %–150 %) |
| D62 | Wait-mode stats | **Not scored:** no score, no run-history entry, no replay; only practice time is recorded (changed by D232: rated for correctness) |
| D63 | Accuracy plateau | The **±15 ms** full-score zone is **fixed**; only the slope/Miss boundary scales with difficulty (nothing scales since D211) |
| D64 | Rhythm-only scoring | **One hit per onset** (single note or chord start needs one press, any key), judged with the D51 curve and D52 labels; extra presses ignored |
| D65 | Personal bests | **Separate per difficulty setting** (per piece/segment, mode, tempo **and** difficulty) (no setting any more, D211: per piece/segment, mode and tempo) |
| D66 | SPDX declaration | `// SPDX-License-Identifier: AGPL-3.0-only` (plus a copyright line) **at the top of every source file** |
| D67 | Player level | **osu!-style performance points (pp)**; aggregation in D84, full pieces only (D85) |
| D68 | Hands separately | Other hand **auto-played (audible) and shown greyed**; global default, overridable per segment |
| D69 | Weak-spot heatmap | **Per note:** miss rate + average timing error over recent scored runs, older runs fading out (exponential decay) |
| D70 | Segment actions | Bindable, in addition to previous/next segment: **jump to segment N (1–9), set segment start/end at playhead, previous/next bar, save current loop as segment** |
| D71 | Ornament judging | **Lenient:** grace notes, turns, mordents must be played (right pitches, right order) within a wide window around their beat, exact timing not judged; trills judged on alternating the right two notes for roughly the written duration; arpeggios: notes in order within the window; ornaments **never break combo** |
| D72 | Calibration wizard | **Two steps:** (1) tap any key along to a click for ~30 s, median error = audio/input offset; (2) tap along to a flashing marker without sound = visual offset. Both saved and editable in ms |
| D73 | Difficulty rating | **Automatic only**, from the notes (note density, speed, chord sizes, hand stretches/jumps, polyrhythm between hands), shown as stars; no manual override (**dropped by D206**) |
| D74 | Launchkey buttons | Capture what its buttons/pads send **during the bindings milestone** (the binding editor shows incoming messages) |
| D75 | GLFW binding | **Official C3 binding** vendored into `lib/`; `c3lang/glfw` and `c3lang/glfw34` get inspected first and the one that links the system libglfw is chosen; **owner confirms the variant** |
| D76 | OpenGL loading | **Official `c3lang/opengl` binding**, vendored |
| D77 | Dear ImGui build | **`scripts/build_imgui.sh` with clang++**: imgui + cimgui + GLFW/OpenGL3 backends → static library in `build/` (debug builds only, D37) |
| D78 | SDF atlas | **Lazy glyph atlas** (glyphs rendered to SDF on first use) with a **disk cache in `~/.cache/mtrain`**; 64 px glyphs, 8 px spread |
| D79 | Results screen | **Score summary** (grade, accuracy, max combo, judgement counts incl. wrong notes, tempo %, difficulty, ± vs PB) · **Timing analysis** (hit-error histogram, average offset) · **Timeline graph** (accuracy/timing across the piece/segment) · **Weak spots** of the run (jump to practise them) + **save/watch replay** buttons |
| D80 | Song select | **osu!-style carousel:** list on the right with search, sort (title, composer, difficulty, last played, mastery) and filters; details panel on the left (difficulty stars, best grades, segments, mastery) |
| D81 | Stats dashboard | **Practice calendar + streaks** (calendar heatmap, current/longest streak, weekly totals) · **Player level & performance** (total pp, level, rank progress, top runs) · **Progress graphs** (accuracy and tempo over time per piece/segment). No mastery overview on the dashboard |
| D82 | Notation edit mode | **Edit on the sheet:** select notes, fix via shortcuts / context menu: respell enharmonic, change duration, move to other voice or staff/hand, tie/untie, change clef/key/time at a bar; saved per piece as overrides |
| D83 | Hand reassignment | **Paint in the falling-blocks edit mode:** click/drag blocks to toggle left/right hand, colours and sheet staves update live; saved per piece (no blocks view any more, D207: needs a new place, e.g. D82's edit mode) |
| D84 | pp aggregation | **osu!-style weighted top runs:** run pp = piece difficulty × a steep accuracy factor (95 % worth much more than 90 %); only the best run per piece counts; total = best runs sorted, weighted 100 %, 95 %, 90 %, … (0.95^n) (needs a new basis: no difficulty rating, D206) |
| D85 | Segment pp | **Full pieces only:** segment runs earn no pp (still tracked in history and mastery) |
| D86 | Default keys for D70 actions | **1–9** jump to segment 1–9 · **[** set segment start at playhead · **]** set segment end at playhead · **Shift+←** previous bar · **Shift+→** next bar · **S** save current loop as segment · **H** cycles hands left → right → both (replaces 1/2/3 from D58) |
| D87 | File dialog | **Own in-app file browser** drawn with mtrain's UI: folder list, places sidebar (Home, Downloads, ~/midi, GTK bookmarks, recent folders), typed path, filter to .mid/.midi/.musicxml/.xml/.mxl, remembers the last folder; opened by "Browse…" on the Library screen |
| D88 | File browser placement | **Modal panel** over the dimmed current screen; Esc/Cancel closes; reusable from any screen |
| D89 | File browser selection | **Multi-select** (click, Ctrl+click toggle, Shift+click range; Import imports all selected) **+ "Import whole folder"** (current folder, non-recursive) |
| D90 | File browser preview | **Info + mini piano roll** of the highlighted file, parsed in the background (title, composer, format, notes per hand, duration, first ~20 s); broken files show their error before import |
| D91 | File browser keys | **Full keyboard:** typing filters, ↑/↓ move, Enter opens folder / imports, Backspace goes up, Ctrl+H hidden files, Ctrl+L path field, Esc closes |
| D92 | Text fields | **Mouse selection** (click, drag, Shift+click, double-click word, triple-click all) · **keyboard selection** (Shift+arrows/Home/End, Ctrl+A, Ctrl+C/X/V, Ctrl+←/→ words, Ctrl+Backspace/Delete words, typing replaces selection) · **undo/redo** (Ctrl+Z, Ctrl+Shift+Z, Ctrl+Y; grouped by typing bursts) · **X11 primary selection** (select copies, middle-click pastes). Long text scrolls sideways to keep the caret visible |
| D93 | Scrollbar track click | **Jump there:** the thumb centres on the clicked spot and keeps dragging from there; the thumb itself is draggable |
| D94 | Scroll feel | **Smooth + growing bar:** wheel scrolls and track jumps glide to the target (~100 ms, osu!lazer-like); the 4 px bar widens to ~10 px with a highlight when the mouse is near |
| D95 | Fine dragging | Holding **Shift** while dragging moves the value **10× slower**; Shift can be pressed/released mid-drag without the value jumping; Shift+click on a track does not jump to the click |
| D96 | Fine dragging scope | **Sliders and scrollbar thumbs** |
| D97 | UI scale slider | **Apply on release:** while dragging only the number changes; the UI rescales when the mouse is released (keyboard steps apply at once) |
| D98 | Keyboard navigation | **Arrows + Tab, plus h/j/k/l and Ctrl+F/B/N/P:** arrows, h/j/k/l and Ctrl+B/N/P/F move focus left/down/up/right to the nearest widget; Tab/Shift+Tab move in reading order; Enter/Space activate; Esc back. A focused slider takes left/right to change its value; lists take up/down. The whole UI must work without a mouse |
| D99 | Navigation bindings | **Bindable actions** (resolves PV47): navigate up/down/left/right, next/previous, confirm (+ the existing back); keyboard defaults per D98, MIDI bindable (D16) |
| D100 | Navigation vs play keys | Navigation keys apply **on menu screens and in panels/dialogs only**; while playing, D58's meanings apply; the pause menu is navigable |
| D101 | Text fields and navigation | **Enter to edit:** moving onto a field only highlights it; Enter or a click starts editing; while editing letters type, and Esc, Enter, Tab or up/down stop editing |
| D102 | File browser keys | **D91 stays** (letters always filter) **plus Ctrl+S / Ctrl+R search** (D104) |
| D103 | Focus ring | **Shown after key/MIDI navigation, hidden on mouse use** (like focus-visible) |
| D104 | Ctrl+S / Ctrl+R | **Emacs isearch:** Ctrl+S starts an incremental search that hides nothing; typed letters move to the next entry containing them; Ctrl+S / Ctrl+R next / previous match (wrapping); Enter activates the match; Esc ends the search |
| D105 | Search scope | **Every list/screen** with focusable items (file browser, library, bindings, settings, ...), scrolling the match into view |
| D106 | FPS cap control | **One slider, 30–1000 fps in steps of 10, its right end = Unlimited**; the auto switch is removed |
| D107 | FPS cap default | **Follows the monitor:** `fps_cap = auto` (refresh + 100) until the slider is moved; shown as e.g. "160 (auto)"; Defaults returns to auto |
| D108 | Show FPS | Top-right corner: **FPS number + frame-time graph, not averaged** (owner: averaging "removes information") |
| D109 | Show FPS toggle | **Settings switch (off by default) + bindable global action, default Ctrl+Shift+F** |
| D110 | Audio latency (PV33) | **Per-app low latency:** mtrain asks PipeWire for a smaller buffer for itself (no system config change), measured; falls back to the old ~16 ms if that fails |
| D111 | Memory (Salamander) | **Keep Salamander** as the default piano (~1.45 GB RAM) |
| D112 | F11 (PV22) | **Keep F11** as the default borderless-fullscreen key (rebindable) |
| D113 | GLFW binding (D75, PV02) | **Confirmed:** official `c3lang/glfw`, bundled static library removed so the system libglfw is linked |
| D114 | Bound piano keys (PV50) | **Silent where active:** a bound note is silenced (and never counts as played) only while its action's context is active; GLOBAL actions always. Bound controllers still reach the synth |
| D115 | Binding capture (PV52) | **Esc cancels** a capture (Esc itself can be bound via bindings.ini or a MIDI control) |
| D116 | Kerning (PV15) | **Add GPOS pair kerning now** (own parser, no new dependency). **Outcome:** nothing to build: stb_truetype 1.28 already reads Nunito's GPOS pair kerning (AV −55/1000 em) and mtrain already applied it; PV15's claim was wrong. A regression test now checks it |
| D117 | Fallback fonts (PV18) | **Bundled + system:** bundle **Noto Sans Symbols + Noto Sans Symbols 2** (round 28) for the UI's symbols; for anything still missing ask fontconfig for an installed font with the character (Linux; other platforms later) |
| D118 | System MIDI messages (PV31) | **SysEx bindable:** actions can be bound to a specific SysEx message; clock, active sensing and other system messages are still dropped |
| D119 | GLFW binding bug (PV61) | **Not reported** upstream; our own correct declaration stays |
| D120 | Saving settings (PV43) | **Confirmed:** Save button + always on exit |
| D121 | Milestone 2 scope | **Sheet music first:** the engraver (scroll view), MusicXML + MIDI→sheet converter, a play screen with Wait and Listen modes and the practice tools, main menu, song select. Falling blocks, scoring, results and stats come later (falling blocks dropped, D207) |
| D122 | Song select | **osu!-style carousel now** (D80) |
| D123 | Falling-blocks layout | **Both orientations, switchable:** keyboard at the bottom (blocks fall) and keyboard on the left (notes move right-to-left); built after milestone 2 (**dropped by D207**) |
| D124 | Main menu | **osu!-like:** Play (song select), Import, Settings, Bindings, Quit; MIDI monitor and audio test under Settings → Diagnostics for everyone; renderer/text/UI test screens in debug builds only |
| D125 | Sheet layout order (D08) | **Horizontal scroll first** (playing order, repeats written out, D39); page view in a later milestone |
| D126 | Notation scope in M2 | **Full D33 scope** |
| D127 | Sheet sources in M2 | **MusicXML and MIDI:** the D24 MIDI→sheet converter is part of milestone 2 |
| D128 | MusicXML layout hints | **Notation hints yes, positions no:** use the file's beams, stem directions, printed accidentals and voices; compute all spacing and positions ourselves |
| D129 | Scroll behaviour | **Fixed playhead** (about a third of the width); the music glides under it (in Wait mode to the next chord when it is played) (**the Wait-mode jump replaced by D274**) |
| D130 | Wait mode display | **Sheet + keyboard strip:** the chord to play highlighted on the sheet (pink right / blue left hand) and a slim on-screen keyboard under the staves showing its keys and the keys pressed |
| D131 | Wrong notes (D28) | **Red ghost notehead** at the played pitch on the sheet (with accidental if needed), fading; the key also lights red on the strip |
| D132 | M2 practice features | **All:** Listen mode · tempo % + metronome + count-in (removed, D204) · loop a bar range + hands separately (D68) · saved segments with the D70/D86 keys |
| D133 | Converter: rhythm | **Adaptive per beat:** for each beat the simplest grid that fits its notes within a tolerance (4th, 8th, 16th, 32nd, triplets/sextuplets) |
| D134 | Converter: voices | **Up to 2 voices per staff** (automatic separation) |
| D135 | Converter: spelling | **Context-aware** (key + melodic/harmonic neighbours, line-of-fifths); key detected from the notes when the file has none |
| D136 | Edit mode (D24/D82) | **Next milestone** (changed by D205: later) |
| D137 | Starting a piece | **Options panel, then start:** mode, tempo %, hands, segment/loop; remembered per piece (Enter twice repeats the last setup) (back in spirit as D224/D225: setup on the play screen before Start) |
| D138 | Sheet size | **Setting + zoom keys:** staff size in Settings (default: grand staff ≈ a third of the screen height), Ctrl+wheel and Ctrl+= / Ctrl+- (bindable) in the play screen |
| D139 | Pause menu | **Continue / Restart / Options / Quit** (to song select); the music stops while it is open; navigable (D100) |
| D140 | Wait mode + hands separately | **In tempo after your chord:** after you complete a chord the music runs on at the set tempo (playing the other hand) and stops at your next chord |
| D141 | Loop selection by mouse | **Drag across bars** on the sheet or a bar-number strip; the range is shaded, its edges draggable; right-click or the options panel saves it as a segment |
| D142 | M2 build order | **Thin slice first:** (1) core notation on the scroll view, (2) play screen with Wait + Listen on MusicXML, (3) the rest of D33, (4) MIDI converter, (5) practice tools, (6) main menu + carousel — see `planning/M2_PLAN.md` |
| D143 | Engraving style | **MuseScore is the reference:** the engraver should look and read like MuseScore's default engraving (owner: "i think musescore does the visualization very well") |
| D144 | Sheet colours | **Setting, dark default:** light notation on the dark background by default; a "paper" option with dark ink on a light background |
| D145 | Bar numbers | **Every bar** (small, above the top staff) |
| D146 | Left edge while scrolling | **No sticky clef/key**; clefs and key signatures only where they are written |
| D147 | Converter timing | **Next, before the play screen:** the MIDI→sheet converter (step 4) is built right after the MuseScore-look work (D143), before step 2 |
| D148 | Music font | **Leland** (MuseScore's SMuFL font, OFL) replaces Bravura (D34) for notation, for the MuseScore look (D143) |
| D149 | Staff distance | **Fit every bar:** one distance for the whole piece, as large as its widest passage needs (autoplace, PV80); nothing overlaps between the staves |
| D150 | Text in the notation | **Edwin** (MuseScore's text font, OFL) bundled: italic tuplet and bar numbers, roman for text such as D.C./Fine, bold for later tempo/expression text |
| D151 | Converter timing | **Keep both:** sheet positions and Wait-mode chords use the converted (snapped) notes; Listen mode plays the file's own timing; every converted note keeps its original time |
| D152 | Converter clefs | **Automatic clef changes** when a passage stays well outside a staff, with hysteresis (like MuseScore's MIDI import) |
| D153 | Converter fast runs | **Finer grids when needed:** 64ths and finer tuplets only in beats where the D133 grids would merge separate notes |
| D154 | Converter note lengths | **Simplify + staccato:** a note lasts until the next note in its voice when the gap is small; clearly shortened notes keep their value and get a staccato dot |
| D155 | MIDI recordings without a beat grid | **Notice now, beat tracking later:** files whose notes don't fit the bar grid get a notice that the notation is approximate; beat tracking is a later item |
| D156 | Steady tempo (D26) | **Steady per section:** sections where the file's tempo stays about the same (a change of more than ~15 % that lasts starts a new one) each play at one steady tempo; big tempo changes are kept, rubato is not |
| D157 | Hand modes | **Wait, Listen or Muted for each hand separately** (owner's request); a Listen hand is played in tempo (D140 when the other hand waits), a Muted hand is silent and not waited for; hands not being played are shown dimmed (D68) |
| D158 | Play controls | **A control bar that slides down from the top** when the mouse goes to the top edge (owner's request): position in the piece, play/pause, restart, each hand's mode, tempo, metronome, rubato; changes apply at once while playing. Replaces the options panel before starting (D137) and the pause menu's Options (D139): a piece opens ready at bar 1, Space or Play starts (redesigned by D224–D230: setup before Start, a reduced bar during a run) |
| D159 | Keyboard strip colours | **Each hand in its own colour** (owner's request): pink right, blue left, for the keys to play, the keys sounding and the keys pressed; wrong keys red |
| D160 | Wait-mode chord (changes D28/D131) | **Struck together, nothing wrong held** (owner's request): a chord counts when all its keys are down, struck within a short window of each other (PV: 120 ms), and no other key is down except keys the score still holds from earlier notes; wrong keys block until released (they still show as red ghosts) |
| D161 | Pause menu (changes D139) | **Continue / Restart / Quit** (owner: the Options entry did nothing useful once the control bar exists); the control bar shows only while hovered, with a small arrow tab under the minimap when hidden |
| D162 | Wait mode + ornaments (D28, D160) | **Short ones as steps:** grace notes, turns and mordents are notes played in order, each waited for (as D71: right pitches, right order); trills and tremolos need only their main note; an arpeggiated chord may be rolled (the struck-together window doesn't apply) |
| D163 | Listen mode + ornaments | **Played out:** trills alternate with the note above, turns and mordents as quick notes, arpeggios rolled from the bottom, tremolos as repeated notes, slashed grace notes just before the beat, unslashed (appoggiaturas) on the beat taking time |
| D164 | Listen mode + expression | **All three:** dynamics and hairpins set the loudness (hairpins gradually); articulations (staccato shorter, accent/marcato louder, tenuto full length); fermatas held longer (about twice) with the music, sheet and metronome waiting |
| D165 | Cross-staff notes' hand (changes D23 for them) | **The voice's home staff:** a note drawn on the other staff keeps the hand of the staff where its voice mostly is |
| D166 | Pedal marks | **File's style, else lines:** follow MusicXML's Ped./✱ signs or bracket lines; without that (and for MIDI) MuseScore's default: "Ped." then a line with a hook at the release and a notch at each change |
| D167 | MIDI pedal marks | **Shown, cleaned up:** snapped to the converted grid, a lift shorter than about a 16th becomes a change notch; Listen plays the pedal as recorded (D151) |
| D168 | Fingering | **Setting "Show fingering", on by default** |
| D169 | Step 3 test material | **Fixtures + CC0 scores:** hand-written MusicXML fixtures for the snapshot tests (committed) plus a few public-domain OpenScore piano scores exported to MusicXML with mscore, kept in a scratch folder (not committed) for checks against MuseScore |
| D170 | Loop selection by mouse (changes D141) | **Right-drag on the sheet** marks whole bars (a plain drag still moves the position, D158) |
| D171 | Segments UI | **In the control bar:** a Segments list (numbered 1–9 like the keys): click to loop it, rename and delete there; saved segments also show as marked ranges on the minimap (the minimap is gone, D248; the list is in song select's setup, D240) |
| D172 | What a segment remembers | **Bar range, hand modes (D68 per segment) and tempo %**; the metronome stays a global switch |
| D173 | Flat full-velocity MIDI | **Played as they are:** no softening; the unbuilt test for it is removed |
| D174 | Main menu look (D124) | **Logo + button column:** the logo on top, five big buttons below (Play, Import, Settings, Bindings, Quit), always visible; no animation beyond hover effects |
| D175 | Song select sorting (D80, before stats exist) | **Title, Composer, Last played** (difficulty, grades and mastery come with them) |
| D176 | Song select preview | **From the start:** the selected piece plays softly from its first bar (Listen, both hands), fading in; it stops when a piece is opened or the screen left (plays the picked bars, D247) |
| D177 | Removing pieces | **Remove, with a confirm:** a Remove button / Delete key on the selected piece asks, then deletes its library folder (copied file, piece.ini with segments); the original file is never touched |
| D178 | Symbol info: opening it | **Click without dragging** on a symbol in the play screen opens its info; a drag still moves the position (D158), a right-drag marks a loop (D170) (in the setup only, D233) |
| D179 | Symbol info: the music | **Pause, resume on close:** a running piece pauses while the info is open and goes on from the same spot when it closes |
| D180 | Symbol info: where | **Side panel** on the right edge; the clicked symbol is highlighted in the sheet |
| D181 | Symbol info: content | **General + this piece:** name, what it does and how to play it, plus this instance's values (pitch, length in beats here, hand, finger, key, ...) |
| D182 | Symbol info: coverage | **Every symbol the engraver draws + a glossary** of common performance words (tempo words, expression, dynamics words); unknown words are explained as a performance instruction |
| D183 | Symbol info: panel over the symbol | **The sheet glides aside:** only the view moves (not the playing position) so the symbol stays visible beside the panel, and glides back when it closes |
| D184 | Symbol info: hover | **Only while paused** (or with the panel open), the symbol under the mouse is highlighted |
| D185 | Symbol info: texts | **In the i18n files** (`resources/i18n/en.ini`), translated with the rest of the UI |
| D186 | Symbol info: hit test | **Tag every engraved item** with what it is and what it belongs to; a click finds the item under the mouse; the layout snapshots show the tags |
| D187 | Configurable colours (D17) | **Derive + a few new entries:** hover / pressed shades are computed from the theme colours (they follow the accent); colours of their own become new theme entries (overlay, dark wells, keyboard keys, paper, paper ink, symbol highlight) |
| D188 | Colour picker | **HSV popup:** clicking a colour's swatch opens a saturation/brightness square, a hue strip, an opacity slider, the hex field and the old and new colour side by side |
| D189 | Folders in Settings | **Open in the system file manager** (xdg-open on Linux) when clicked |
| D190 | When a colour applies | **Live while picking;** Save writes settings.ini as for the other settings |
| D191 | Tempo default for recordings (D156) | **Steady stays the default**, also for MIDI recordings that keep their rubato in the tempo map; the Rubato switch (remembered per piece) follows it |
| D192 | The file's own controllers | **Follow the file:** a MIDI file's reverb (CC91), volume (CC7, CC11) and pan (CC10) apply when it is played; pieces without them get FluidSynth's defaults (no reverb, volume 100, centre) |
| D193 | Right click on the sheet (D170) | **Clears the loop and the segment:** a right click without dragging removes the marked bars, turns the loop off and leaves no segment selected (saved segments stay saved); a right-drag still marks bars |
| D194 | Keyboard strip switch (D130) | **In the control bar** too: a "Keyboard" switch there changes the same setting as Settings → "Keyboard under the sheet while playing" |
| D195 | Playable key range (D18) | **Per MIDI keyboard:** each input device remembers its own range; the range of the keyboard you play on is used |
| D196 | Notes outside the range in Wait mode | **Played for you with your chord:** they sound when you complete the chord they belong to; a chord made only of such notes does not wait, it plays by itself when the music reaches it |
| D197 | Out-of-range notes in the sheet | **Dimmed**, in the faded ink of the hand played for you (D68) |
| D198 | Keyboard strip with a range (changes D18's fit to the piece) | **Only the range:** the strip shows exactly the keyboard's keys, nothing for notes outside |
| D199 | Where the range is set | **Settings only:** a "Keyboards" section listing the MIDI keyboards with their ranges |
| D200 | Manual range input | **Note name fields:** lowest and highest note typed, e.g. C2 and C6 |
| D201 | Detecting the range | **Lowest, then highest:** after Detect, "play your lowest key", then "play your highest key" |
| D202 | The keyboard's octave buttons | **Fixed until detected:** the range stays as set; after shifting octaves the range is detected (or typed) again |
| D203 | Milestone 2 | **Complete** (owner, 2026-11-25); the bug fixes left from it are done along the way |
| D204 | Count-in (changes D20, D12, D132) | **Removed, for good:** no count-in anywhere ("not needed and will never be"); playing starts at once and a loop's next pass follows straight on |
| D205 | Milestone 3 scope (changes D136) | **Statistics: judging, results screen, run history.** Everything else (edit mode, page view, calibration, beat tracking, …) later |
| D206 | Difficulty rating (changes D73) | **None:** no difficulty rating; what used it (stars and difficulty sort in D80, pp in D84) needs a new basis when it comes up |
| D207 | Falling blocks (changes the vision, D123, D58, D83) | **Never:** no falling-blocks view, "it hinders learning actual pieces and reading notes"; the keyboard strip stays at the bottom, no orientation switch |
| D208 | Scored play (D10 Realtime scored, D157) | **A "Play" hand mode:** a fourth mode per hand; the music runs in tempo and never waits, and that hand's notes are judged. A run is scored when at least one hand is on Play and no hand waits; Listen and Muted hands play along or stay silent as before |
| D209 | Milestone 3 extras | **None:** Rhythm-only (D64), replays (D38/D55/D56), the weak-spot heatmap (D69) and the tempo ramp (D53) come later (none was picked) |
| D210 | Latency correction (D19, D72) | **Calibration wizard in milestone 3:** D72's two steps (tap along to a click, then to a flash) plus the editable ms values |
| D211 | Hit windows (changes D44, D51, D63, D65) | **One fixed set, no slider:** always the medium windows (Perfect ±35 ms, Great ±70, Good ±120, Miss beyond ±180); accuracy 100 % within ±15 ms, falling linearly to 0 % at ±180 ms; personal bests per piece/segment, mode and tempo |
| D212 | Control bar from the keyboard (D158) | **Enter opens it while playing** (owner's request; a bindable action); while open, its controls are reached with the menu keys (D98) |
| D213 | Music while the bar is open | **Keeps playing;** changes apply at once, as with the mouse |
| D214 | Keys while the bar is open (D100) | **Non-clashing play keys work:** the menu keys go to the bar; play keys the menu doesn't use (R, M, 1–9, [ ], S, Shift+←/→, …) keep their meaning; the clashing ones (Space, arrows, H, L, Enter) belong to the bar |
| D215 | Closing the bar | **Esc closes it** (it doesn't open the pause menu then); it stays open until then |
| D216 | Scored runs with a loop or segment | **Each pass is a run** of that segment (D85: in history, no pp); the loop goes on, a short result for the pass shows briefly, the full results screen comes when you stop (**replaced by D226:** a segment plays once) |
| D217 | Runs left before their end (Quit, Restart, a jump) | **Not recorded:** only finished runs (the piece's end or a completed loop pass) go into the history |
| D218 | Where the history shows | **Song select + a history screen:** song select's details panel shows the selected piece's best result and last runs; a history screen per piece lists every run with accuracy and tempo graphs (D13) |
| D219 | Live view of a scored run (D52, D20) | **All four:** judgement pop-ups at each judged note · hit-error bar · combo + accuracy · noteheads tinted by their judgement once played |
| D220 | Changes during a scored run | **The run stops counting:** a change of tempo, hand mode or rubato applies at once, but that run gets no result and is not recorded; the next start, restart or loop pass is scored with the new setup (**replaced by D224/D228:** nothing that changes the run can change during it) |
| D221 | Run history storage (D22) | **One global file:** `~/.local/share/mtrain/runs.csv`, append-only, one line per run with the piece's hash (survives removing and re-importing a piece) |
| D222 | Practice time (D13, D62) | **Recorded from milestone 3:** time spent playing on the play screen (any mode, while running) is logged per piece and day; shown once the stats dashboard exists |
| D223 | Milestone 3 build order | **Thin slice first:** (1) Play hand mode + judging + live view, (2) results screen, (3) run history in song select + history screen, (4) calibration wizard — see `planning/M3_PLAN.md` (the run setup, D224–D236, comes before them) |
| D224 | Runs (owner's redesign; changes D157's and D158's live changes, D137) | **Set up first, then play it through:** the segment, tempo %, each hand's mode, metronome and rubato are chosen before Start; a run then plays its segment (or the whole piece) without interruptions, like an osu! map. During a run only what doesn't change what you play or its rating can change (D228) |
| D225 | Where the setup happens | **On the play screen before Start:** the sheet is visible and can be scrolled, bars marked by dragging, saved segments picked; Start locks it in (**moved to song select by D240**) |
| D226 | Repeating a segment (changes D12's loop, D216) | **Once, then Retry:** the segment plays once, then the results; Retry starts the same setup again at once |
| D227 | Pausing (D139) | **Pause menu, the run counts:** Continue / Retry / Quit; after Continue the run goes on and is still scored |
| D228 | Changes during a run (replaces D220) | **Keyboard strip, piano volume, metronome on/off and volume, sheet size;** nothing else |
| D229 | Where they change | **The top bar, reduced:** during a run the slide-down bar (mouse at the top edge, or Enter, D212) shows only these; the music never stops for it; sheet size also by Ctrl+wheel and the zoom keys (D138) |
| D230 | The setup's look | **The top bar, always shown:** segments and bar marking, tempo, hands, metronome, rubato and a big Start button; the sheet below is free to scroll and mark (**moved to song select by D240**) |
| D231 | After a run | **Back to the setup:** the results (or the end panel) offer Retry and Back; Back and the pause menu's Quit return to the setup of the same piece; Esc in the setup goes to song select |
| D232 | Wait-mode runs (changes D62) | **Rated for correctness:** their own result (wrong notes, chords right on the first try, time taken), kept in the history apart from timed runs |
| D233 | Symbol info (D178) | **In the setup only;** during a run a click on the sheet does nothing (changed by D243: while paused) |
| D234 | Retry during a run (D58 R) | **Hold R briefly** (about half a second, like osu!'s quick retry); also in the pause menu |
| D235 | Space during a run | **Nothing;** only Esc pauses |
| D236 | Keys in the setup | **Like a menu (D214's rule):** focus starts on Start; the menu keys move through the bar, Enter or Space activates; keys the menu doesn't use keep their practice meaning (1–9 segments, [ ] bar bounds, Shift+←/→ bars, S save segment, M metronome) |
| D237 | Progress percentage (owner's request: "a global percentage displayed on the top so we can see how far we are into the piece") | **Of the whole piece:** how far the playhead is into the piece by time, 0–100 %, also during a segment run |
| D238 | Where it shows | **Top right, large** (osu!-like), at the right end of the title line; the line's other info moves left of it |
| D239 | Run start without a segment | **Bar 1, the whole piece;** to start later, mark the bars |
| D240 | Where the setup is (changes D225, D230; owner: "i dont want the setup screen to be the top bar, it should be in the play menu before we get to the actual playing") | **In song select's panel:** the selected piece's panel holds the setup (hands, tempo, metronome, rubato, the bars to play, segments); its Play goes straight into the run |
| D241 | Picking bars there | **A sheet music preview:** a scrollable strip of the engraved sheet in the panel to mark bars on, with "from bar / to bar" fields and Whole piece; saved segments listed with it |
| D242 | How a run begins (with D204) | **A short silent lead-in** (the sheet stands still, no clicks), and the play screen shows **only the segment's bars**: nothing before or after them |
| D243 | Symbol info (changes D233) | **While paused:** with the pause menu open (and on the end-of-run panel) a click on a symbol shows its info |
| D244 | Song select's panel size | **Wider, about half the screen;** the sheet preview replaces the piano roll |
| D245 | Mouse in the sheet preview | **As the play screen's was:** dragging scrolls, right-drag marks bars, a right click clears them (D170, D193) |
| D246 | A segment's first bar on the play screen | **Like a new line:** the clefs, key signature and time signature in force there, then its first bar |
| D247 | Song select's preview (changes D176) | **Plays the picked bars** (from the segment's start); the piece's start when none are marked |
| D248 | The play screen's minimap (PV106, D171) | **Removed** (owner: "the top minimap is unnecessary now and can be removed"); the run's bar slides down from the top edge itself |
| D249 | Marking bars in the sheet preview | **Scrolls at the edges** (owner: "when we try to make a segment and our mouse goes near the edges, it should scroll"): while marking bars or moving the range's edges, the mouse near or past the preview's left or right edge scrolls it that way |
| D250 | A press 120–180 ms off (D211) | **"Meh", a fourth label:** it hits the note (its small accuracy from the D51 curve) and keeps the combo; only beyond ±180 ms is a Miss |
| D251 | Wrong notes (D27) | **Every unmatched press:** any press that doesn't hit a not-yet-played note of a Play hand within ±180 ms — a wrong pitch, a key struck twice, a note of a hand you aren't playing |
| D252 | Play and Wait together (D208) | **Not together:** choosing Play for a hand turns a waiting other hand to Listen, choosing Wait turns a Play hand to Listen; every run with a Play hand is scored |
| D253 | When notes are judged | **Where they are written:** at the note's position on the sheet, where the playhead reaches it (steady tempo, or the tempo map with rubato), also for MIDI recordings that keep their played timing |
| D254 | Weak spots of a run (D79) | **The worst stretches:** bars below 90 % accuracy, neighbours merged into stretches (e.g. bars 12–14); the three worst, each with its accuracy and misses |
| D255 | "Practise" on a weak spot | **Marks it in the setup:** back to song select with those bars marked (hands and tempo as in the run) |
| D256 | The results screen's graph (D79 timeline graph) | **Accuracy per bar:** a column per bar of the run, its height the bar's accuracy, coloured by its grade; misses and wrong notes marked below |
| D257 | Rating a Wait run (D232) | **A grade from first tries:** the share of chords played right on the first try (no wrong key before completing it) gives the grade with the D51 thresholds; wrong notes and time taken shown with it |
| D258 | Personal bests: "mode" (D56, D65) | **Which hands, Play and Wait apart:** a best per piece, bars played, tempo % and the hands played (right / left / both); Wait runs have their own bests |
| D259 | The history in song select's panel (D218) | **This setup's best:** the personal best for the bars, hands and tempo set up now (grade, accuracy, date), and the piece's last three runs |
| D260 | Where the history screen opens | **Song select and the results screen:** a History button in both |
| D261 | Practice time storage (D222) | **practice.csv**, append-only beside runs.csv: one line per stretch of playing (date, piece, seconds), added up when read; runs.csv keeps only finished rated runs |
| D262 | Where the calibration wizard starts (D72) | **Settings → Timing:** a Calibrate button next to the two offsets |
| D263 | The wizard's flow | **Both parts in a row:** the click (audio) then the flash (visual), each about 30 s, either can be skipped; both results at the end with Save or Cancel |
| D264 | Tempo of a Wait run (owner's request: "the goal is to see improved in speed too, even in wait mode") | **The tempo achieved:** the played bars' length at 100 % divided by the time taken; runs with a waiting hand, old records included |
| D265 | Storing it | **Worked out when shown** from duration_s and the piece; runs.csv is unchanged |
| D266 | The set tempo and Wait runs (changes D258 for Wait; owner: "the set tempo in the setup doesnt really matter for wait runs. wait runs should always be at 100% tempo.") | **Always 100 %:** a run with a waiting hand ignores the setup's tempo; Wait bests are per piece, bars and hands |
| D267 | History charts (changes PV211's two charts; owner: "we probably want to overlay the tempo and accuracy graphs in 1") | **One chart:** accuracy and tempo overlaid |
| D268 | The monitor sleeping while playing (owner: "my midi device is not a keyboard that keeps it awake or awakes it") | **Built into mtrain:** MIDI input on any screen keeps the monitor on and wakes it, running playback keeps it on; without either it sleeps as usual; since D330 through SDL, and a monitor already off is no longer woken |
| D269 | The history chart's tempo colour and axis (changes PV219; owner: "its currently hard to see what % it is at. also id like the color to not be brown") | **The theme's accent** for the tempo line (accuracy stays blue); a better readable % axis |
| D270 | When a Wait run's clock starts (owner: "is the time before i hit the first note in the wait mode counted? it shouldn't") | **At the first key pressed,** right or wrong (**replaced by D272**, before it was committed) |
| D271 | Where it stops (changes D264 and D265 for new runs) | **At the last chord completed:** the tempo achieved is the music between the first and last chord at 100 % over that time, so playing at 100 % reads 100 %; runs.csv gets one new column; older runs keep D264's calculation (**replaced by D272**, before it was committed) |
| D272 | What a Wait run times (replaces D270, D271; changes D129 at a run's ends; owner: "start the timer exactly when the run starts, then once we get to the first note in wait mode, we stop the timer. and as soon as we press anything the timer continues. so we retain the complete run length correctly") | **The whole run, without the stand at the first note:** the time starts with the run, stands from reaching the first note until a key is pressed, then runs to the end; the playhead moves in real time (all through the run since D274). The tempo achieved is again D264's (the bars' length at 100 % over that time, D265: runs.csv unchanged) |
| D273 | Runs recorded before D272 (owner: "don't rewrite the runs where you dont know the start time") | **Only runs whose start time is known are converted** (those recorded by the D270/D271 build); older ones stay as they are |
| D274 | How the music moves while only waiting (replaces D129's glide to the next chord; owner: "the piece should just play normally and if we get to a waiting note then it continues when you press the note correctly, how could you ever be faster then") | **Normally, in tempo,** stopping at each chord until it is played correctly, as with a listening hand (D140); a Wait run can't be faster than 100 % |
| D275 | What counts as an attempt | **A Wait or Play run once a key is pressed**, finished, retried or quit (the history still keeps only finished runs, D217) |
| D276 | Where totals show | **Song select:** this piece (time played, attempts, finished), this setup (attempts, finished), all pieces (time played, attempts) |
| D277 | Idle time in playtime (changes D222) | **Stops after 30 s:** a run waiting for a note without a key stops counting after 30 s until you play again |
| D278 | Practice lines from before attempts were counted | **Time and rough attempts:** their time counts; each counts as one attempt in piece and overall totals, not per setup |
| D279 | Storing attempts (extends D261) | **More columns at the end of practice.csv** (bars, hands, attempt, finished), one line per try; existing lines unchanged |
| D280 | A setup's past | **Past finished runs count** as attempts and finishes; earlier unfinished tries are missing |
| D281 | German translation (D43; owner: "now add a german translation") | **German with "du"** in `resources/i18n/de.ini` |
| D282 | Note names in German | **German names:** H for the English B, accidentals as words (Fis, Es, B = B♭); symbol info, keyboard range, bindings |
| D283 | Judgement labels in German | **Kept English** (Perfect, Great, Good, Meh, Miss) |
| D284 | Choosing the language | **A small list in Settings that switches at once**; English is the default |
| D285 | MIDI monitor and audio test | **Translated too;** the developer test screens and the debug overlay stay English |
| D286 | Song select's preview volume (changes D176; owner: "sound volume is not the same when listening to the song in the play UI as when you play it on listen") | **The same as Listen:** the file's velocities, no softening and no fade-in |
| D287 | Composer names (owner: "is there more metadata info like the author of the piece that we could display? since there are some duplicate piece names") | **A built-in list plus editing:** known spellings map to one name ("Schubert", "Frans Liszt" → Franz Schubert, Franz Liszt); a piece's title and composer can be edited in song select, and edited ones are never read from the file again |
| D288 | Title of a MIDI file with a work and a movement name | **Work – movement** ("Sonate KV 330 – 1. Satz"); the composer is read from the file's text events or a known "Composer: " in front of the title, which is then dropped; pieces already in the library are read again once |
| D289 | Grouping in song select (owner: "group pieces in the play UI by writer/author ... similar to how osu groups songs") | **Expanding groups:** a card per composer, the selected piece's group open (osu!'s beatmap sets); pieces without a composer under "Unknown composer"; while searching every matching group is open |
| D290 | Favorites (owner: "we also want to be able to favorite pieces") | **A star and a Favorites group:** a star button in the panel and Ctrl+D; starred pieces carry a star on their card and also appear in a Favorites group at the top |
| D291 | Sorting with groups (changes D175) | **Groups and pieces:** Title sorts the groups A–Z and the pieces in them; Last played puts the group with the most recently played piece first and its pieces by last played; the Composer sort is gone |
| D292 | Keys in the grouped carousel | **Up / down cross groups:** piece by piece, on into the next or previous group, which opens; Page Up / Page Down jump to the previous / next group (**changed by D293:** groups open only when asked) |
| D293 | Opening and closing groups (owner: "i would like to open and close author groups with the right arrow button (or whatever is binded) or enter") | **Nav right or Enter on a group's card:** up / down move over every card, groups' and pieces', and a group opens only when asked; nav right (as bound: Right, Ctrl+F) or Enter on a group's card opens or closes it; any number can be open; nav left keeps moving to the panel (owner: "the left arrow key should work as normal and not interact with the groups ... right arrow should both open and close the groups") |
| D294 | How groups look (owner: "the groups needs to be visually different from the pieces") | **A different kind of card:** lower, flat bands in the accent colour with an open / closed arrow and the count at the right; pieces stay the round dark cards, further right |
| D295 | Sight-reading training (owner: "random notes pop up on a sheet and you have to play them. it instantly tells you how many milliseconds and how many attempts you took ... basically like aimlabs aim trainer ... a separate page from the play page on the main menu") | **Its own screen from the main menu** (Sight-reading, under Play): setup, rounds, results |
| D296 | How a session is made up | **Rounds of N notes:** each note's ms and attempts shown as soon as it is hit; a summary at the end (average, median, first-try %, slowest notes) kept in the history |
| D297 | What appears (one at a time changed by D373: a row) | **Single notes, or chords as a setup option:** one prompt at a time; chords of 2–4 notes (setup) up to a set width (a fifth, sixth, octave or tenth), counted when all their keys are down together |
| D298 | Octaves | **The exact key only** |
| D299 | A wrong key | **The note stays, one more attempt:** the timer keeps running, the note flashes red |
| D300 | Which notes come | **Adapting:** notes the player is slow on or misses come up more often, remembered across sessions |
| D301 | Sharps and flats | **Three levels:** none (white keys), written on the notes, or a random key signature per round (the notes of that key) |
| D302 | The setup | **Clef (treble, bass, grand staff), range (within the keyboard's), sharps and flats, notes at once, notes per round;** kept in settings.ini |
| D303 | During a round (kept with the row, D376) | **Big feedback and a trail:** a hit's ms and attempts pop up big above the staff, coloured by speed; the last ~10 hits in a strip below; progress and the running average on top |
| D304 | After a round | **Summary and history:** average, median, first-try %, total time, the slowest notes engraved, and a chart of the average across past rounds with the same setup; Another round / Setup |
| D305 | Hints | **None:** the player keeps trying until it is found |
| D306 | Wrong keys on the staff (owner: "it should show the note on screen that you pressed in red if you miss just like in the wait/train mode ... so we can know if we are below or above the correct note") | **Red ghosts as in Wait mode (D131):** each wrong key as a fading red notehead at its pitch beside the prompt |
| D307 | Sound | **Your playing, plus UI sounds:** the keys sound as everywhere; a soft click on a hit and the low blip on a wrong key (UI sounds setting) |
| D308 | Composer groups under Title (owner: "groups are not correctly sorted by title/recent") | **By the name as shown:** A–Z by the full name as on the card ("Alexander Borodin" under A), no longer by surname; Unknown composer last |
| D310 | What a profile keeps (owner: "multiple people use this program and want to track their progress individually, so we will need profiles") | **Progress + personal:** each profile has its run and practice history, sight-reading statistics, favorites, last played, each piece's setup and segments, and its personal settings (difficulty and tempo ramp, auto-save, sight-reading setup, song sort, language, theme colours); audio, MIDI, display, timing (calibration), file browser and key bindings stay shared |
| D311 | The library | **Shared:** one library for everyone; favorites and last played are the profile's (profiles/<id>/pieces/<hash>.ini) |
| D312 | Switching | **Main menu + remember:** mtrain opens with the last profile used; the main menu shows "Playing as <name>", which leads to the Profiles screen (switch, new, rename, delete) |
| D314 | The profile UI (owner: "we want a simple dropdown where i can either switch the account or select the last UI item of the dropdown to create a new profile and then you type directly into there the name"; "move it to the top left and make it slide open downwards when hovered"; "the element should be connected to the bottom element that slides out"; no square shapes) | **Dropdown at the main menu's top left:** the profile's name, one rounded shape that grows downwards while hovered (or after a click / Enter): the profiles (a click switches), last "+ New profile", which becomes a name field in place. No separate screen, no descriptions |
| D315 | Rename and delete | **Right-click a profile** (F2 / Delete on it with the keyboard): Rename turns the row into a name field; Delete turns it into a field where the profile's exact name must be typed (strict confirmation). The only profile can't be deleted; deleting the one playing switches to another first |
| D316 | Song select's piece panel (owner: "rework the left side play UI. it is not good from a UI/UX perspective"; took the proposal: "go with that") | **Reworked:** title with ☆ and ⋯ (Edit, Remove) at its right; one line of composer, bars, length, last played; three stat tiles (time played, tries and finished, last grades and the setup's best) that open the history; each hand one connected Wait / Play / Listen / Muted switch with its colour dot; tempo slider with quick picks (50 / 75 / 100 %); Metronome and Rubato; the segments as tabs above the sheet (Whole piece, saved ones, + to save the bars selected; right-click: Rename, Delete); the selection's label on the sheet (click: type the bars, ✕ clears); one big Play at the bottom right that says what it plays. No "Piece" heading, no note counts |
| D317 | The sheet follows the preview (owner: "the sheet should also scroll"; picked "Follow the preview") | While the preview plays, the sheet glides along so its line stays in view; dragging or scrolling it by hand stops that until the preview starts again |
| D318 | Pausing the preview (owner: "a small pause button so the music is not forced upon us when we select the piece. by default the music should play though") | A small round pause / play button on the sheet's top left; it plays by default; paused, it stays paused from piece to piece (until unpaused or song select is opened again with mtrain); playing goes on from where it was paused |
| D319 | Click to skip (owner: "a click without moving the mouse should make the preview skip to the part you clicked") | A click on the sheet without moving the mouse plays the preview from there (paused: it goes on from there when unpaused); a drag still scrolls |
| D320 | Mouse side buttons (owner: "make mouse side buttons bindable") | **A trigger like a key:** the mouse's buttons from the fourth on (the side buttons, "Mouse 4" / "Mouse 5"), with modifiers, captured with + in Bindings like keys and MIDI; left, right and middle stay the UI's. No default bindings |
| D321 | Sight-reading's setup (owner: "the left UI needs a rework since it does not look great and could have better UX. also remove the long feature descriptions"; picked the label column) | **Label column + switches:** no intro text; each row a label on the left and one connected switch (Clef, Accidentals, Notes at once 1-4, Chord width only for chords, Notes per round), the range as the two note fields with the keyboard's range beside them (picked "Fields only"); one big Start at the bottom right that says how many notes ("Start 50 notes") |
| D322 | Sight-reading's progress (owner: "the right graph also needs to plot the accuracy and not just the speed"; picked "One chart, two axes" and "Stat tiles") | **One chart, two axes:** each round's average ms (left axis) and % first try (right axis, 0-100 %), two colours with a legend; hovering a round shows both and when. Above it four tiles: rounds, best speed, last speed, last accuracy (replacing the summary line). The results screen's chart is the same |
| D313 | Existing data | **First profile, renamable:** everything there becomes profile 1, named after the system user ("Player 1" without one) |
| D323 | Android (owner: "would we need to make major changes except the UI for this to work natively on android?" then "okay lets start") | **Native Android port**, started by hiding the platform behind mtrain's own window/input layer on desktop first |
| D324 | Platform library (changes D02) | **SDL3 everywhere:** SDL3 replaces GLFW on desktop too and provides the window, input, GL context, clipboard and app lifecycle on Android |
| D325 | MIDI on Android | **MidiManager + AMidi:** a small Java class finds and opens the device and hands it to the NDK AMidi API; C3 reads the bytes natively (Android 10, API 29+) |
| D326 | APK packaging | **Plain script:** c3c, javac + d8, aapt2, zipalign, apksigner; no Gradle |
| D327 | Key identity | **Physical position:** SDL scancodes, as GLFW's key codes were; bindings.ini names stay valid |
| D328 | Input types | **mtrain's own:** a key enum, mouse buttons and modifier bits defined by mtrain; only src/gfx/window.c3 touches SDL |
| D329 | SDL binding | **Own extern declarations** in src/gfx for the functions and event structs used (like the ALSA layer), against the system SDL 3.4 |
| D330 | Keeping the monitor on (changes D268) | **SDL only:** SDL_DisableScreenSaver while MIDI input is recent or music runs (X11, Wayland, Android); the own X11/DPMS code and libX11/libXext go, so a monitor that is already off is no longer woken by the piano |
| D331 | Dear ImGui overlay (owner: "i dont think we need the imgui debug ui anymore"; changes D29, D37, D77, D58's F12) | **Removed:** no overlay, no F12 / debug_overlay binding, no --overlay; lib/imgui, lib/cimgui, the glue and scripts/build_imgui.sh are gone. Its info is dropped (the FPS counter and Settings cover FPS cap, UI scale, fullscreen) |
| D332 | The mtrain-debug build | **Removed:** one build target |
| D333 | Developer test screens (owner: "we can remove the \"developer\" test screens. they are no longer necessary"; changes D60, D124) | **Removed:** the hub, its Developer button, the Renderer, Text & music font, UI widgets and Library & import screens. The Sheet music screen stays for self-tests only (`--selftest sheet --sheet <file>`, the engraving screenshots); no menu reaches it. The import code moved to src/app/import.c3 |
| D334 | .gitattributes | **LF line endings** (`* text=auto eol=lf`), **lib/ vendored** for GitHub's language bar, **binaries marked** (fonts, png, sf2, .a/.lib), **C3 language** for .c3/.c3i |
| D335 | Android SDK/NDK install | **AUR packages in /opt:** android-ndk (r30), android-sdk-cmdline-tools-latest, android-sdk-build-tools, android-sdk-platform-tools, android-platform → /opt/android-sdk, /opt/android-ndk; android-udev for USB access |
| D336 | Android API levels | **minSdk 29** (Android 10, D325's AMidi) · **compile and target API 37** |
| D337 | Android ABIs (changed by D367-D371) | **arm64-v8a only**; armeabi-v7a added in round 86 |
| D338 | Android test device | **The owner's phone/tablet over USB** (adb, USB debugging); no emulator |
| D339 | Android screen edges (owner, first run on the phone: "there are borders on the side where system UI elements pop up, which shouldn't be there"; replaces PV283) | **The UI fills the whole screen**, also where the hidden system bars and the camera hole are; no safe-area inset |
| D340 | Scrolling the piece list (owner: "right section on the play menu where you select your piece should be scrollable without selecting the pieces with the scroll wheel (or finger on android)"; changes the wheel moving the cursor) | **The wheel (touch: a finger drag, with a fling) moves only the view**, 1.5 cards per notch; the cursor and the selected piece stay. Moving the cursor (keys, MIDI, a click on a card) brings the view back to it. On touch screens a card acts on a tap, so a drag never picks one |
| D341 | Linux release downloads | **Both:** an AppImage (SDL3, FluidSynth and the other libraries inside; built on Ubuntu 22.04 with linuxdeploy) and a tarball (bin/mtrain + resources, the system's libraries) |
| D342 | Android release signing | **A release key in GitHub secrets** (ANDROID_KEYSTORE_BASE64, ANDROID_KEYSTORE_PASSWORD, ANDROID_KEY_ALIAS), so releases update in place; versionCode = the workflow's run number |
| D343 | When CI runs | **Every push and pull request** (Linux and Android builds, unit tests) **and published releases** (each job attaches its files to the release); every run keeps the files as artifacts (the owner freed the Actions storage: "we want the artifacts"). The ALSA sequencer tests skip on machines without /dev/snd/seq |
| D344 | VSync on Android (owner: "yes vsync on by default"; changes PV289) | **On by default on Android** (frames at the screen's refresh rate instead of about 220 fps, which loaded the CPU and heated the phone); the desktop default stays off (D30) |
| D345 | Audio while in the background on Android (owner: "it should stop and close the audio stream when it goes to the background") | **The output stream closes on entering the background and reopens on coming back**; the synth and its SoundFont stay loaded, sounding notes are cut, live MIDI from the background is dropped. After mtrain was killed with a stream running, the phone's low-latency output hung and every later start failed (AUDIO_START_FAILED) until a reboot |
| D346 | Screen orientation on Android (owner: "the default orientation should be landscape, although it should be able to be changed to portrait if rotation is on on the phone") | **Landscape while the phone's auto-rotate is off; any orientation (following the sensor) while it is on**, updated when the setting changes; replaces SDL's choice (any orientation, respecting the lock) |
| D345 | Default accent colour (owner: "the default accent color should be #2961eb") | **#2961eb** (blue) instead of pink #ff66aa, for the theme's accent (also the right hand's colour); saved themes keep theirs |
| D373 | Sight-reading as a row (owner: "show the actual notes on the staff from left to right and it advances as you click them, so you actually learn to sight-read instead of it being a reaction time test"; changes D297) | **Replaces the one-at-a-time prompt:** the round's notes (or chords) are a row on the staff, played left to right; the one-note mode is gone |
| D374 | How the row moves | **Scrolls like Wait mode:** the note to play at a fixed point a third in, on a soft band; when it is played the row glides on to the next in about 0.15 s; the notes already played dimmed |
| D375 | How the row's notes are written | **Whole notes, no bar lines** (no time signature; the row's end shows a final bar line) |
| D376 | What a note's time is, and the feedback | **From the previous note played** (the first from the row appearing), since the next note is already on screen; the D303 pop-up and trail are kept |
| D377 | Which notes follow each other | **Random, adaptive as before (D300):** any note in the range, weak ones more often |
| D378 | Rounds from before the row in the history | **Kept together:** one chart and one set of tiles for old and new rounds with the same setup |
| D379 | Spacing of the row (owner: "the notes are too far apart visually"; asked how close: "should be configurable as a visual in the top bar while playing") | **A Spacing slider in the round's top bar,** applied at once and kept in the profile's sight-reading setup: 67–200 % (3–9 staff spaces from note to note, 100 % = 4.5); a note's accidentals, a chord's seconds and wrong keys' ghosts always get their room |
| D380 | A mode that plays the notes instead (owner: "add a mode in sightreading where it instead of showing you the note on the sheet, it plays the note only for you to hear") | **A setup switch, Mode: Read / Listen** (the first row); the rest of the setup applies to both; rounds are compared only within their mode |
| D381 | The staff while listening | **Written once found:** the note to find (and the ones after it) aren't drawn; when it is found it is written at the point and the row moves on |
| D382 | Hearing it again (owner: "no repeats") | **Never:** each note is played once |
| D383 | A wrong key while listening | **Red ghost + higher/lower:** the key played as a fading red notehead at the point (D306), and "higher" or "lower" beside "try N" saying which way the note is (nothing for a key inside a chord's span) |
| D384 | How a listening round starts | **A reference first:** the key's tonic (C without a key signature), from middle C up on the treble and grand staff, from C3 up on the bass staff, played and written on the staff (named "reference"); not timed or counted |
| D385 | A listening note's time | **From when it is heard:** from being played plus the calibrated audio offset (D72) to the hit |
| D386 | How a note heard sounds (changed by D388) | **Like a struck key:** played and let ring 1.5 s, then let go, on a channel of its own so the player's keys don't cut it off |
| D387 | The sheet's size while playing (owner: "i think the scale of the sheet should also be able to be controlled while playing, not just in the settings") | **A Size slider in sight-reading's top bar,** beside Spacing (40–300 %), applied at once; it is D138's size, shared with Settings and the play screen (and the zoom keys) |
| D388 | The note heard and the keys played (owner: "the sound of me playing and mixes the with the played sound. how to solve this correctly"; changes D386) | **Cut when you play:** the note heard rings up to 1.5 s but is let go (its release, as a key let go) the moment any key is pressed, so you listen, then answer; your keys always sound |
| D389 | The file a piece came from (owner: "the filename must be present on the piece in the play menu small, so you can see which file this was") | **On song select's piece cards only, small and dim at the right end of the second line** ("MusicXML · 0:08 … notation.musicxml"); the file name alone (as imported, not its path); the cards keep their height; a long name is cut with "…"; not in the panel |
| D390 | Judgement colours (owner: "the perfect/good/ etc. colors are incorrect. they should be the same as osus"; replaces PV199) | **osu!'s** (osu!lazer's colours for the same names): Perfect #99eeff, Great #66ccff, Good #b3d944, Meh #ffcc22 (osu!'s Ok, between Good and Meh, has no counterpart); Miss #ed1121 by making the theme's "Bad" osu!'s red everywhere (was #ff5a5a). A saved theme still holding the old defaults takes the new ones; colours picked by hand stay. Sight-reading's slow answers take Meh's yellow (were Good's colour; **all five steps since D391**); grades keep following the judgements (PV202) |
| D391 | Sight-reading's speed as grades (owner: "why do i not get S speed in the sightreading" … "we already have grading, they are literally colored"; replaces PV242's three colours) | **The five judgement colours:** a first-try answer under 400 ms is Perfect, under 600 Great, under 800 Good, under 1600 Meh; from 1600 ms or after a wrong key Miss's red. Colour only, no word (the pop-up, the trail, the slowest notes and the results' average) |
| D392 | Where the playhead meets a note (owner: "i hit the notes dead center and get a meh or other, and it's inconsistent"; makes D129, D253 precise) | **The middle of the notehead:** when a note is due the line goes through the middle of its notehead (before, it touched the left edge, so a press on the middle came late by as much as the sheet took to move half a notehead: 17–186 ms in the first bars of the Hungarian Rhapsody No. 2). On the play screen and in song select's preview; the judging itself is unchanged |
| D393 | The player's keys during the calibration wizard (D72, D262) | **Silent while a part runs:** heard late (a Bluetooth output), one's own taps would pull the tapping off the click or the flash |
| D397 | Vanishing notes in sight-reading (owner: "add a configuration where you can choose how many notes are invisible"; to train reading ahead and remembering) | **A setup row, Hidden notes: Off / 1 / 2 / 3 / 4** (reading only): the note to play and the next ones up to that count are invisible, the ones after them shown; at each note played the next one vanishes |
| D398 | The start of a round with hidden notes (owner: "it gives you a 3s grace where all notes are visible, and then the first X notes go invisible") | **Look only, then go:** the whole row for 3 s with a 3-2-1 countdown in place of "Get ready"; keys don't count yet; then the first notes vanish and the first note's time starts |
| D399 | A wrong key on a hidden note (no hints, D305) | **Shown until played:** the note comes back (tinted as now), still a miss; the other hidden notes stay hidden |
| D400 | Hidden notes once played | **Stay invisible:** nothing left of the notes still to come (without hidden notes they are dimmed as before, D374) |
| D401 | Rounds with hidden notes in the statistics | **Chart apart, notes shared:** rounds are compared only with the same number of hidden notes; each note's time and misses feed the one list that picks the weak notes (D300) |
| D402 | Space in song select (owner: "add \"space\" as a keybind to pause/play the preview, right now space starts searching in the search bar") | **Pauses and plays the preview** (as D318's button) while the search is empty; after other letters it is typed as usual |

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

### Round 17 (scoring rules, licence marking)
- **D63 Plateau:** **Fixed ±15 ms (rec)** (it absorbs USB/MIDI jitter and chord spread, which don't change with
  difficulty) · Scales with difficulty · Separate setting.
- **D64 Rhythm-only:** **One hit per onset (rec)** · One press per note (a 3-note chord needs 3 presses) ·
  Labels only (no accuracy/grade, nothing saved).
- **D65 PBs vs difficulty:** **Separate PBs per difficulty (rec)** · One PB list with an osu!-style difficulty
  score multiplier · One PB list, difficulty ignored.
- **D66 SPDX:** **Header in every source file (rec)** · README + project.json only · Both.

### Round 18 (progress and practice features)
- **D67 Player XP:** Practice time + achievements (rec) · **osu!-style performance points** ("each best run
  earns points from piece difficulty × accuracy; total = weighted sum of your top runs; needs a
  piece-difficulty rating") · Total score.
- **D68 Other hand:** **Auto-played + greyed (rec)** · Muted + greyed · Hidden. Global default, per-segment override.
- **D69 Heatmap:** **Per note, recent runs (rec)** · Per bar accuracy · Per note, misses only.
- **D70 Segment actions (multi-select):** **Jump to segment N** · **Set start/end at playhead** ·
  **Previous/next bar** · **Save loop as segment** (all chosen).

### Round 19 (judging, calibration, difficulty, hardware)
- **D71 Ornaments:** **Lenient (rec)** · Strict (each ornament expanded to exact notes and judged) · Not judged.
- **D72 Calibration:** **Audio + visual offsets (rec)** · Audio offset only · Estimate from PipeWire/ALSA
  reported latency + short tap test.
- **D73 Difficulty rating:** Automatic + manual override (rec) · **Automatic only** · Manual only.
- **D74 Launchkey capture:** Now (rec) · **During the bindings milestone**.

### Round 20 (build details)
Checked before asking: official vendor libraries `c3lang/glfw` 1.0.0, `c3lang/glfw34` 1.0.0, `c3lang/opengl`
1.0.0 exist (`c3c fetch-info c3lang/<name>`); system has clang++, g++, make, cmake.
- **D75 GLFW binding:** **Official binding (rec)** (inspect both variants, pick the one linking the system
  libglfw, owner confirms) · Own minimal binding.
- **D76 GL loader:** Generated from Khronos gl.xml (rec) · **Official c3lang/opengl** · Hand-written minimal.
- **D77 ImGui build:** **Shell script + clang++ (rec)** · Makefile · cimgui's own CMake.
- **D78 SDF atlas:** **Lazy atlas + disk cache (rec)** · Fixed set at startup · Fixed set + disk cache.

### Round 21 (screens)
- **D79 Results screen (multi-select):** **Score summary** · **Timing analysis** · **Timeline graph** ·
  **Weak spots + replay** (all chosen).
- **D80 Song select:** **osu!-style carousel (rec)** · Card grid · Simple table.
- **D81 Dashboard (multi-select):** **Practice calendar + streak** · **Player level & performance** ·
  Mastery overview *(not chosen)* · **Progress graphs**.
- **D82 Notation edit:** **Edit on the sheet (rec)** · Piano roll + sheet preview · Both views.

### Round 22 (hands, pp, keys)
- **D83 Hand fix:** **Paint in falling blocks (rec)** · Draw a split line · Both.
- **D84 pp total:** **osu!-style weighted top runs (rec)** · Plain sum of bests · Top 50, equal weight.
- **D85 Segment pp:** Yes, by segment difficulty, scaled by length (rec) · **Full pieces only**.
- **D86 Default keys for the D70 actions:** Unbound by default · **Proposed keys (rec)** (offered with
  F1–F9 for segments). Owner's note on choosing it: "why not just numbers 1 to 9 instead of F keys".
  Answer: 1/2/3 were taken by hand switching (D58). Follow-up question: 1–9 segments, hands on
  Shift+1/2/3 (rec) · **1–9 segments, H cycles hands** · Keep F1–F9 for segments. Final keys are in the D86 row.

### Round 23 (2026-11-24, owner feedback after milestone 1)
Owner's feedback: "in the text buttons the text selection does not work. scrollbars do not work yet. and we
need a file dialog for selecting midi files."
- **D87 File dialog:** **Own in-app browser (rec)** · Native via xdg-desktop-portal (D-Bus, GTK chooser; Linux
  only) · zenity / tinyfiledialogs (outside program) · In-app + native button.
- **D88 Placement:** **Modal panel (rec)** · Own full screen.
- **D89 Selection:** **Multi-select + folder import (rec)** · Multi-select · Single file.
- **D90 Preview:** **Info + mini piano roll (rec)** · Info only · No preview.
- **D91 Keys:** **Full keyboard (rec)** · Mouse only + Esc.
- **D92 Text editing (multi-select):** **Mouse selection** · **Keyboard selection** · **Undo/redo** ·
  **X11 primary selection** (all chosen).
- **D93 Track click:** **Jump there (rec)** · Page by one screen · Nothing.
- **D94 Scroll feel:** **Smooth + growing bar (rec)** · Instant + growing bar · Smooth + fixed wide bar ·
  Instant + fixed wide bar.

### Round 24 (2026-11-24)
Owner: "the sliders should go slower if you hold shift".
- **D95 Fine factor:** **10× slower (rec)** · 5× slower · 4× slower. The question stated that Shift may be pressed or
  released mid-drag without the value jumping and that Shift+click on the track does not jump.
- **D96 Scope:** Sliders only (rec) · **Sliders + scrollbar thumb**.

### Round 25 (2026-11-24)
Owner: "the UI scale slider does not work correctly since it is super hard to slide it when the UI scale
constantly changes. The whole UI should also be keyboard friendly and work without mouse control".
- **D97 UI scale:** **Apply on release (rec)** · Apply on release + keep/revert prompt · Preset steps · Apply button.
- **D98 Navigation model:** Arrows + Tab (rec) · Arrows only (osu!-like) · Tab only. **Owner's own answer:**
  "arrows + tab but also hjkl and c-fbnp". Follow-up: Ctrl+F/B/N/P as **Emacs directions (rec)** · Vim paging.
- **D99 MIDI navigation (PV47):** **Bindable actions (rec)** · Fixed keyboard keys.
- **D100 Key clash with D58:** **Menus and panels only (rec)** · Change the play keys.
- **D101 Text fields:** **Enter to edit (rec)** · Edit on focus.
- **D102 File browser:** Vim-like with / to filter · Letters keep filtering. **Owner's answer:** "number 2 but also
  allow me to use C-s or C-r to search/reverse search".
- **D103 Focus ring:** **After key/MIDI use (rec)** · Always.
- **D104 Ctrl+S / Ctrl+R:** **Emacs isearch (rec)** · Next/previous match of the filter.
- **D105 Search scope:** **Every list (rec)** · File browser only.

### Round 26 (2026-11-24)
Owner: "the fps cap is supposed to be a normal slider, where the default is the monitors refreshrate + 100. And
we also want a show fps feature which displays the fps of the application in the top right corner".
- **D106 Range:** **30–1000 + Unlimited (rec)** · 30–1000, no unlimited · 60–500 + Unlimited.
- **D107 Default:** **Follows the monitor (rec)** · Plain number.
- **D108 Display:** FPS number, averaged over 0.5 s (rec) · FPS + frame time · **FPS + frame-time graph**, with the
  owner's change: "don't average the fps, it removes information".
- **D109 Toggle:** **Switch + key Ctrl+Shift+F (rec)** · Switch + bindable, no key · Settings switch only.

### Round 27 (2026-11-24): milestone-1 open items and review of the provisional choices
Open items: **D110** latency: **Per-app low latency (rec)** · Tune PipeWire system-wide · Prefer the ALSA backend ·
Keep 16 ms. **D111** RAM: **Keep Salamander (rec)** · Smaller default SoundFont · Lighter piano later. **D112** F11:
**Keep F11 (rec)** · No default key · Alt+Enter. **D113** GLFW: **Confirm (rec)** · Own minimal binding.

Provisional choices (`PROVISIONAL.md`) were asked in groups ("tick what you confirm as is"; unticked ones got a
follow-up). **Confirmed as written (they are decisions now, details stay in PROVISIONAL.md):** PV01, PV03–PV14,
PV16, PV17, PV19–PV30, PV32, PV34–PV46, PV48, PV49, PV51, PV53–PV60, PV62–PV69; PV02 = D113; PV22 with D112 (the
test hub is replaced by the main menu in milestone 2); PV43 = D120; PV47 was resolved by D98–D100.
**Changed:**
- **D114 (PV50) bound keys:** Silent everywhere (rec) · **Silent where active** · Only on its device.
- **D115 (PV52) Esc during capture:** **Esc cancels (rec)** · Esc cancels, Shift+Esc binds · Keep: Esc is captured.
- **D116 (PV15) kerning:** **Add GPOS kerning now (rec)** · Later · Keep without kerning.
- **D117 (PV18) fallback font:** **Bundled + system (rec)** · Bundled only · System only (fontconfig).
- **D118 (PV31) system MIDI messages:** Show in the monitor only (rec) · **Make SysEx bindable** · Keep dropping.
- **D119 (PV61) report the binding bug:** Draft it, you post (rec) · Post it with gh · **Don't report**.

### Round 28 (2026-11-24, while building D110–D118)
- **D117 correction:** the question had said Noto Sans Symbols 2 covers arrows and ♪; it doesn't (they are in Noto
  Sans Symbols). Options: **Both (rec)** (Symbols + Symbols 2, ~880 KB) · Symbols 2 only · Symbols only.
- **D116:** found while building it that kerning already worked (see the D116 row); no question needed.

### Round 29 (2026-11-24): milestone 2
- **D121 Scope:** Playable blocks, no scoring (rec) · Full blocks game · **Sheet music first**.
- **D122 Song select:** Simple list now (rec) · **Carousel now (D80)**.
- **D123 Blocks layout:** Keyboard at the bottom (rec) · Keyboard on the left · **Both, switchable**.
- **D124 Main menu:** **osu!-like main menu (rec)** · Song select as start · Keep the hub. Follow-up: **Play / Import /
  Settings / Bindings + Diagnostics (rec)** · Developer menu, always · Developer menu, debug only.
- **D125 Layout:** **Horizontal scroll first (rec)** · Page view first · Both in M2.
- **D126 Notation scope:** Core notation (rec) · **Full D33 scope** · Minimal first.
- **D127 Sources:** MusicXML now, MIDI later (rec) · **Both: converter in M2** · MIDI roughly now.
- **D128 Hints:** **Notation hints yes, positions no (rec)** · Own decisions only · Follow file positions.
- **D129 Scrolling:** **Fixed playhead (rec)** · Moving cursor, screen jumps.
- **D130 Wait display:** **Sheet + keyboard strip (rec)** · Sheet only · Sheet + keyboard, toggle.
- **D131 Wrong notes:** **Red ghost on the sheet (rec)** · Keyboard strip only · Both + counter.
- **D132 Features (multi-select):** **Listen mode** · **Tempo + metronome + count-in** · **Loop range + hands
  separately** · **Saved segments + keys** (all chosen).
- **D133 Quantize:** **Adaptive per beat (rec)** · Fixed grid setting · Ticks as they are.
- **D134 Voices:** **Up to 2 voices per staff (rec)** · Up to 4 voices · One voice per staff.
- **D135 Spelling:** **Context-aware spelling (rec)** · Key signature only.
- **D136 Edit mode:** **Next milestone (rec)** · In milestone 2.

### Round 30 (2026-11-24): milestone 2, continued
- **D137 Start:** **Options panel, then start (rec)** · Start immediately.
- **D138 Zoom:** **Setting + zoom keys (rec)** · Setting only · Fit to window.
- **D139 Pause:** **Continue/Restart/Options/Quit (rec)** · osu!: Continue/Retry/Quit.
- **D140 Other hand in Wait mode:** **In tempo after your chord (rec)** · Only together with yours · Step through
  every onset.
- **D141 Loop by mouse:** **Drag across bars (rec)** · Keys and options panel only.
- **D142 Order:** **Thin slice first (rec)** · Engraver complete first · Converter early.

### Round 31 (2026-11-24): first look at the engraving
Owner's feedback on the first screenshot: "the rounded corners are a bit cut off otherwise it looks decent. its not
perfectly readable yet though." (The cut-off corners were the focus ring; fixed.)
- **D143 What makes it hard to read** (multi-select: Too cramped · Stems and beams too heavy · Symbols too small ·
  Hard to tell notes apart). **Owner's own answer:** "i think musescore does the visualization very well", with a
  screenshot of MuseScore's rendering of the same bars → MuseScore's engraving is the reference.
- **D144 Colours:** Light on dark (current) · Paper look · **Setting, dark default**.
- **D145 Bar numbers:** **Every bar (current)** · Every 5th bar · None.
- **D146 Left edge:** Sticky clef + key (rec) · **No**.

### Round 32 (2026-11-24)
Owner: "i think the our renderer /reader might be wrong? it shows different notes than musescore when the midi
file is loaded" (with screenshots of mtrain and MuseScore). Checked: same pitches at the same times; the
differences are spelling (the MIDI file says 4 sharps, MuseScore chose 5 flats) and rhythm (MIDI stores played
lengths; quantization, rests and staccato come with the converter).
- **D147 Converter:** **Next, before the play screen (rec)** · Keep the order · Converter first, then MuseScore look.
- **D148 Music font:** **Switch to Leland (rec)** · Keep Bravura · Both, setting.

### Round 33 (2026-11-24): after matching MuseScore's measurements
- **D149 Staff distance** (Liszt: half the bars fit 10.5, 90 % fit 12, 95 % fit 13.2, bar 38 needs 17):
  **Fit every bar (rec)** · Fit 95 % of the bars · MuseScore default, fixed · Follow the music.
- **D150 Text font:** **Bundle Edwin (rec)** · Edwin for tuplets only · Keep as is.

### Round 34 (2026-11-24): MIDI→sheet converter (M2 step 4, D147)
- **D151 Timing:** **Keep both (rec)** · Snapped only.
- **D152 Clefs:** **Automatic clef changes (rec)** · Fixed treble/bass · Clef changes + 8va lines.
- **D153 Fast runs:** **Finer grids when needed (rec)** · Grace notes.
- **D154 Note lengths:** **Simplify + staccato (rec)** · As played.
- **D155 Recordings without a beat grid** (e.g. fur-elise.mid): **Notice now, tracking later (rec)** · Beat
  tracking now · Nothing for now.

### Round 35 (2026-11-24): play screen (M2 step 2)
- **D156 Steady tempo:** **Steady per section (rec)** · One tempo for the piece · Written marks only.

### Round 36 (2026-11-24): owner's feedback on the play screen
- "instead of having to pause and go to options we want good UX. make an extendable UI from the top if you move
  your mouse to the top that lets you adjust the position we are in and lets us do what the settings lets us do
  right now. we want to be able to set the modes to wait or listen or muted individually for each hand." → D157,
  D158.
- "the different hands should be visualized in different colors on the piano on the bottom. also why is there a
  start button in the options menu that doesn't make any sense" → D159; D158 drops the panel with Start.
- Bugs reported: changing the tempo re-struck the sounding notes; "notes don't match the sound" (being located;
  2026-11-25 the owner said it was a false report).
- "also the waiting mode is incorrectly implemented. it shouldn't let you forward if you have wrong keys pressed
  or pressed the keys not at the same." → D160.
- Follow-ups: no position slider (drag the sheet; a minimap on top); "the minimap should not overlay the settings,
  it should be at the top of the settings"; "the settings should hide if not hovered. just make a small downwards
  arrow on a sliver on the top when its hidden"; "remove the options button from the esc menu it does nothing"
  → D161.

### Round 37 (2026-11-25): rest of D33 (M2 step 3)
Owner: "finish number 3 first, then 5 and 6".
- **D162 Wait mode + ornaments:** **Short ones as steps (rec)** · Main notes only · Everything written out.
- **D163 Listen mode + ornaments:** **Played out (rec)** · Main notes only.
- **D164 Listen mode + expression (multi-select):** **Dynamics + hairpins** · **Articulations** · **Fermatas** (all
  chosen, as recommended).
- **D165 Cross-staff hand:** **Voice's home staff (rec)** · Staff it's drawn on (D23 as is).
- **D166 Pedal look:** **File's style, else lines (rec)** · Ped. and ✱ signs always · Bracket lines always.
- **D167 MIDI pedal:** **Yes, cleaned up (rec)** · Yes, as recorded · No marks for MIDI.
- **D168 Fingering:** **Setting, on by default (rec)** · Always shown.
- **D169 Test material:** **Fixtures + CC0 scores (rec)** · Fixtures only · Owner provides scores.

### Round 38 (2026-11-25): practice tools (M2 step 5)
- **D170 Loop by mouse:** Shift+drag on the sheet (rec) · Drag on the minimap · **Right-drag on the sheet**.
- **D171 Segments UI:** **In the control bar (rec)** · Own side panel.
- **D172 Segment keeps (multi-select):** **Hand modes** · **Tempo %** · Metronome on/off (not chosen).
- **D173 The failing test `flat_fortissimo_is_softened`** (an unbuilt, unrecorded "soften flat full-velocity MIDI
  files" feature): Build it (rec) · **Delete the test**.

### Round 39 (2026-11-25): main menu and song select (M2 step 6)
- **D174 Main menu:** osu!-style circle (rec) · **Logo + button column**.
- **D175 Sorting (multi-select):** **Title** · **Composer** · Date added (not chosen) · **Last played**.
- **D176 Preview:** **From the start (rec)** · From its busiest bars · No sound.
- **D177 Remove:** **Remove, with a confirm (rec)** · Not now.

### Round 40 (2026-11-25): symbol info (owner: "click on a 1/4 note or any other symbol and we get information about its name and what it does")
- **D178 Opening it:** **Click without dragging (rec)** · Info mode toggle · Modifier + click · Hover while paused.
- **D179 The music:** **Pause, resume on close (rec)** · Pause, stay paused · Keep playing.
- **D180 Where:** Card next to the symbol (rec) · **Side panel** · Strip at the bottom.
- **D181 Content:** **General + this piece (rec)** · General only · General + piece + hear it.
- **D182 Coverage:** **Everything + term glossary (rec)** · Everything, no glossary · Core set first.
- **D183 Panel over the symbol:** **Sheet glides aside (rec)** · Panel switches sides · Sheet narrows.
- **D184 Hover:** **Only while paused (rec)** · Always · Never.
- **D185 Texts:** **In the i18n files (rec)** · Own help file.
- **D186 Hit test:** **Tag every engraved item (rec)** · Separate hit list.

### Round 41 (2026-11-25): colours and folders (owner: "not all colors are configurable yet, for example the highlight color of buttons or other elements. We are missing a color picker in the settings. the directories in the settings should be clickable to open them.")
- **D187 Colours:** **Derive + a few new entries (rec)** · Every colour its own entry · Derive only.
- **D188 Picker:** **HSV square + hue + alpha (rec)** · RGBA sliders · Inline HSV under the row.
- **D189 Folders:** **System file manager (rec)** · mtrain's file browser · Copy the path.
- **D190 Apply:** **Live while picking (rec)** · On OK.

### Round 42 (2026-11-25): playback vs. the provider's mp3 (owner: "it sounds very different and sometimes even some keys seem to get stuck and the piano sounds very out of tune")
- **D191 Rubato default:** **Keep steady (rec)** · Rubato for recordings · Rubato always.
- **D192 Reverb and volume from the file:** Reverb setting (rec) · **Follow the file** · Leave as is.

### Round 43 (2026-11-25): play screen (owner: "a simple right click should clear the segment selection", "we need a toggle to toggle off the keyboard visual at the bottom")
- **D193 Right click:** **Loop and segment (rec)** · Only the loop.
- **D194 Keyboard switch:** Control bar + key (rec) · **Control bar only** · Key only.

### Round 44 (2026-11-25): playable key range (owner: "limit the ranges of the keys so for example my launch key can play all the pieces, and the notes that lie outside its range are played automatically ... the bottom keyboard should also only show the subsection of the keyboard that is playable ... in the music sheet, the notes that are outside your playing range should be visualized ... detected by your just playing your lowest and highest note or manual input of start/end")
- **D195 Scope:** **Per MIDI keyboard (rec)** · One global range.
- **D196 Auto-play:** **With your chord (rec)** · At their own time.
- **D197 Sheet:** **Dimmed (rec)** · Own colour · Dimmed + edge mark.
- **D198 Strip:** Edge marker (rec) · **Only the range**.
- **D199 Where:** Settings + control bar (rec) · **Settings only**.
- **D200 Manual:** 88-key picture (rec) · **Note name fields** · Both.
- **D201 Detect:** **Lowest, then highest (rec)** · Play freely.
- **D202 Octaves:** Follow the shift (rec) · **Fixed until detected**.

### Round 45 (2026-11-25): after milestone 2 (the owner's direction, no options offered)
Owner: "i decide that milestone 2 is complete, only some bugfixes from it remain but we will move on for now. we
first want to remove count-in, its not needed and will never be. afterwards we will start with the statistics which
means judging, results screen and run history. we do not need a difficulty rating. i decided we will not be
implementing a falling blocks visualization since it hinders learning actual pieces and reading notes. the keyboard
will stay at the bottom, no need for a switch. everything else can be done later."
→ D203 (milestone 2 complete), D204 (no count-in), D205 (milestone 3: judging, results, run history), D206 (no
difficulty rating), D207 (no falling blocks, keyboard at the bottom).

### Round 46 (2026-11-25): milestone 3, statistics
- **D208 Scored play:** **Play hand mode (rec)** · Separate scored run (a "Scored run" button; Wait/Listen/Muted never
  judged).
- **D209 Extras in M3 (multi-select):** Rhythm-only mode · Replays · Weak-spot heatmap · Tempo ramp — **none picked**.
- **D210 Latency:** Manual offset now, wizard later (rec) · **Calibration wizard now** · No offset yet.
- **D211 Strictness:** Keep the slider (rec) · **One fixed set of windows**.

### Round 47 (2026-11-25): keyboard control bar (owner: "the on-screen top UI should also be keyboard-accessible if open. it should be opened by the enter key while playing")
- **D213 Music while open:** **Keeps playing (rec)** · Pauses while open.
- **D214 Play keys while open:** All go to the bar (rec) · **Non-clashing ones work**.
- **D215 Closing:** **Esc closes it (rec)** · Esc, or Enter on nothing · Esc or a click outside.

### Round 48 (2026-11-25): milestone 3, runs and what you see
- **D216 Loop runs:** **Each pass (rec)** · The whole session · Loops aren't scored.
- **D217 Unfinished runs:** **Not recorded (rec)** · Kept as incomplete.
- **D218 History:** **Song select + history screen (rec)** · Song select only · History screen only.
- **D219 Live view (multi-select):** **Judgement pop-ups** · **Hit-error bar** · **Combo + accuracy** · **Coloured
  noteheads** (all picked).

### Round 49 (2026-11-25): milestone 3, rules, storage and order
- **D220 Changes mid-run:** **Run stops counting (rec)** · Locked while scoring · Allowed, run kept.
- **D221 Storage:** **One global file (rec)** · Per piece.
- **D222 Practice time:** **Record it now (rec)** · Later, with the dashboard.
- **D223 Order:** **Thin slice first (rec)** · Calibration first.

### Round 50 (2026-11-25): run setup (owner: "we should actually when we press play, set all the settings, such as what segment to play, at what speed, etc. so we have a set configuration that we play and that we can rate and it is easily usable for the user. what can be changed while playing what you chose should only be visual changes such as seeing the keyboard or the gain of the piano so you can adjust that. but once you chose a segment at the start, you will be playing that segment with no interruptions just like a osu piece.")
→ D224.
- **D225 Setup place:** **Play screen, before start (rec)** · In song select · A setup screen in between.
- **D226 Repeating:** **Once, then Retry (rec)** · Loop until stopped · Choice in the setup.
- **D227 Pausing:** **Pause menu, run counts (rec)** · Pause menu, run void · No pause.
- **D228 During a run (multi-select):** **Keyboard strip** · **Piano volume** · **Metronome volume** · **Sheet size**,
  and the owner added: "if the metronome is on or off also".

### Round 51 (2026-11-25): run setup, continued
- **D229 Mid-run settings:** **Top bar, reduced (rec)** · Pause menu only · Both.
- **D230 Setup look:** **Top bar, always shown (rec)** · Side panel · Centred panel.
- **D231 After a run:** **Back to the setup (rec)** · Song select.
- **D232 Wait rating:** Not rated, as D62 (rec) · **Rated for correctness** · Later.

### Round 52 (2026-11-25): run setup, keys
- **D233 Symbol info:** **In the setup only (rec)** · Also during a run · Also during a run, pausing.
- **D234 Retry key:** **Hold R briefly (rec)** · Press R · Pause menu only.
- **D235 Space during a run:** **Nothing (rec)** · Pauses.
- **D236 Setup keys:** **Like a menu (rec)** · Play keys first.

### Round 53 (2026-11-25): progress percentage (owner: "We would also like a global percentage displayed on the top so we can see how far we are into the piece"), run start
- **D237 Percent of:** **The whole piece (rec)** · The run · Both.
- **D238 Place:** **Top right, large (rec)** · On the minimap · Centred in the title line.
- **D239 Run start:** **Bar 1, whole piece (rec)** · From the view.

### Round 54 (2026-11-25): the setup moves to song select (owner: "i dont want the setup screen to be the top bar, it should be in the play menu before we get to the actual playing. im unsure how to do bar selection there though.")
- **D240 Setup place:** **Song select panel (rec)** · Setup view after Play.
- **D241 Bar picking:** Piano roll + fields (rec) · **Sheet music preview** · Bar strip + fields · Number fields only.
- **D242 Run begins:** Short silent lead-in (rec) · At once · On a key — the owner: "the silent lead in but no piano notes
  or else should be shown that is not active in the segment we are playing."
- **D243 Symbol info:** **While paused (rec)** · In the setup's sheet preview · Nowhere for now.

### Round 55 (2026-11-25): song select's setup
- **D244 Panel size:** **Wider panel (rec)** · Same width, scrolls · Wider, keep piano roll.
- **D245 Preview drag:** Drag marks, wheel scrolls (rec) · **Drag scrolls, right-drag marks**.
- **D246 Segment start:** **With clef, key, time (rec)** · Just the bars.
- **D247 Preview audio:** **The picked bars (rec)** · Always the start.

### Round 56 (2026-11-26): the owner's requests after trying the setup (no options offered)
Owner: "when we try to make a segment and our mouse goes near the edges, it should scroll otherwise its hard to make
longer specific segments before starting. also the top minimap is unnesessary now and can be removed."
→ D248 (minimap removed), D249 (the sheet preview scrolls at its edges while marking).

### Round 57 (2026-11-26): judging rules (M3 step 1)
- **D250 120–180 ms:** **A fourth label, "Meh" (rec)** · Good up to 180 · Miss from 120.
- **D251 Wrong notes:** **Every unmatched press (rec)** · Ignore the other hands.
- **D252 Play + Wait:** **Not together (rec)** · Allowed, not scored.
- **D253 Note times:** **Where they're written (rec)** · As recorded.

### Round 58 (2026-11-26): the results screen (M3 step 2)
- **D254 Weak spots:** **Worst stretches (rec)** · Three worst bars · Every weak bar.
- **D255 Practise:** **Mark it in the setup (rec)** · Run it at once.
- **D256 Graph:** **Accuracy per bar (rec)** · Each note's timing · Both.
- **D257 Wait rating:** **Grade from first tries (rec)** · Numbers only.

### Round 59 (2026-11-26): the run history (M3 step 3)
- **D258 Best per:** **Which hands, Play/Wait apart (rec)** · Play or Wait only.
- **D259 Panel shows:** **Best for this setup (rec)** · Best of the piece · Both.
- **D260 History from (multi-select):** **Song select** · **Results screen** (both picked).
- **D261 Practice time:** **practice.csv (rec)** · In runs.csv.

### Round 60 (2026-11-26): the calibration wizard (M3 step 4)
- **D262 Start from:** **Settings → Timing (rec)** · Settings + first-run hint · Settings + main menu.
- **D263 Flow:** **Both in a row (rec)** · Pick one.

### Round 61 (2026-11-26): speed in Wait runs
- **D264 Wait tempo** (owner's request): **bars' length at 100 % ÷ time taken**.
- **D265 Storage:** **Work it out when shown (rec)** · New column, convert old runs.
- **D266 Wait bests:** offered: One best, any set tempo (rec) · Also show best speed · Leave bests as they are.
  Owner's own answer: **"the set tempo in the setup doesnt really matter for wait runs. wait runs should always be
  at 100% tempo."**
- **D267 Charts** (owner's request): **accuracy and tempo overlaid in one chart**.

### Round 62 (2026-11-26): the sleeping monitor
- **D268 Fix:** **Build it into mtrain (rec)** · Small background service watching the keyboard (`aseqdump` +
  `xdotool`). With it, as proposed: any key on every screen counts, running playback too, and it wakes the monitor.

### Round 63 (2026-11-26): the history chart's look
- **D269 Tempo colour:** **Your theme accent (rec)** · Pink · Green · Coral red. With it (owner's request): a better
  readable Y axis.

### Round 64 (2026-11-26): what a Wait run times
- **D270 Clock start:** **First key you press (rec)** · First chord completed.
- **D271 Clock stop:** **At your last chord (rec)** · At the run's end, as now.

### Round 65 (2026-11-26): what a Wait run times, again
- **D272 The ends** (owner's rule, quoted in the table), with the stretches before the first note and after the last:
  Count them at 100 % without waiting (rec) · **Move the playhead through them in real time** ("that was actually my
  intension all along").
- **D273 Old runs:** offered: Leave the unknown wait in (rec) · Assume 1 s · Don't rewrite. Owner: **don't rewrite
  the runs where the start time isn't known**.
- **D274 Only waiting** (owner, after B had only changed the run's ends): **the piece plays normally and goes on
  when the waiting note is played correctly**.

### Round 66 (2026-11-26): playtime and attempts
- **D275 Attempt:** **Once you press a key (rec)** · Every start · After 5 seconds.
- **D276 Shown (multi-select):** **This piece** · **This setup** · **All pieces** · Today.
- **D277 Idle time:** **Stop after 30 s (rec)** · Stop after 2 minutes · Count everything.
- **D278 Past data:** **Time and rough attempts (rec)** · Time only · Start fresh.
- **D279 Storage:** **Extend practice.csv (rec)** · New attempts.csv.
- **D280 Setup past:** **Include past finishes (rec)** · Count from now.

### Round 67 (2026-11-26): German
- **D281 Address:** **du (rec)** · Sie.
- **D282 Note names:** **German names (rec)** · H and B with signs · Keep international.
- **D283 Judgements:** **Keep English (rec)** · Translate.
- **D284 Language list:** **Switch at once (rec)** · At once, follow system · After a restart.
- **D285 Diagnostics:** **Translate them (rec)** · Leave them English.

---

### Round 68 (2026-11-30): the preview's volume
- **D286 Fade-in:** **Remove it too (rec)** · Keep the fade-in.

### Round 69 (2026-11-30): composers, groups and favorites
Owner: "is there more metadata info like the author of the piece that we could display? since there are some duplicate
piece names. If that metadata exists, we want to group pieces in the play UI by writer/author. We also want to be able to
favorite pieces. similar to how osu groups songs i guess." Found: all 336 pieces (piano-midi.de) had no composer, but the
files name it in a text event (295) or in front of the title (41); duplicate titles came from the second track name
(the movement) replacing the first (the work).
- **D287 Names:** **Built-in list + edit (rec)** · Built-in list only · Match on surname.
- **D288 Title:** **Work – movement (rec)** · Movement, work as subtitle.
- **D289 Grouping:** **Expanding groups (rec)** · Headers, all open · Optional, a sort mode.
- **D290 Favorites:** **Star + Favorites group (rec)** · Star + filter toggle · Star, sorted first.
- **D291 Sorting:** **Sort groups + pieces (rec)** · Keep all three.
- **D292 Fav key:** **Ctrl+D (rec)** · Ctrl+F · Button only. **Moving:** **Up/down cross groups (rec)** · Left/right for groups.

Owner, while it was being built (no options offered): "i would like to open and close author groups with the right
arrow button (or whatever is binded) or enter." and "also the groups needs to be visually different from the pieces"
→ D293, D294. After trying it: "now i can't escape to the left side of the screen with my keyboard ... the left arrow
key should work as normal and not interact with the groups." and "right arrow should both open and close the
groups." → D293 amended: left no longer closes groups.

### Round 70 (2026-11-30): sight-reading training
Owner: "Build a sight-reading training mode where random notes pop up on a sheet and you have to play them. it instantly
tells you how many milliseconds and how many attempts you took to play the notes. basically like aimlabs aim trainer but
for making your brain learn the connection between a note on the screen and the movement of your hands. This is a
separate page from the play page on the main menu." → D295.
- **D296 Rounds:** **Rounds of N notes (rec)** · Timed rounds · Endless.
- **D297 Notes shown:** One note at a time (rec) · A row, left to right · **Single notes and chords**; then **Sizes in the setup** · 2–3 notes, held together (rec).
- **D298 Octave:** **Exact key only (rec)** · Setting, exact by default.
- **D300/D302 Which notes:** **Setup + adapts (rec)** · Setup, uniform random.
- **D299 Wrong key:** **Note stays, attempt +1 (rec)** · Note moves on as a miss.
- **D305 Hints:** After 3 wrong tries (rec) · **Never** · Note name after a miss.
- **D301 Accidentals:** **Accidentals + key signatures (rec)** · Accidentals only.
- **D307 Sound:** **Your playing (rec)** · Your playing only · Silent.
- **D303 During:** **Big feedback + trail (rec)** · Minimal.
- **D304 After:** **Summary + history (rec)** · Summary only.
Owner, while it was being built: "it should show the note on screen that you pressed in red if you miss just like in the
wait/train mode in playing regular pieces so we can know if we are below or above the correct note." → D306.

### Round 71 (2026-11-30): composer group order
- **D308 Title order of the groups:** **By name as shown** · Surname, shown first ("Bach, Johann Sebastian").

### Round 72 (2026-11-30): profiles
- **D310 Per profile:** **Progress + personal (rec)** · Progress only · Everything (settings and bindings too).
- **D311 Library:** **Shared (rec)** · Per profile.
- **D312 Switching:** **Main menu + remember (rec)** · Picker at start · Settings only.
- **D313 Existing data:** **First profile, renamable (rec)** · Ask a name on start.
Owner on the first UI (a Profiles screen with explanations): "the UI is bad ... we want a simple dropdown" → D314.
- **D315 Rename/delete:** Icons on each row (rec) · **Right-click a row** · Only on the current.
- **D315 Strict confirmation:** **Type the name (rec)** · Confirm dialog · Hold to delete.

### Round 73 (2026-11-30): song select's piece panel
- **D316:** proposed a rework (critique: everything weighs the same; Remove beside History; three grey stat lines; 8 loose hand
  buttons; a tiny tempo slider; four controls for the bars in three places; Play among the other buttons). Owner: "go with that".
- **D317-D319** from the owner while it was being built (see the summary rows).

### Round 74 (2026-11-30): sight-reading screen
Owner: "the right graph also needs to plot the accuracy and not just the speed. and the left UI needs a rework since it
does not look great and could have better UX. also remove the long feature descriptions they are not good UI/UX".
- **D322 Chart:** Two stacked charts (rec) · **One chart, two axes** · Switch Speed / Accuracy.
- **D321 Setup layout:** **Label column + switches (rec)** · Labels above + switches · Cards with a staff preview.
- **D321 Range:** Fields + keyboard strip (rec) · **Fields only** · Fields + staff preview.
- **D322 Summary:** **Stat tiles (rec)** · Keep the text line.

### Round 75 (2026-11-30): Android, and SDL3 for the platform layer
Owner asked whether mtrain works on Wayland, then what an Android port would need, then "okay lets start" → D323.
- **D323 First step:** Toolchain proof on the phone (rec) · **Input layer first** · Both together.
- **D324 Platform library:** **SDL3 everywhere (rec)** · SDL3 on Android only · Own NativeActivity.
- **D325 MIDI:** **MidiManager + AMidi (rec)** · Java forwards bytes · Own USB MIDI driver.
- **D326 Packaging:** **Plain script (rec)** · Gradle.
- **D327 Keys:** **Physical position (rec)** · Printed letter.
- **D328 Input types:** **mtrain's own types (rec)** · SDL3's codes directly.
- **D329 Binding:** **Own extern declarations (rec)** · C3 vendor sdl3.
- **D330 Screen awake:** SDL while active + X11 wake (rec) · **SDL only** · Keep D268 as is.

### Round 76 (2026-11-30): no debug overlay, no test screens, .gitattributes
Owner: "i dont think we need the imgui debug ui anymore" → D331.
- **Developer hub:** Keep mtrain-debug, no ImGui (rec) · **Remove mtrain-debug** (hub by a --dev flag) · Hub in every build → D332.
- **Overlay info:** **Drop it (rec)** · Fold into the FPS counter → D331.
Owner: "we can remove the \"developer\" test screens. they are no longer necessary" (so no --dev either) → D333.
- **Sheet test:** **Keep it for self-tests only (rec)** · Remove it too.
Owner: "also add a gitattributes file" → D334.
- **What it does:** **lib/ vendored (rec)**, **LF line endings (rec)**, **binaries**, **C3 language hint** (all picked).

### Round 77 (2026-11-30): Android SDK and NDK
Owner: "next step in the android port. the android sdk/ndk installation. help me with that". The root disk had 5.7 GB free
(98 % full); clearing the pacman cache (paccache -rk1, about 20 GB) was suggested first.
- **D335 Install:** **AUR packages in /opt (rec)** · Google's sdkmanager in ~/Android.
- **D336 Target API:** **API 37, the newest (rec)** · Same as the phone.
- **D337 ABIs:** **arm64-v8a only (rec)** · arm64-v8a + x86_64.
- **D338 Device:** **Phone/tablet over USB (rec)** · Emulator · Both.

### Round 78 (2026-11-30): first run on the phone
Owner, seeing the app on their phone: "there are borders on the side where system UI elements pop up, which shouldn't be
there" → D339 (no question asked; the owner stated it).
Owner: "right section on the play menu where you select your piece should be scrollable without selecting the pieces with the
scroll wheel (or finger on android)" → D340 (stated; the step per notch and the snap back are mine).

### Round 79 (2026-11-30): GitHub Actions
Owner: "set up github actions to compile for linux and android and uploading the artifacts when i create a release".
- **D341 Linux format:** AppImage (rec) · Tarball, system libraries · **Both**.
- **D342 APK signing:** **Release key in secrets (rec)** · Debug key in secrets · Unsigned APK.
- **D343 Triggers:** **Releases + every push (rec)** · Releases only.
Owner, after the sheet / audio fixes on the phone: "yes vsync on by default" → D344 (asked in chat).
Owner, after the stuck-audio diagnosis: "yes it should stop and close the audio stream when it goes to the background" → D345; "the default orientation should be landscape, although it should be able to be changed to portrait if rotation is on on the phone" → D346 (both in chat).
Owner: "the default accent color should be #2961eb" → D345 (stated).

### Round 80 (2026-12-01): Windows port
Owner: "We need to port this program to windows. plan it".
- **D347 MIDI API:** **WinMM (rec)** · Windows MIDI Services · WinMM now, MIDI Services later.
- **D348 Build host:** **Native Windows runner (rec)** · Cross-compile from Linux.
- **D349 Packaging:** Portable .zip (rec) · Installer (Inno Setup) · **Both**.
- **D350 SoundFont:** Bundle a small GM font (rec) · Bundle a big piano font · **Bundle nothing** (the player picks a .sf2 on first run).
- **D351 Data dirs:** **AppData (rec)**: config and data in %APPDATA%\mtrain, cache in %LOCALAPPDATA%\mtrain · Next to the exe · AppData, portable with a marker file.
- **D352 Font fallback:** **Scan C:\Windows\Fonts (rec)** · DirectWrite font fallback.
- **D353 Test setup:** **A real Windows PC** · Windows VM · Only CI + Wine.
- **D354 Architectures:** x64 only (rec) · **x64 + ARM64**.

### Round 81 (2026-12-01): SoundFont on Windows
Owner asked during step 3 of the Windows port (planning/WINDOWS_PLAN.md).
- **D355 Picker:** Native Windows dialog (rec) · **mtrain's in-app browser**.
- **D356 Storage:** Use it in place (rec) · **Copy into %APPDATA%\mtrain** (<data>/soundfonts, as on Android).
- **D357 Download link:** **No link (rec)** · Link to a free SoundFont.
- **D358 Desktops:** **Yes, Windows and Linux** · Windows only.

### Round 82 (2026-12-01): ARM64 Windows build
Owner: "x64 windows compiles successfully but the arm target fails". c3c's native ARM64 build stopped without a
message on the windows-11-arm runner, while mtrain builds for ARM64 with the Linux c3c.
- **D359 ARM64 build:** **Cross-compile on x64 runner (rec)** · Diagnose native first · Drop ARM64 for now.

### Round 83 (2026-12-01): Windows release packaging
Owner: "does the release workflow already include everything? then i would merge and do a new release after testing".
- **D360 Downloads:** **Zip + installer (rec)** · Zip only for now.
- **D361 Installer scope:** **Per-user (rec)**, all users still selectable in the installer · All users.
- **D362 Installer extras:** **Desktop icon (optional, unchecked)** · File associations (not chosen).
- **D363 Code signing:** **None for now (rec)** · Get a certificate.

### Round 84 (2026-12-01): FPS graph colours
Owner: "why are high fps marked in red? shouldn't it just be a red to green graph scaled by the highest value and the
lowest value on the graph?" (with vsync, the target was still the cap, so every vsync'd frame counted as slow).
- **D364 FPS graph:** **Keep target-based (rec)**, the target being the refresh rate with vsync · Red-green min/max
  gradient · Gradient against the target.

### Round 85 (2026-12-07): instruments of MIDI files with more than one
- **D365 Parts:** a MIDI file's parts are its tracks' notes per channel. Each part is **Play** (on the sheet, given to the
  hands as before), **Listen** (played along with its own instrument, controllers and pitch bends) or **Muted**, set in
  song select's setup while the preview plays, and kept per piece in the profile's setup. By default the piano-family
  parts (General MIDI 0-7) are played and the rest is played along. Changing a part reads the piece again.
- **D366 Parts played along on the sheet:** **audio only (rec)** · drawn on extra staves.

### Round 86 (2026-12-08): 32-bit ARM Android
Owner: "We need to port this to 32bit ARM android" (changes D337, arm64-v8a only). c3c 0.8.6 and upstream master have
no 32-bit ARM target and no ARM32 calling-convention code (c3lang/c3c issue #2692 is open); mtrain itself also isn't
32-bit clean yet (64-bit atomics, `sz`/`usz` narrowing).
- **D367 Compiler:** **Add an android-arm (armv7a) target to c3c (rec)**, in the owner's fork
  (git@github.com:Teero888/c3c.git), used for local and CI builds and offered upstream · Ask upstream first · Emit LLVM IR
  for another 32-bit target and retarget it.
- **D368 Why:** **64-bit CPUs running a 32-bit Android** (arm64 APKs don't install there) · A specific device · Wider reach
  in general. So minSdk stays 29 (D336).
- **D369 Which compiler builds what** (stock c3c 0.8.6 refuses a project.json that names the android-arm target):
  **The fork everywhere (rec)**: Linux, Windows and both Android ABIs, locally and in CI (built from the fork at a
  pinned commit) · The fork only for ARM32, with that target outside project.json.
- **D370 64-bit atomics on 32-bit ARM** (c3c's stdlib allows only atomics up to pointer size; ARMv7-A has
  ldrexd/strexd): **Allow 8-byte atomics on ARM in the fork's stdlib (rec)**, mtrain's code unchanged · Rewrite mtrain's
  64-bit atomics (seqlock for the clock, 32-bit bitsets and counters).
- **D371 Android downloads:** **Two APKs**, mtrain-arm64.apk and mtrain-armv7.apk · One APK with both ABIs (rec).
- **D372 The fork on the owner's machine:** **Installed under ~/.local (rec)** (`cmake --install --prefix ~/.local`:
  ~/.local/bin/c3c, stdlib in ~/.local/lib/c3), ahead of pacman's /usr/bin/c3c in PATH · Scripts take $C3C · A
  package from the fork replacing pacman's.

### Round 87 (2026-12-09): sight-reading as a row of notes
Owner: "In the sight-reading mode, i want you to modify it show the actual notes on the staff from left to right and it
advances as you click them, so you actually learn to sight-read instead of it being a reaction time test."
- **D373 Mode:** **Replace it (rec)** · Setup switch (one at a time / a row).
- **D374 Row layout:** Line by line (rec) · **Scrolls like Wait mode** · Two lines, page-style.
- **D375 Notes as:** Quarters in 4/4 bars (rec) · **Whole notes, no bars**.
- **D376 Feedback** (the question said each note is timed from the previous one played): Colour the notes (rec) ·
  **Keep pop-up + trail** · Colours + trail.
- **D377 Note choice:** **Random, adaptive (rec)** · Melodic · Setup switch.
- **D378 Old rounds:** Start fresh (rec) · **Keep them together**.
- **D374 Played notes:** **Dimmed (rec)** · Unchanged · Hidden. **Motion:** **Quick glide (rec)** · Jump · Slower glide.
Owner, trying the first build: "the notes are too far apart visually" (about 6 staff spaces from note to note). Asked:
About 3/4 as far (rec) · About half as far · Fixed, even steps → "should be configurable as a visual in the top bar while
playing" → D379. Owner, on the results screen: "there is this bug in the end screen where some of the staff lines aren't
shown" → a bug in the shape shader (PV357); the slowest notes are drawn like the row since (PV356).

### Round 88 (2026-12-09): sight-reading's Listen mode
Owner: "next, add a mode in sightreading where it instead of showing you the note on the sheet, it plays the note only for
you to hear."
- **D380 Where:** **Setup switch (rec)** · Own main-menu entry.
- **D381 Staff:** **Written once found (rec)** · Nothing until the end · A placeholder.
- **D382 Replay:** Key + after wrong key (rec) · Key only · Repeats by itself → owner: "no repeats".
- **D298 Octave, listening:** **Exact key (rec)** · Any octave.
- **D384 Reference:** **Reference note first (rec)** · No reference.
- **D383 Wrong key:** Red ghost (rec) · **Ghost + higher/lower** · Nothing.
- **D385 Timing:** **When it starts sounding (rec)** · From the previous hit.
- **D386 Sound:** **Like a struck key (rec)** · Held until found · Short.
Owner, during the round: "i think the scale of the sheet should also be able to be controlled while playing, not just in
the settings" (Ctrl+= / Ctrl+- already zoomed everywhere, with nothing on screen) → D387.
- **D387 Where:** **Sight-reading's top bar (rec)** · Also the play screen's control bar.
- **D387 Shared:** **One size everywhere (rec)** · Sight-reading's own.
Owner, trying Listen: "the sound of me playing and mixes the with the played sound. how to solve this correctly" → D388.
- **D388:** **Cut it when you play (rec)** · Mute keys while it rings · Shorter note · Different instrument.

### Round 89 (2026-12-09): the file name on song select's cards
Owner: "the filename must be present on the piece in the play menu small, so you can see which file this was."
- **D389 Where:** **Right end of line 2 (rec)** · A third line (taller cards) · Instead of MIDI/MusicXML.
- **D389 Which name:** **File name only (rec)** · Full original path.
- **D389 Panel:** **Card only (rec)** · Card and panel.

### Round 90 (2026-12-09): osu!'s judgement colours
Owner: "the perfect/good/ etc. colors are incorrect. they should be the same as osus" → D390 (the colours from osu!lazer's
source, `OsuColour.ForHitResult`).
- **D390 Miss:** Its own theme colour (rec) · **Change "Bad"** · Keep "Bad".
- **D390 Saved themes:** **Replace the old defaults (rec)** · Keep saved (as D345).
- **D390 Slow answers in sight-reading:** **Meh's yellow (rec)** · Good's colour · A fixed amber.
- **D390 Grades:** **Follow the judgements (rec)** · osu!'s grade colours.

Owner: "why do i not get S speed in the sightreading"; told there were no grades there: "but we already have grading,
they are literally colored" (the speed had three colours: green, Meh's yellow, red; none of them Perfect's) → D391.
- **D391 Steps:** **Perfect < 400, Great < 600, Good < 800, Meh < 1600 ms (rec)** · 300/500/800/1600 · 500/800/1200/2000.
- **D391 Labels:** **Colour only (rec)** · The word in the pop-up.

### Round 91 (2026-12-14): the timing of scored runs
Owner: "investigate the play scoring system. right now the timing feels completely, off, i hit the notes dead center and
get a meh or other, and it's inconsistent. even doing the calibration wizard does not help." Measured: the MIDI timestamps
(within 0.1 ms) and the audio clock (within 3 ms) are fine; the playhead stood at the noteheads' left edge when they were
due. No offset can make up for that, as the sheet moves at a different speed at every note. Proposed, and "yes fix it":
- **D392 Playhead:** **The middle of the notehead** on the play screen and in song select's preview, judging unchanged.
- **D393 Wizard:** **The player's keys silent** while it measures.
Open: a run that starts right on a note has it due the moment the sheet starts to move (D242's silent lead-in), and a press
a little early, still in the lead-in, isn't taken.

### Round 92 (2026-12-14): vanishing notes in sight-reading
Owner asked what trains sight-reading better than the trainer ("all options are open, even crazy sounding things"); of the
ideas picked vanishing notes: "in the sight reading trainer, add a configuration where you can choose how many notes are
invisible, then when you start the sight reading trainer it gives you a 3s grace where all notes are visible, and then the
first X notes go invisible." (D394-D396 are skipped: those numbers were used for work that isn't in this repository.)
- **D399 Wrong key:** **Show it until played (rec)** · Flash it briefly · Stay hidden.
- **D398 Grace:** **Look only, then go (rec)** · Can start early · After "Get ready".
- **D400 Played notes:** Comes back dimmed (rec) · **Stays invisible**.
- **D401 Statistics:** **Chart apart, notes shared (rec)** · Both apart · All together.

### Round 93 (2026-12-14): a choppy sheet, Space for the preview
Owner, playing a MusicXML piece: "it is very choppy, i mean the sheet doesn't move smoothly" → a bug (PV377). Then:
- **D402 Space:** **pauses and plays the preview.**

## 4. Pending proposals

None. All proposals from the planning session (P01–P12) were decided in rounds 13–16 (D49–D62). PV47 (menu
navigation by keyboard/MIDI) was decided in round 25 (D98–D100).

### Not yet discussed (raise these before building the affected part)
All items from the earlier list were decided in rounds 17–22. These remaining details are formulas and
values to **propose to the owner when that part is implemented**:
- The "steep accuracy factor" in pp (D84) and how total pp maps to player level / rank (D67, D81).
- The automatic difficulty algorithm's exact features and weights, and the star scale (D73).
- Exact "wide window" sizes for ornament judging (D71).
- Which GLFW binding variant (`c3lang/glfw` vs `c3lang/glfw34`) to use, after inspection (D75).
- Mastery display details: where mastery appears besides song select (D45, D80), now that the dashboard
  has no mastery overview (D81).
- Launchkey button/pad MIDI messages (to be captured in the bindings milestone, D74).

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

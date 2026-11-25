# Milestone 2 plan: sheet music first (D121–D142)

Decided 2026-11-24 in rounds 29–30 of `DECISIONS.md`. This file is the working plan; decisions stay in
DECISIONS.md, small choices made while building go to PROVISIONAL.md (PV74 onwards) for review.

## Goal

Practise pieces from **sheet music**: a horizontal scroll view of the grand staff (D125) with a fixed playhead
(D129), engraved by our own engraver (D09) with the full notation scope of D33 (D126), for MusicXML files and
for MIDI files through our MIDI→sheet converter (D127, D24). A play screen with **Wait mode** and **Listen
mode** and the practice tools (D132), reached through an osu!-like main menu (D124) and the song-select
carousel (D80, D122).

Not in milestone 2: page view (D08, later), edit mode (D82, next milestone, D136), falling blocks (D123),
scored modes and judging (D10/D44/D51/D52), results screen (D79), run history and stats (D13), calibration
wizard (D72), difficulty rating (D73).

## Build order (D142: thin slice first; D147 moves step 4 before step 2)

Each step ends usable and tested (unit tests + layout snapshot tests, D36; self-test screenshots).

1. **Core notation on the scroll view (MusicXML).**
   - Score model for notation: rests, beams (from the file, D128), stem directions, printed accidentals,
     clef changes, key/time signature changes per measure, barline types; importer extended accordingly.
   - Engraver core: horizontal spacing (duration-based, collision-aware), grand staff with brace and connected
     barlines, clefs, key and time signatures, noteheads, ledger lines, accidentals, dots, stems, flags,
     beams, ties, rests, multiple voices per staff, tuplets with brackets/numbers, barlines, repeat signs,
     voltas, D.C./D.S./Coda/Fine text — laid out in playing order with repeats written out (D39).
   - Scroll view: fixed playhead at about a third of the width, smooth gliding, staff size setting and zoom keys
     (D138), culling of off-screen measures.
   - Layout snapshot tests: engraving positions dumped as text and compared (D36).
2. **Play screen with Wait + Listen (MusicXML).**
   - Listen mode: FluidSynth plays the score on the audio clock (D46); the sheet follows.
   - Wait mode (D28): the chord to play is highlighted (pink right / blue left hand, D130), the keyboard strip
     under the staves shows its keys and the keys pressed; completing the chord (all notes held together, any
     order) glides on; wrong notes show as red ghost noteheads and red keys, never blocking (D131).
   - Tempo % (D26 steady by default, rubato toggle per piece), metronome, count-in (D20).
   - Pause menu: Continue / Restart / Options / Quit (D139); options panel before starting (D137).
   - Binding context switches to PLAY while playing (D100, D114).
3. **Rest of D33:** grace notes and ornaments (trill, turns, mordents, arpeggio, tremolo), expression marks
   (dynamics, hairpins, slurs, articulations, fermatas), pedal marks (D35, shown), ottava lines, cross-staff
   notes and beams, fingering.
4. **MIDI→sheet converter (D24):** measures from time signatures; adaptive per-beat quantization including
   triplets/sextuplets (D133); up to two voices per staff (D134); context-aware spelling with key detection
   when the file has none (D135); beaming by our own rules (no hints in MIDI); hands from D23.
5. **Practice tools:** loop a bar range with count-in each pass (D12), set by keys at the playhead (D86) or by
   dragging across bars (D141); hands separately with the other hand auto-played and greyed (D68), running in
   tempo after your chord in Wait mode (D140); saved segments per piece with the D70/D86 keys.
6. **Main menu + song select:** main menu Play / Import / Settings / Bindings / Quit with Settings → Diagnostics
   (MIDI monitor, audio test) and debug-only test screens (D124); osu!-style carousel with search, sort and
   filters (D80; stars, grades and mastery appear once those exist).

## Status

- **Step 1 built (2026-11-24):** score model + MusicXML import of rests, clefs, beams, stems, printed
  accidentals, tuplet marks and barline styles; `src/engrave/` (engraver, generated glyph table); the scroll view
  (`src/app/sheet_view.c3`, test screen "Sheet music"); unit + layout snapshot tests (`test/engrave/`,
  `test/data/engrave/*.txt`, rewrite with `MTRAIN_UPDATE_SNAPSHOTS=1`). The whole Liszt Rhapsody No. 2 as
  converted by MuseScore (462 measures, ~26 000 symbols) engraves in about 0.1 s. Details and known gaps:
  PV74–PV78.
- **MuseScore look (D143–D148, 2026-11-24):** Leland replaces Bravura; spacing, gaps and thicknesses measured from
  MuseScore's output; autoplaced staff distance; MuseScore-style rest placement with several voices; clef changes
  before the barline; paper colour option; Edwin for tuplet/bar numbers and text (D150); staff distance fits the
  widest passage (D149). Whole piece now ~0.19 s (two passes for the staff distance). PV79–PV87.
- **Step 4 built (2026-11-24, moved ahead by D147):** the MIDI→sheet converter (`src/convert/`, D151–D154):
  rhythm, tuplets, two voices, lengths with staccato, spelling, key detection, clefs; tests in `test/convert/`
  and the `converted` layout snapshot. PV88–PV99; open: free performances need beat tracking (PV99).
- **Step 2 built (2026-11-24):** the play screen with Wait and Listen modes (`src/play/` timeline + session,
  `src/app/play_screen.c3`), sample-accurate scheduled audio, steady-per-section tempo (D156), count-in,
  metronome, options panel and pause menu; reached from the Library's Play button. Tests in `test/play/`; PV100–PV105.
  Reworked after the owner's review (D157–D160): Wait / Listen / Muted per hand (D140 in tempo), the slide-down
  control bar instead of the options panel, hand colours on the keyboard strip, stricter chord rule. PV106–PV110.
- **Step 3 built (2026-11-25, owner: "finish number 3 first, then 5 and 6"):** grace notes, ornaments (trills with
  wavy lines, turns, mordents, arpeggios, tremolos), articulations, fermatas, fingering (setting, D168), slurs,
  dynamics, hairpins, words and metronome marks, ottavas, pedal marks (D166, also from MIDI, D167), cross-staff
  notes and beams (D165) — `src/engrave/{grace,marks,lines}.c3`; played out in Listen mode and as steps in Wait
  mode (D162–D164, `src/play/ornaments.c3`). Fixture `test/data/engrave/notation.musicxml` and the `notation`
  snapshot. PV112–PV125.
- **Step 5 built (2026-11-25):** loops over bars (keys, right-drag D170, draggable edges), count-in each pass in
  tempo, saved segments with their hand modes and tempo (D172) in the control bar (D171) and on the minimap, keys
  1–9, ← / →, [ ], S, L, Shift+← / → (`src/app/play_practice.c3`, `Session.set_loop`). PV126–PV131.
- **Step 6 built (2026-11-25):** the main menu (D174, logo + buttons; Settings → Diagnostics; developer test
  screens in debug builds) and song select (D80: carousel, search, sort by title / composer / last played
  (D175), a soft preview from the start (D176), remove with a confirm (D177)) — `src/app/main_menu.c3`,
  `src/app/song_select.c3`. PV132–PV138. **Milestone 2 is complete** (pending the owner's review).
- **Symbol info built (2026-11-25, D178-D186):** every engraved item carries what it is and what it belongs to
  (`What` / `Item.ref`, shown in the layout snapshots); `Engraving.item_at` / `symbol_items` find the symbol under
  the mouse; `src/help/symbols.c3` explains it (name, text, facts from the score, glossary) from the i18n file;
  the play screen's side panel, glide and hover highlight are in `src/app/play_info.c3`. Tests in `test/help/`,
  self-test shot `play-info`. PV139-PV147.
- **Colours and folders (2026-11-25, D187-D190):** seven more theme colours, shades derived from the theme, the HSV
  colour picker popup in Settings, folders that open in the file manager. PV148-PV150.
- **After that (2026-11-25):** playback fixes (D191–D192), right click and keyboard switch (D193–D194), playable key
  range (D195–D202), text encoding of older files (PV163).
- **Milestone 2 is complete (D203, 2026-11-25).** Bug fixes left from it come along the way; the provisional choices
  PV70 onwards and the "to propose" items below are still open for review. The count-in of steps 2 and 5 was removed
  afterwards (D204). Next: milestone 3, statistics (D205).

## To propose to the owner when the step is built

- Spacing details (minimum distances, duration-to-space curve), staff size default, playhead position.
- Count-in length and whether the metronome runs in Wait mode.
- Bar numbers in the scroll view; how repeats/voltas look when written out.
- Quantization tolerance, voice-separation and key-detection details for the converter.
- Carousel card contents and the sort/filter set available before stats exist.
- Whether converted MIDI scores are cached per piece.

## Notes for step 1 (found 2026-11-24, before coding started)

- The MusicXML importer drops rests and has no clefs, beams, stem directions, printed accidentals, barline
  styles or tuplet start/stop; the score model already has note types, dots, tuplet ratios, voices, staff,
  fingering, ornaments and articulations.
- (Superseded by D148: Leland replaced Bravura; same SMuFL metadata format.) Bravura.json provides engravingDefaults (staff line 0.13, stem 0.12, beam 0.5 / spacing 0.25, leger line 0.16
  + extension 0.4, barlines 0.16 / 0.5, tie mid 0.22), glyph bounding boxes and anchors (e.g. noteheadBlack
  stemUpSE 1.18,0.168 / stemDownNW 0,-0.168). Plan: a committed script generates a small C3 table of the glyphs
  mtrain uses instead of parsing the 1.2 MB JSON at runtime.
- `mscore` (MuseScore 4.7.7) is installed and can export MusicXML (e.g. from the Liszt MIDI) as realistic test
  material besides hand-written fixtures.

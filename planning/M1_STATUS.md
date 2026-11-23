# Milestone 1 status (foundations, D40/D60)

Built during the overnight session 2026-11-23/24 while the owner was away. Every step from D60 is implemented,
has a test screen in the app (hub → screen) and unit tests. **All implementation choices not covered by
`DECISIONS.md` are logged in `PROVISIONAL.md` (PV01–PV61) and need the owner's review.**

## What exists

| Step (D60) | Code | Test screen | Verified by |
|---|---|---|---|
| a) window, GL 3.3 renderer, frame limiter | `src/gfx/window.c3`, `renderer.c3`, `frame_limiter.c3`, `png.c3` | Renderer | screenshot; FPS cap measured at exactly refresh + 100 (160 fps on a 60 Hz screen); unit tests |
| b) SDF text, Nunito + Bravura | `src/gfx/font.c3`, `csrc/font_shim.c`, `src/app/fonts.c3` | Text & music font | screenshot (clef, accidentals, noteheads, rests, time signature); glyph cache cuts startup CPU 0.66 s → 0.21 s |
| c) own UI + ImGui overlay | `src/ui/*.c3`, `src/app/debug_overlay.c3`, `csrc/imgui_glue.cpp`, `scripts/build_imgui.sh` | UI widgets; F12 overlay (debug build) | headless UI unit tests with simulated input; F12 via real (simulated) key press |
| d) ALSA MIDI + monitor | `src/midi/midi.c3`, `alsa.c3` | MIDI monitor | tests against the real ALSA sequencer: notes/CC/pitch bend, kernel timestamps within the send window, hot-plug, manual disconnect, MIDI out |
| e) miniaudio + FluidSynth + metronome | `src/audio/*.c3`, `csrc/audio_shim.c`, `src/play/clock.c3` | Audio & metronome | offline mixer tests: clicks land on the exact sample, accent, synth note on/off, live MIDI, UI sounds, volume, audio clock; null-device test; one silent run on the real PipeWire device |
| f) storage, XDG paths, string table | `src/store/*.c3`, `src/stats/history.c3`, `src/i18n/i18n.c3`, `resources/i18n/en.ini` | Settings & storage | INI/CSV/settings/history/XDG/string-table tests incl. hand-edited garbage and crash-cut CSV lines |
| g) bindings + editor | `src/bind/*.c3` | Bindings | tests for trigger parsing, defaults (D58/D86), exact modifiers, MIDI note/CC/program, bound-note filtering, persistence; end-to-end MIDI capture through the UI |
| h) MIDI/MusicXML import → score model, library | `src/score/score.c3`, `src/import/*.c3`, `src/library/library.c3` | Library & import (piano-roll preview) | tests with synthesized MIDI files, a hand-written MusicXML fixture (`test/data/features.musicxml`), `.mxl`, repeats/voltas/D.C./D.S., library import/dedupe; the owner's Liszt MIDI (6760 notes, 8:46) and MuseScore's MusicXML/MXL export of it |

Totals: **41 unit tests passing** (`c3c test mtrain`), `scripts/selftest.sh` renders all 9 screens headless,
an AddressSanitizer run of every screen is clean, leak detection finds nothing in mtrain's own code, and
resident memory stays flat over 20 s on the busiest screens.

## Known limitations (deliberately left for later)

- **Memory:** with the Salamander SoundFont mtrain uses ~1.45 GB RAM (FluidSynth keeps the whole 1.2 GB file
  in memory; its "dynamic sample loading" option made no difference for a piano preset).
- **Audio latency on this PipeWire setup:** ~16 ms device buffer with the default (PulseAudio) backend; see PV33.
- **Text:** no kerning for fonts that kern via GPOS (Nunito); one 2048² glyph atlas page; no fallback font
  for missing symbols (e.g. ♪ in Nunito).
- **MIDI import spelling** uses the key signature only (F instead of E♯); real spelling and quantization are
  part of the MIDI → sheet converter (D24).
- **MusicXML:** first part only; no lyrics/chord symbols; tempo from `<sound tempo>` only.
- **Settings screen** cannot switch audio backend or SoundFont (edit `settings.ini`, restart).
- **Play-mode actions** (play/pause, segments, tempo, hands, ...) are bindable but do nothing yet.
- **Menus are mouse-driven**; navigating menus with keys/MIDI is not an action yet (PV47).

## Needs the owner

1. Review `PROVISIONAL.md` — confirm, change or reject each item (confirmed ones move into `DECISIONS.md`).
2. D75 asks the owner to confirm the GLFW binding variant: `c3lang/glfw` was chosen (PV02).
3. Whether menus must be navigable by keyboard/MIDI (PV47), and whether F11 should stay a default binding (PV22).
4. Audio latency: keep miniaudio's default backend, or tune PipeWire / prefer ALSA (PV33).
5. The 1.45 GB RAM use with Salamander — acceptable, or consider another piano sound source later.
6. What milestone 2 is (D60 only defines milestone 1).

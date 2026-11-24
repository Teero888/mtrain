# mtrain

A game-like (osu!-style) piano trainer: import MIDI or MusicXML pieces, practise them as **sheet music** or
**falling blocks**, drill segments, and track your progress. Every action can be bound to keyboard keys and MIDI
controls. Written in [C3](https://c3-lang.org/), Linux first.

Status: **milestone 1 (foundations)** — renderer, text, UI, MIDI, audio, storage, bindings and import, each
with a test screen. No play modes yet. Design decisions live in [`planning/DECISIONS.md`](planning/DECISIONS.md).

## Requirements (Arch Linux)

- `c3c` (0.8.6), `glfw`, `fluidsynth`, `alsa-lib`, `fontconfig` (fallback fonts for characters the bundled fonts lack)
- `clang` (for the Dear ImGui debug overlay of the debug build)
- a SoundFont: Salamander Grand Piano, FluidR3 or freepats in `/usr/share/soundfonts/` (or set one in settings)
- for the headless self-tests: `xorg-server-xvfb`; optional `xdotool`

Third-party code (miniaudio, stb_truetype, Dear ImGui, cimgui, the C3 GLFW/OpenGL bindings) and the fonts
(Nunito, Leland, Edwin, Noto Sans Symbols 1 and 2) are committed in `lib/` and `resources/`.
`scripts/gen_smufl_meta.py` (regenerates the engraver's font tables) needs `python-fonttools`.

## Build and run

```sh
c3c build mtrain                         # release build -> build/mtrain
./build/mtrain

scripts/build_imgui.sh                   # once: builds build/imgui/libmtimgui.a
c3c build mtrain-debug                   # debug build with the F12 developer overlay
```

Command-line options:

| Option | Meaning |
|---|---|
| `--selftest <screen>` | start on a test screen: `hub renderer text ui midi audio settings bindings library` (uses the silent audio device) |
| `--screenshot <file.png> --frames <n>` | render n frames, save the last one as PNG, exit |
| `--size <w>x<h>` | window size |
| `--overlay` | open the debug overlay at startup (debug build) |
| `--null-audio` / `--real-audio` | force the silent / real audio device |
| `--audio-backend default\|alsa\|pulse\|jack` | override the audio backend from the settings |
| `--inspect <file>` | import a MIDI/MusicXML file and print a summary, no window |
| `--browse <dir>` | open the file browser in `<dir>` at startup |

Default keys: Esc back, F11 borderless fullscreen, F12 debug overlay; everything is rebindable on the
Bindings screen. The whole UI works without a mouse: arrows, h/j/k/l or Ctrl+B/N/P/F move between widgets,
Tab/Shift+Tab go in order, Enter/Space activate (Enter starts editing a text field), ←/→ change sliders,
Ctrl+S/Ctrl+R search the screen's items. Hold Shift while dragging a slider or scrollbar to move 10× slower.
Ctrl+Shift+F (or Settings → Show FPS) shows the FPS and a frame-time graph in the top-right corner. To import pieces, use **Browse…** on the Library screen (the in-app file browser: type to
filter, ↑/↓ and Shift to select, Enter to open or import, Backspace for the parent folder, Ctrl+H hidden files,
Ctrl+L to type a path), type a path, or drop MIDI/MusicXML files onto the window.

## Tests

```sh
c3c test mtrain        # unit tests (uses the ALSA sequencer; the audio tests use freepats if installed)
scripts/selftest.sh    # renders every test screen and the file browser headless into build/shots/*.png
```

## Files

| Path | Contents |
|---|---|
| `~/.config/mtrain/settings.ini`, `bindings.ini` | settings and bindings (plain text, editable) |
| `~/.local/share/mtrain/songs/<hash>/` | imported pieces + `piece.ini` |
| `~/.local/share/mtrain/runs.csv`, `practice.csv` | run history and practice time |
| `~/.cache/mtrain/glyphs/` | glyph atlas cache |

## Licence

AGPL-3.0-only — see [`LICENSE`](LICENSE). Bundled third-party components keep their own licences
(see the licence files next to them).

# mtrain

A game-like (osu!-style) piano trainer: import MIDI or MusicXML pieces, practise them as **sheet music** or
**falling blocks**, drill segments, and track your progress. Every action can be bound to keyboard keys and MIDI
controls. Written in [C3](https://c3-lang.org/), Linux first.

Status: **milestone 2 (sheet music)** — main menu, song select, the engraved sheet music (MusicXML, and MIDI
through mtrain's own converter) and a play screen with Wait and Listen modes per hand, loops and saved segments; click any symbol in it to learn
what it is and how to play it.
No scoring yet. Design decisions live in [`planning/DECISIONS.md`](planning/DECISIONS.md).

## Requirements (Arch Linux)

- `c3c` (0.8.6), `glfw`, `fluidsynth`, `alsa-lib`, `fontconfig` (fallback fonts for characters the bundled fonts lack),
  `libx11` and `libxext` (keeping the monitor on while you play)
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
| `--selftest <screen>` | start on a screen: `menu songs hub renderer text ui midi audio settings bindings library sheet` (uses the silent audio device) |
| `--play <file>` | open a piece on the play screen (a file inside the library keeps its setup and segments) |
| `--play-info <kind>` | with `--play`: open the symbol info of the first symbol of a kind (`notehead`, `key_sig`, `slur`, ...) |
| `--pick-color <key>` | open Settings with the colour picker on a theme colour (`accent`, `panel`, ...) |
| `--sheet <file>` | show a piece on the sheet-music test screen |
| `--screenshot <file.png> --frames <n>` | render n frames, save the last one as PNG, exit |
| `--size <w>x<h>` | window size |
| `--overlay` | open the debug overlay at startup (debug build) |
| `--null-audio` / `--real-audio` | force the silent / real audio device |
| `--audio-backend default\|alsa\|pulse\|jack` | override the audio backend from the settings |
| `--inspect <file>` | import a MIDI/MusicXML file and print a summary, no window |
| `--browse <dir>` | open the file browser in `<dir>` at startup |

Default keys: Esc back, F11 borderless fullscreen, F12 debug overlay; everything is rebindable on the
Bindings screen. Playing: Space play/pause, R restart, ↑/↓ tempo, H hands, M metronome, L loop, [ / ] loop start /
end at the playhead, S save the loop as a segment, 1–9 segments, ←/→ previous / next segment, Shift+←/→ bars;
right-drag across bars on the sheet to mark a loop; click a symbol (without dragging) to see what it is and how to
play it (Esc closes the panel). The whole UI works without a mouse: arrows, h/j/k/l or Ctrl+B/N/P/F move between widgets,
Tab/Shift+Tab go in order, Enter/Space activate (Enter starts editing a text field), ←/→ change sliders,
Ctrl+S/Ctrl+R search the screen's items. Hold Shift while dragging a slider or scrollbar to move 10× slower.
Ctrl+Shift+F (or Settings → Show FPS) shows the FPS and a frame-time graph in the top-right corner. To import pieces, use **Import** in the main menu (the in-app file browser: type to
filter, ↑/↓ and Shift to select, Enter to open or import, Backspace for the parent folder, Ctrl+H hidden files,
Ctrl+L to type a path), type a path, or drop MIDI/MusicXML files onto the window. In Settings, a colour's swatch
opens a colour picker (changes show at once; Save keeps them), and a click on a folder opens it in your file manager.
Settings → Keyboards sets the keys your MIDI keyboard has (type the lowest and highest note, or Detect and play
them): notes outside it are played for you in Wait mode, dimmed on the sheet, and the keyboard strip shows only
your keys.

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

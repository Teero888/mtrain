# Provisional decisions (need owner review)

Made autonomously during the overnight session (2026-11-23/24) while the owner was away, as agreed
("decide provisionally, log for review"). Each item is the simplest reversible option. **None of these is a
final decision.** Confirm, change or reject them; confirmed items move into `DECISIONS.md`.

Format: **choice**, then alternatives considered and why this was picked.

**Review status (round 27, 2026-11-24):** PV01–PV69 were reviewed. All are confirmed as written except
PV15 → D116, PV18 → D117, PV31 → D118, PV33 → D110, PV50 → D114, PV52 → D115, PV61 → D119 (see DECISIONS.md).
New provisional choices continue at PV70.

## Dependencies and layout

- **PV01 Dependency versions:** miniaudio 0.11.26, stb_truetype v1.28 (nothings/stb commit 6b5799b),
  Dear ImGui v1.93.0, cimgui commit c4461a7 (generated for ImGui 1.93.0), Bravura 1.482, Nunito from
  googlefonts/nunito `main`, C3 vendor bindings `c3lang/glfw` 1.0.0 and `c3lang/opengl` 1.0.0.
  Alternative: older/pinned LTS versions. Picked: latest releases at the time.
- **PV02 GLFW binding variant (D75 asks the owner to confirm):** **`c3lang/glfw`**. `c3lang/glfw34` was
  byte-identical except for its module name, so it was removed. The binding ships a bundled static
  `linux-x64/libglfw.a`, which the linker preferred over the system library; it was **deleted** so the
  system libglfw 3.5.1 is linked, as D02/D31 say. (Windows/macOS binaries in the binding were left untouched.)
- **PV03 Fonts live in `resources/fonts/`**, not `lib/` (they are assets, not code). Licences sit next to
  them (`Bravura-OFL.txt`, `Nunito-OFL.txt`).
- **PV04 Nunito static instances:** stb_truetype cannot use variable-font axes (it would render the
  default instance only), so `Nunito-Regular/SemiBold/Bold.ttf` (wght 400/600/700) were generated locally
  from the variable font with fontTools' instancer. Alternative: ship the variable font and use one weight.
- **PV05 Own C glue:** small C files we write live in **`csrc/`** (compiled via `c-sources`), e.g. wrappers
  that keep big C structs (miniaudio, stb_truetype) out of C3 bindings. The one-line implementation files for
  single-header libraries sit next to them in `lib/` (`lib/stb/stb_truetype.c`, `lib/miniaudio/miniaudio.c`).
- **PV06 Build targets:** `mtrain` (release, `-O2`) and `mtrain-debug` (default `-O0`, feature `IMGUI`,
  links `build/imgui/libmtimgui.a` + `stdc++`). Tests run with `c3c test mtrain`.
- **PV07 Licence header wording (D66):** `// SPDX-License-Identifier: AGPL-3.0-only` and
  `// Copyright (C) 2026 Teero888` at the top of every source file we write (C3 and C). Vendored files keep
  their own headers. `project.json` authors set to `Teero888`.

## Rendering (milestone step a)

- **PV08 Renderer design:** one batched "uber" shader, 40-byte vertices, up to 16384 quads per draw call;
  shapes (rounded boxes, circles, capsule lines) are drawn as signed-distance fields in the fragment shader
  for anti-aliasing without MSAA. Coordinates are logical units; logical = framebuffer pixels / content scale
  (D61's manual multiplier will multiply into that scale).
- **PV09 Frame limiter:** sleep until ~1.5 ms before the frame deadline, then busy-wait; resynchronise
  instead of "catching up" after stalls longer than 4 frames. Costs a little CPU for precise pacing.
- **PV10 Command-line test flags:** `--selftest <scene> --screenshot <file.png> --frames N --size WxH`, used to
  render test scenes headless (Xvfb) and compare screenshots.
- **PV11 Screenshots:** own minimal PNG writer (stdlib deflate + CRC32 + Adler-32), no extra dependency.

## Text (milestone step b)

- **PV12 Own SDF generator** (`csrc/font_shim.c`): stb_truetype's `stbtt_GetGlyphSDF` silently ignores cubic
  curves, so Bravura (an OpenType/CFF font) rendered garbled. Outlines are now flattened to line segments and
  the distance field is computed directly (same conventions as stb's). The font files stay unmodified;
  converting Bravura to TrueType would have created a modified font, which its OFL Reserved Font Name
  ("Bravura") forbids under that name.
- **PV13 Glyph atlas:** one shared 2048×2048 single-channel texture with shelf packing. If it ever fills up,
  new glyphs are skipped with a warning (no second atlas page yet).
- **PV14 Glyph cache file:** `~/.cache/mtrain/glyphs/<font>-<fnv64 of font file>.sdf`, little-endian binary,
  format version 2; written on shutdown through a temp file + rename. Stale or broken caches are ignored.
- **PV15 Kerning:** only the legacy `kern` table that stb_truetype reads; fonts that kern only via `GPOS`
  (Nunito, probably) render without kerning for now.
- **PV16 Resource directory lookup:** `$MTRAIN_RESOURCES`, then `<executable dir>/../resources`, then `./resources`.
- **PV17 Text API units:** font sizes are em sizes (like CSS `font-size`); `Renderer.text()` takes the top-left
  of the line box, `Renderer.glyph()` takes the pen position on the baseline (used for music symbols).
- **PV18 Missing glyphs** show the font's "missing" box (e.g. ♪ in Nunito); no font fallback chain yet.
- **PV19 Editor support:** a `compile_flags.txt` in the repo root gives clangd the C include paths.

## UI (milestone step c)

- **PV20 Default theme colours (D17):** background gradient #241e3c → #0e0d16, panels #221f32, accent pink
  #ff66aa, second accent blue #66ccff, text #f5f5fa, dimmed text #a09eb4; corner radius 12, text 18 px,
  widget height 40. Colours become user-configurable through settings in step f.
- **PV21 Widget set:** label, heading, panel, button (pill with hover glow/lift), toggle switch, slider,
  selectable list row, single-line text input (caret, UTF-8 aware backspace/delete, arrows, Home/End,
  Ctrl+V paste), vertical scroll area with scrollbar. Ids are hashed from labels; "Label##suffix" shows
  "Label" but gets its own id (like Dear ImGui).
- **PV22 Test hub:** the app starts on a hub screen listing one test screen per milestone step; Esc returns to
  the hub. **F11 toggles borderless fullscreen** (not in D58's default set; becomes a bindable action in step g).
- **PV23 Debug overlay contents:** FPS + frame-time graph, draw calls/quads, framebuffer size and scale,
  monitor refresh rate, FPS cap slider, UI scale multiplier (D61), borderless checkbox, ImGui demo window.
  ImGui's `imgui.ini` writing is disabled. `--overlay` opens it at startup (for screenshots).
- **PV24 Memory:** every frame runs inside a temp-allocator `@pool`, so per-frame temporary strings are freed
  automatically at the end of each frame.
- **PV25 Headless renderer** (`gfx::headless = true`): no OpenGL calls, used by UI unit tests.
- **PV26 ImGui glue in C++** (`csrc/imgui_glue.cpp`): frame setup and "wants mouse/keyboard" queries, so the C3
  side never mirrors ImGui's large IO struct; widgets are called through cimgui directly.

## MIDI (milestone step d)

- **PV27 One ALSA client** named "mtrain" with ports "mtrain in" and "mtrain out" (D03's MIDI out). A mutex
  guards the sequencer handle between the reader thread and the main thread (short critical sections).
- **PV28 Auto-connect:** every readable MIDI source is connected automatically, except mtrain itself, the
  ALSA "System" client and the kernel's "Midi Through" port. The monitor screen can toggle each source; those
  choices are not saved yet (settings arrive in step f).
- **PV29 Timestamps:** subscriptions use a real-time ALSA queue, so the kernel stamps events on arrival; stamps
  are converted to CLOCK_MONOTONIC with an anchor re-measured every second. Events sent straight to our port
  without a subscription (e.g. `aseqsend`) fall back to the time the reader thread saw them.
- **PV30 Event queues:** lock-free single-producer/single-consumer rings of 4096 events; one for the main
  thread, plus an optional second one for the audio thread (live playing, step e). Overflow drops and counts.
- **PV31 Ignored messages:** SysEx, MIDI clock, active sensing and other system messages are dropped for now.
- **PV32 Test screen:** "MIDI monitor" lists sources with connect switches, shows the last 200 events with
  their source, counters and the pickup latency, and can send a test note to "mtrain out".

## Audio (milestone step e)

- **PV33 Stream format:** 48 kHz, stereo float, requested period 256 frames (~5.3 ms), miniaudio's
  low-latency profile. On this PipeWire system the backends actually granted: PulseAudio 768×1 = 16 ms
  (miniaudio's default choice), ALSA 256×3 = 16 ms with 5.3 ms callbacks, JACK 1024×1 = 21.3 ms. Default
  stays miniaudio's order; `--audio-backend default|alsa|pulse|jack` overrides it (becomes a setting in step f).
  Lower latency would need PipeWire tuning (e.g. a smaller quantum) — an owner decision.
- **PV34 Live playing:** MIDI events go from the MIDI thread straight to the audio thread through a second
  lock-free queue and are applied at the start of the next block (lowest latency; up to one block of jitter).
  The audio test screen can turn this off.
- **PV35 SoundFont loading:** in a background thread at startup (Salamander, 1.2 GB, loads in a few seconds);
  the synth stays silent until it is ready. Changing the SoundFont at runtime is not supported yet.
- **PV36 FluidSynth settings:** gain 0.4 (measured earlier: loud chord ≈ −6.7 dBFS), polyphony 256, chorus off,
  reverb on, no FluidSynth audio drivers registered (mtrain renders it itself; this also silences its driver
  probing spam).
- **PV37 Synthesized sounds:** metronome = decaying sine clicks, 1760 Hz accented downbeat / 1175 Hz other
  beats, 35–45 ms; UI sounds: CLICK (short 2.4 kHz blip, on every button/toggle/list click), CONFIRM (two
  rising tones), COMBO_BREAK (falling 320→110 Hz). Up to 16 simultaneous blips.
- **PV38 Command path:** main thread → audio thread through a lock-free command ring (notes, CCs, metronome,
  UI sounds, master volume); the audio thread never allocates.
- **PV39 Self-tests use the silent "null" audio device** unless `--real-audio` is given, so automated runs
  never make sound.

## Storage, settings, string table (milestone step f)

- **PV40 Own INI reader/writer** (`src/store/ini.c3`): the stdlib INI parser is fine, but its writer goes
  through a hash map (key order and comments lost), which is bad for hand-edited files. Ours keeps file order,
  writes a comment above sections, and writes atomically (temp file + rename).
- **PV41 Own CSV with quoting** (`src/store/csv.c3`): the stdlib CSV reader only splits on commas, but segment
  names (D10) may contain commas/quotes. RFC 4180-style quoting; an unfinished last line (crash) is skipped.
- **PV42 settings.ini layout and defaults:** `[display]` window_mode=windowed, fps_cap=auto (= refresh + 100;
  0 = unlimited), vsync=false, ui_scale=1 · `[audio]` backend=default, soundfont=auto, master/ui/metronome
  volume=1, ui_sounds=true · `[midi]` auto_connect=true, disabled_sources= · `[timing]` audio/visual
  offset 0 ms · `[gameplay]` difficulty=5 on a **0–10 scale (5 = medium, D44)**, ramp_min=40, ramp_max=100 ·
  `[replays]` auto_save_pb=true · `[interface]` language=en · `[theme]` 11 colours as #rrggbbaa.
  Invalid values fall back to defaults; numbers are clamped to sane ranges.
- **PV43 When settings are saved:** the Settings screen's Save button, **and always on exit** (so F11,
  overlay sliders and MIDI source switches persist without an extra step).
- **PV44 History files** in `~/.local/share/mtrain/`: `runs.csv` (time, piece hash, segment, mode, tempo %,
  difficulty, accuracy, grade, max combo, perfect/great/good/miss/wrong counts, pedal accuracy, duration,
  replay file) and `practice.csv` (start, duration, piece, mode). Header written once.
- **PV45 String table:** `resources/i18n/<language>.ini`, section `[strings]`, dotted keys
  (`screen.midi`, `settings.save`); missing keys fall back to English, then to the key. The developer-only
  ImGui overlay is not translated. Test-screen diagnostics lines are not translated yet.
- **PV46 MIDI sources the user switches off** in the monitor are remembered by full "client:port" name in
  `[midi] disabled_sources` and stay disconnected after replugging/restarting.

## Bindings (milestone step g)

- **PV47 Action list:** the D58/D86 actions plus three global ones: Pause/back (Esc), Debug overlay (F12),
  Borderless fullscreen (F11, see PV22). Play-mode actions already exist and can be bound; they do something
  once play modes exist (milestone 2). **Menu navigation by keyboard/MIDI** (moving focus between buttons,
  confirm) is not an action yet — the UI is mouse-driven; owner decision needed if menus must be MIDI-drivable.
- **PV48 bindings.ini format:** `action = trigger, trigger, ...`; triggers `key:[Shift+][Ctrl+][Alt+][Super+]Name`
  (names like Space, Left, LeftBracket, F12, A, 7) and `midi:"<client:port>"|*:chN|*:note|cc|program:<n>`.
  Missing action = default; empty value = unbound. Saved by the editor's Save button and on exit.
- **PV49 Matching:** modifiers must match exactly (Left ≠ Shift+Left; Caps/Num Lock ignored). Held keys
  repeat only Tempo ±5 % and Previous/Next bar. MIDI notes fire on note-on; controllers fire when the value
  crosses 64 upwards (MIDI buttons send 127 on press, 0 on release); program changes fire on every message.
- **PV50 "A bound piano key never counts as a played note" (D16):** bound note-on/off events are consumed
  before game input, and the MIDI thread keeps them from the live synth via a channel+note bitmap (device-
  independent, so a note bound on one device is also silent on another device on the same channel). Bound
  controllers are consumed for game input but still reach the synth (so a bound sustain pedal still sustains).
- **PV51 Text fields win:** keyboard bindings don't fire while a text field has focus.
- **PV52 Capturing:** "+" captures the next key (any key, Esc included; a Cancel button aborts) or MIDI note-on,
  controller press (value ≥ 64) or program change. Clicking a trigger chip removes it; triggers shared by two
  actions are highlighted red.

## Import and library (milestone step h)

- **PV53 Module name:** the importer module is `mtrain::importer` (folder `src/import/` as in D59), because
  `import` is a reserved word in C3.
- **PV54 Score timing:** MIDI keeps the file's ticks per quarter; MusicXML uses the least common multiple of
  all `<divisions>` values (so every duration is an exact integer). Notes are stored as written (tied notes
  separate, with tie flags); `sounding_notes()` merges tie chains for playback/judging.
- **PV55 MusicXML specifics:** the first `<part>` is imported; staff 1 = right hand, staff 2+ = left hand.
  Dynamics → velocity: ppp 20, pp 33, p 49, mp 64, mf 80 (default), f 96, ff 112, fff 120, sf/sfz/fz 104;
  `<sound dynamics>` = percentage of 90. Grace notes get duration 0 at the main note's onset. Pickup
  (`implicit="yes"`) measures keep their short length; other short measures are padded to the time signature.
  score-timewise files are rejected.
- **PV56 MIDI specifics:** SMPTE-timed and format-2 files are rejected. Notes are spelled from the key signature
  only (sharps for sharp keys and C major, flats for flat keys) — real spelling is D24's converter. Measures
  come from time-signature events (default 4/4). Title: track name of a format-0 file, or the first (note-less)
  track of a format-1 file.
- **PV57 Hand split details (D23):** track names first (right/left, RH/LH, treble/bass, German rechts/links);
  otherwise the track with the higher average pitch is the right hand; a single track using two channels is
  split by channel the same way; otherwise notes starting within a 32nd of each other are split where they fit
  each hand's moving position, with at most 14 semitones per hand and no crossing.
- **PV58 Playing order (D39):** repeats are not taken again after a D.C./D.S. jump; volta numbers like "1, 2"
  are supported; a safety limit stops malformed files from looping forever.
- **PV59 Library layout (D15):** `~/.local/share/mtrain/songs/<sha256 of the file>/<original file name>` plus a
  `piece.ini` (`[piece]` title, composer, format, original name/path, import time, note/hand/measure counts,
  range, duration). A file is parsed before it is added (broken files never enter the library); importing the
  same content twice is a no-op. Newest imports are listed first.
- **PV60 Import routes:** path field + Import button, **drag & drop onto the window** (switches to the library
  screen), and `mtrain --inspect <file>` which prints an import summary without opening a window.
- **PV61 Bug in the official GLFW binding:** `setDropCallback`'s callback declares the paths as a C3 slice,
  which doesn't match GLFW's C signature; mtrain declares the correct signature itself (worth reporting
  upstream to c3lang/vendor).

## Text fields, scrolling, file browser (2026-11-24, implementing D87–D94)

- **PV62 Text field details (D92):** the placeholder shows whenever a field is empty (also while focused); the
  caret blink restarts on every change so it stays visible while typing; Enter in the Library path field now
  imports (before it only left the field). Paste turns line breaks and tabs into spaces, drops a trailing line
  break and other control characters. Undo history: per field, up to 200 steps, kept for the session, dropped
  when the program itself replaces the text; a burst ends after a 1 s pause, a caret move or click, or a switch
  between typing and deleting; paste, cut, Ctrl+Backspace/Delete and middle-click paste are single steps.
  Word characters are letters, digits, `_` and anything non-ASCII, so Ctrl+←/→ stop at `/`, `.`, `-` in paths;
  double-click selects a run of same-class characters. Also supported: Ctrl+Insert copy, Shift+Insert paste,
  Shift+Delete cut. The primary selection is set when the user selects (mouse: on release; Shift+keys, Ctrl+A),
  not by programmatic select-all; middle-click focuses the field and pastes at the mouse.
- **PV63 Scroll details (D93/D94):** wheel step 80 units per notch; glide rate 25/s (≈ 92 % of the way in
  100 ms); the bar's grab strip is 16 units wide on the right and rows inside scroll areas are 16 units narrower
  so they never sit under it; bar 4 → 10 units on hover, minimum thumb 30 units, pink while dragged; after a
  track click, moving the mouse more than 2 units switches from gliding to direct dragging.
- **PV64 File browser details (D87–D91):**
  - Layout: places sidebar | file list | preview; Up button + path field on top; bottom bar with the hidden-files
    switch, a status line, and Import whole folder / Cancel / Import (n).
  - Places: Home, the XDG Desktop/Documents/Downloads/Music folders that exist, File system (`/`). Bookmarks:
    GTK 3 bookmarks (`~/.config/gtk-3.0/bookmarks`). Recent: up to 6 folders pieces were imported from, taken
    from the library's `piece.ini` `original_path` (no extra file). `~/midi` is not hard-coded; it shows up under
    Recent after the first import from it.
  - The list shows folders and supported files only (`.mid .midi .kar .musicxml .xml .mxl`), folders first,
    case-insensitive natural order (piece2 before piece10), with size and modified date (hidden when the list
    is narrower than 520 units). Symlinks are followed; broken ones are hidden.
  - Starts in `settings.ini` `[files] last_folder` (else `$HOME`); the last folder and the hidden-files switch
    are saved there.
  - Entering a folder puts the cursor on the first row without selecting it; Import then takes the file under
    the cursor. Going up puts the cursor on the folder you came from. Typing a filter clears the selection and
    puts the cursor on the first match. Plain ↑/↓ select the cursor row, Shift+↑/↓ a range; Page Up/Down move by
    a page. Enter opens the folder under the cursor, otherwise imports the selection.
  - Import, Import whole folder, double-click on a file and Enter close the browser, import on the main thread
    (the UI pauses briefly for many or large files) and show a summary on the Library screen; only the preview
    parses in the background.
  - Esc closes the browser even while the path field is being edited. While it is open, keyboard bindings are
    off (the browser handles its own keys); a MIDI-bound Pause/back closes it. Clicking anywhere in it gives the
    keyboard back to the filter field.
  - Typed paths: `~` expands, relative paths start at the current directory; a folder opens, a supported file is
    imported, anything else shows an error in the status line.
  - Icons are drawn from shapes (folder, eighth note): Nunito has no symbols and Bravura's note stem is thinner
    than a pixel at 22 px.
  - `--browse <dir>` opens it at startup (screenshots); `scripts/selftest.sh` renders it.

## Fine dragging, keyboard navigation, search (2026-11-24, implementing D95–D105)

- **PV65 Fine dragging (D95/D96):** slider and scrollbar drags are relative (mouse movement × 1 or × 0.1), with an
  unclamped value underneath, so after dragging past an end and back the knob is under the mouse again (unless
  part of the drag used Shift). Shift is tracked from key events (on X11 a Shift press does not report Shift in
  its own event).
- **PV66 Navigation details (D98–D103):**
  - A widget counts as lying in a direction only if it is past that edge (4 units of overlap allowed); the
    nearest wins (distance + 3 × sideways gap, ties prefer aligned edges). Directions stop at the edge;
    Tab/Shift+Tab wrap around.
  - With nothing focused, the first key press focuses the first widget (Shift+Tab: the last). A new screen
    reached by keyboard focuses its first widget. Esc back to the hub focuses the button of the screen you
    left; closing the file browser gives the focus back to where it was. Clicking a widget moves the keyboard
    focus there (ring hidden until the next key).
  - Bindings have contexts: GLOBAL (back, F11, F12), MENU (navigation, search), PLAY (D58/D70 keys). Only GLOBAL
    and the current context fire; a shared key is only a conflict between overlapping contexts. The context is
    always MENU until play modes exist. Navigation and search keys repeat when held. Bound MIDI notes stay
    silent in every context.
  - Slider keyboard steps: 1 % of the range by default; UI scale 0.05, FPS cap 10, volumes 0.05, offsets 1 ms,
    BPM and beats 1; presses land on the step grid. Keyboard steps have no Shift variant (Shift+arrows are not
    navigation keys).
  - Scroll areas without focusable content (e.g. the MIDI event log) are one stop; up/down scroll them by 80.
  - The focus ring is drawn up to 7 units outside its widget, so scroll-area content is inset by 8 units on the
    left and top (the scrollbar strip covers the right, the row spacing the bottom); before this the ring was
    clipped on the left in lists (owner's report).
  - While editing a text field, Tab/Shift+Tab, ↑/↓ and Ctrl+N/Ctrl+P stop editing and move (fixed keys, not the
    bindings); Ctrl+F/Ctrl+B move the caret; Ctrl+A stays select-all (D92) rather than Emacs' line start.
  - Labels may use `###id` (Dear ImGui style) so a widget keeps its focus when its text changes (Import n files,
    the bindings "+" / "..." button).
  - File browser: bindings stay off while it is open (letters filter, D102), so it uses fixed keys: ↑/↓ and
    Ctrl+P/Ctrl+N move (the file list is one stop whose cursor they move), Shift+↑/↓ and Page Up/Down on the list
    as before, Tab/Shift+Tab, Enter, Ctrl+S/Ctrl+R; ←/→ and Ctrl+B/Ctrl+F edit the filter text. MIDI-bound
    navigation also works there.
  - The binding editor's capture takes any key including Esc (PV52), so a keyboard-only user cancels a capture
    by capturing a key and removing it.
- **PV67 Search details (D104/D105):** case-insensitive substring match on the widget's label (buttons, switches,
  sliders, list rows; text fields by label or placeholder, colour fields by key name, binding chips by their
  trigger text); in the file browser on the file names of the current (filtered) list. A box at the bottom centre
  shows "I-search: text" ("Failing I-search" in red when nothing matches; the focus then stays). Enter ends it
  and activates the match, Esc ends it and keeps the focus there, a mouse click ends it, any other non-text key
  ends it and then does its usual job. Ctrl+S on an empty search repeats the last search (as in Emacs).

## Layout check, FPS cap slider, FPS display (2026-11-24, D106–D109)

- **PV68 Layout heights:** lists are sized with `Ui.fill_h(reserve)` (the height left in the panel minus the footer
  below) instead of guessed numbers. The Bindings screen's guess (panel height − 170) ignored the panel title, so
  its buttons sat in the bottom padding (owner's report). Panels count content that reaches into their padding,
  and `scripts/selftest.sh` fails with "layout: content overflows N panel(s)" (checked: the old Bindings height
  makes it fail).
- **PV69 FPS details:** slider keyboard step 10; all sliders now share a 100-unit value column so their tracks
  line up. FPS display: a pill 8 units from the top-right corner showing the last frame's FPS (1000 / frame
  time, not averaged, D108) and one 1-unit bar per frame for the last 120 frames; the graph is twice the target
  frame time high (target = the cap, or the refresh rate when unlimited), the middle line marks the target, and
  frames longer than 1.5 × the target are red. It is drawn over everything except the ImGui overlay.

## Review follow-ups (2026-11-24, implementing D110–D118)

- **PV70 Audio buffer (D110):** miniaudio 0.11 has no native PipeWire backend. Measured on this machine:
  PulseAudio path 3 × 256 = 768 frames (16 ms, the old default); PipeWire runs PulseAudio streams at a minimum
  quantum of 256 frames, so the new request is **2 × 128 = 256 frames (5.3 ms)**; smaller requests are granted but
  can't lower the delay. ALSA path: 128 × 3 (8 ms). JACK path: 128 frames, but miniaudio opens one port per
  physical output and connects to all of them (it also played into the laptop speakers and HDMI), so it is not
  used. If the device refuses 2 × 128, mtrain falls back to 3 × 256. Under a muted stress test (12-note
  Salamander chords every 150 ms) no PipeWire errors occurred. mtrain logs the buffer it got at startup;
  developer options `--audio-period N`, `--audio-periods N`, `--audio-stress`. Note: the default output (Creative
  BT-L3) is a Bluetooth transmitter, which adds far more delay than this buffer.
- **PV71 Fallback fonts (D117):** order Nunito → Noto Sans Symbols → Noto Sans Symbols 2 → installed fonts via
  fontconfig (regular upright sans-serif preferred; colour/bitmap fonts such as emoji and non-TrueType/OpenType
  files skipped; named instances of variable fonts unsupported). Installed fonts load on first use (Noto CJK
  collections are ~20 MB each) and get their own glyph cache (`sys-<file>-<face>`). Bold and semibold text use
  the regular-weight fallbacks; no kerning between glyphs of different fonts. The atlas limit (PV13) still
  applies: very many CJK characters could fill it. The Arch package's LICENSE file is Apache 2.0, so
  `resources/fonts/Noto-OFL.txt` is the OFL 1.1 text with the Noto copyright line the fonts themselves carry.
  The "Text & music font" test screen shows a fallback sample line.
- **PV72 SysEx (D118):** chunks are joined per source into one message (up to 4096 bytes; a new F0 starts over);
  the first 64 bytes are kept per event, so messages up to 64 bytes can be bound (button messages are short;
  dumps only show in the MIDI monitor). Format `midi:"<device>"|*:sysex:<HEX>` (no channel), matched byte for
  byte. SysEx never goes to the synth. Clock, active sensing and other system messages are still dropped. The
  monitor shows the first 16 bytes and the length.
- **PV73 Bindings follow-ups (D114/D115):** Esc with any modifiers cancels a capture. The silenced notes are
  recomputed whenever the binding context switches (`App.set_binding_context`, for the play modes).

## Milestone 2 step 1: engraver core and scroll view (2026-11-24)

- **PV74 Glyph data:** `scripts/gen_bravura_meta.py` generates `src/engrave/glyphs.c3` (codepoints, bounding
  boxes, stem anchors of the ~70 glyphs used, Bravura's engraving defaults) from `Bravura.json`, instead of
  parsing the 1.2 MB JSON at every start. Line thicknesses follow Bravura's defaults (staff line 0.13, stem 0.12,
  beam 0.5 with 0.25 gaps, leger line 0.16 extending 0.4, barlines 0.16 / 0.5, ties 0.1–0.22 staff spaces).
- **PV75 Layout values (staff spaces):** staves 11 apart (top line to top line, fixed); ideal space after a note
  3.6 × √(length in quarters), at least 1.4, and never closer than what sticks out (accidentals, shifted
  noteheads, dots, flags) plus 0.3; 1.0 after a barline. Stems 3.5 (reaching the middle line for notes far
  outside the staff; longer for 32nds and shorter values). Beams rise at most 1 over a group, keep stems at least
  2.6 (+0.75 per extra beam), hooks 1.1. Accidentals at least a seventh (3) apart share a column. Dots 0.35 after
  the notehead, moved into the space for notes on a line. Ties bend away from the stem (in chords: upper half up,
  lower half down). Tuplet numbers/brackets on the stem side; brackets only when the group isn't beamed (or the
  file says so).
- **PV76 Rules when a file has no hints** (later: MIDI): stem direction by distance from the middle line (with
  several voices the lowest voice number goes up); beams join beamable notes of a voice within one beat (dotted
  beats in compound meters), broken by rests; accidentals carry through the measure per staff and octave, tied-on
  notes don't repeat them.
- **PV77 Display:** every bar number small above the top staff; volta brackets above the bar numbers; D.C. / D.S.
  / Fine / To Coda as text at the end of the bar, segno/coda signs at its start; clef changes drawn small (at a
  bar start only for the staves that change); signatures are printed again when a repeat jumps back into a
  different key, time or clef. Notation is drawn in the theme's text colour on the dark background. Grace notes
  are not drawn yet (step 3). Test screen "Sheet music" on the hub shows the piece selected on the Library screen,
  or `--sheet <file>` (`--sheet-measure N` to start at a bar); Settings has "Sheet music size" (`[display]
  sheet_zoom`), bindable as Ctrl+= / Ctrl+- (global actions), plus Ctrl+wheel.
- **PV78 Known gaps after step 1:** a rest of one voice can collide with another voice's notes or beam; notes of
  two voices at the same position aren't shifted apart; beams can't cross barlines or staves (cross-staff is step
  3); the staff distance doesn't grow for passages with many ledger lines between the staves; nothing keeps the
  clef and key visible at the left edge after scrolling.

## Milestone 2 step 1: MuseScore look (D143–D148, 2026-11-24)

Values were measured from MuseScore 4.7.7's own SVG and MusicXML output of the Liszt Rhapsody No. 2 (staff space
= the distance between staff lines), so they follow MuseScore's defaults (D143) rather than taste.
- **PV79 Font and layout values (replace PV74's Bravura data and PV75's numbers):** the glyph table is now
  generated from Leland's metadata (`scripts/gen_smufl_meta.py`, D148), with Leland's engraving defaults (staff
  line 0.11, stem 0.10, beam 0.5 / gap 0.25, leger line 0.16 extending 0.33, barlines 0.18 / 0.55, ties
  0.05–0.21). Spacing: ideal space after a note 4.75 × (length in quarters)^0.6 (×1.5 per doubling; MuseScore's
  medians: 16th 2.2, 8th 3.1, quarter 4.75), at least 2.2; columns at least 0.5 apart; 1.3 from a barline to the
  first note, 1.5 from the last note to the barline, 1.75 after the opening time signature. Accidentals 0.25
  before the notehead (0.22 between accidental columns); dots 0.5 after the notehead and 0.65 apart.
- **PV80 Staff distance (autoplace, like MuseScore):** the score is engraved twice; the first pass measures, per
  1-staff-space slice, how far what hangs below the top staff and what rises above the bottom staff need the
  staves apart (0.5 clearance); the staves get the largest of these, at least MuseScore's default gap of 6.5 (10.5
  top line to top line). One distance for the whole piece. Asked as D149 because one passage sets it for the
  whole piece (Liszt: bar 38 needs 17.0; 90 % of the bars need at most 12.0): owner chose to fit every bar.
- **PV81 Rests with several voices (MuseScore-like; replaces the ±2 offset of PV76):** only rests that overlap
  another voice in time on the same staff move. A rest goes below what lower-numbered voices drew and above what
  higher-numbered voices drew: the top voice's rests start 1 space up and step up a whole space at a time until
  0.3 clear of the other voices' noteheads, stems, beams, flags, accidentals and earlier rests; the bottom
  voice's likewise downwards; a middle voice's rest takes the nearest clear place within 4 spaces, else stays
  (MuseScore also lets those touch). Whole and half rests outside the staff use the ledger-line glyphs. Rests
  positioned by the file (display-step) stay where the file puts them. Fixture `test/data/engrave/voices.musicxml`.
- **PV82 Clef change at a bar start:** drawn small before the previous barline, as MuseScore does (was: after it).
- **PV83 Bar numbers:** lifted above notes and stems that reach higher at the start of the bar (0.5 clear).
- **PV84 Big symbols:** glyphs drawn above 96 device pixels per em use a second distance field rasterised at 4×
  (256 px per em), cached with the others (glyph cache version 3). Without it the brace's thin middle tip broke
  up; big symbols at high zoom are also sharper. Fix after the owner saw letters missing (2026-11-24): with these
  the 2048² atlas filled up at HiDPI, and a glyph that didn't fit was cached as blank. The atlas is now 4096²
  (16 MB) with a best-fit shelf packer (a glyph goes into the lowest row it fits, never one more than twice its
  height); glyphs lost to a full atlas are never saved; cache version 4 drops the old caches.
- **PV85 Paper colours (D144):** Settings toggle "Sheet music on paper (dark ink)", `[display] sheet_colors =
  dark|paper`, default dark. Paper is warm white (248, 246, 240) with near-black ink (20, 20, 24), drawn as a
  rounded card in the sheet area.
- **PV86 Sheet size:** computed from a nominal grand staff (two staves 6.5 apart = a third of the screen at size
  1), so a single-staff piece and staves pushed apart by autoplace keep the same staff size instead of shrinking
  or growing.
- **PV87 Text in the notation (D150, Edwin; sizes in staff spaces per em, measured from MuseScore where it
  shows them):** bar numbers italic 2.0 with the baseline 1.9 above the top staff (MuseScore: digits 1.45 high);
  tuplet numbers italic 2.0, 0.5 from the notes or beam (0.4 below), a bracket runs through the number's middle;
  volta line 6.2 above the staff with 1.9 hooks, its number roman 2.2; D.C. / D.S. / Fine / To Coda italic 2.2,
  right-aligned before the barline, baseline 1.9 above the staff (not measured: none in the test piece); segno
  and coda moved up to clear the larger bar numbers. The generator now also writes `src/engrave/text_metrics.c3`
  (Edwin's character widths, cap height, descender; needs fontTools) so the engraver centres text exactly.
  Leland's tuplet digit glyphs are no longer used (numbers above 9 used to lose their first digit).
- **Still open after this:** notes of two voices at the same position aren't shifted apart (rare in the test
  pieces so far); articulations (staccato etc.) come with step 3.

## Milestone 2 step 4: MIDI→sheet converter (D24, D133–D135, D151–D154; 2026-11-24)

`src/convert/` runs at the end of every MIDI import (`convert::to_sheet`). Checked against MuseScore's conversion
of the Liszt Rhapsody No. 2 and four Für Elise files from `~/midi`.
- **PV88 When:** converted at every import, not cached (the whole Liszt takes about 0.1 s); this answers the
  M2 plan's "cache converted scores?" provisionally.
- **PV89 Ticks:** MIDI ticks are scaled so a quarter is a multiple of 3360 (480 → 3360), so every grid down to
  128ths, 64th-note sextuplets, quintuplets and septuplets falls on whole ticks.
- **PV90 Rhythm (D133, D153):** per staff and beat. Onsets within 1/24 quarter are struck together. Grids in this
  order: whole beat, 2, 3, 4, 6, 8, 12, 16, 24, 32 per beat (compound beats: 1, 3, 6, 12, 24); the first whose
  points are all within the tolerance (1/16 beat, at least a 64th note, and at most a fifth of the grid step)
  without two onsets on one point. Only if none fits: quintuplet and septuplet grids (5, 10, 20, 7, 14, 28);
  then the coarsest grid that keeps the notes apart and moves none more than a quarter step. A note played just
  before a beat snaps forward onto it.
- **PV91 Tuplets:** only the smallest half (quarter, ...) of a beat that holds all off-grid points (else the whole
  beat); shown as 3 or 6 (finer triplets as 6), 5, 7, in the time of the next lower power of two.
- **PV92 Voices (D134):** a note still sounding half a beat or more after the next onset on its staff is held;
  where held notes overlap others, held and moving notes are two voices, the higher of them voice 1. Only held
  notes overlapping each other (a broken chord held down) stay one voice.
- **PV93 Lengths (D154):** a silence of up to a quarter beat before the next note in the voice is filled; else the
  note ends with the beat it was released in (released up to 1/16 beat late still counts as on the beat) or at
  the next note. Staccato when played for at most half the written value. A chord takes its longest note's
  value; staccato only if every note was short.
- **PV94 Values and rests:** split at barlines; values shorter than a beat stay in their beat and start on a
  multiple of their own length; notes of whole beats may start on any beat; other longer values and all longer
  rests start on a multiple of their undotted length. No dotted rests in simple meters. Empty bars get a
  whole-bar rest in voice 1; voice 2 only has rests in bars where it plays.
- **PV95 Spelling (D135):** line of fifths; the centre mixes the key (middle of its scale, minor keys one step
  sharper for the raised 7th; weight 2) with the notes just before (fading over two quarters); double
  accidentals cost 3; a note a semitone from the next note avoids that note's letter (C C# D, D Db C, A Ab G).
  Without key signatures: one key for the whole piece from duration-weighted Krumhansl–Kessler profiles.
- **PV96 Clefs (D152):** per bar and staff, treble or bass by the ledger lines beyond the first (squared), plus 8
  per change (starting away from home counts as one) and 2 per bar away from the home clef; changes only at bar
  starts. Liszt: 36 changes (MuseScore's import: 238).
- **PV97 MIDI files:** hand names also as words (`RH`/`LH`: "Piano RH") and in French, German, Italian
  (droite/gauche, rechte/linke, destra/sinistra); every named track is used, so files that double each hand on
  a second track work. A key struck again within 1/24 quarter on the same staff is one note (doubled tracks).
- **PV98 Elsewhere:** notes carry `perf_tick`/`perf_duration` (D151; MusicXML: as written); the library and
  browser piano roll show played timing; note counts are played notes (tied continuations not counted);
  `--inspect` lists clef changes; the engraver keeps the voice's stem direction for beam groups when a staff has
  two voices (computed beams used to point up in both voices).
- **PV99 Known limits:** free performances (recordings without a tempo map that follows the beats, e.g.
  `fur-elise.mid`) can't be turned into readable notation: that needs beat tracking (later, D155). They are
  recognised when 40 % or more of the beats with notes need grids finer than 16th / sextuplet steps or fit none
  (owner's files: recordings 63–69 %, sequenced files 3–17 %); the sheet screen then shows "Recorded
  performance without a beat grid: the notation is only approximate." (`--inspect` prints the share). Upbeats the file doesn't
  encode stay full bars (Beethoven_Fur_Elise.mid). No grace-note detection (D153 chose finer grids). Staccato
  marks are stored but drawn with step 3. No mid-bar clef changes; no duplets in compound meters.

## Milestone 2 step 2: play screen, Wait + Listen (D28, D129–D131, D137, D139, D156; 2026-11-24)

- **PV100 Sound on the audio clock (D46):** audio commands can carry a target frame; the audio thread keeps them
  (up to 4096) and splits its rendering at their frames, so score notes, pedal and clicks land sample-accurately.
  The play screen schedules 0.15 s ahead. Score playback uses MIDI channels 1 (right hand) and 2 (left hand), so
  stopping it never cuts off what the player is playing.
- **PV101 Timeline (D156 details):** a bar more than 15 % faster or slower than its section's median, followed
  by another such bar close to it, starts a new section; each section plays at its median tempo. Listen mode
  plays the notes as played (D151) through the bars in playing order, with the pedal; grace notes sound for a
  64th. Wait-mode chords: written notes starting together in both hands and all voices; a key written twice
  counts once; tied continuations and grace notes are not chords.
- **PV102 Wait mode:** a chord is complete when all its keys are down, each pressed after the previous chord was
  completed (so a repeated note must be struck again); the music then glides to the next chord (about 70 ms).
  No metronome and no count-in in Wait mode (answers the M2 plan's question provisionally). A wrong key leaves a
  red notehead for 1.2 s, just right of the chord, on the staff of the closest key in the chord, spelled in the
  key with an accidental when needed, plus ledger lines; its key on the strip lights red while held.
- **PV103 Listen mode:** a one-bar count-in at the starting bar's tempo (the plan's "count-in length"; removed by
  D204, see PV164); the
  metronome clicks the timeline's beats (dotted beats in compound meters), accented on the downbeat. Tempo 20–200 %
  in 5 % steps (↑/↓, slider); a change, pause or metronome toggle reschedules from the playhead (notes sounding
  there are struck again).
- **PV104 Screen:** title and status line on top (mode · tempo · metronome · bar · state), the sheet with the
  playhead at a third, the keyboard strip below (whole octaves C–B covering the piece, at least three); the chord
  to play gets a soft band and its noteheads in pink (right) / blue (left), brighter once held; Listen lights the
  sounding keys. The options panel (Wait/Listen, tempo, metronome, rubato) opens with Start focused, so Enter
  starts; the setup is saved in the piece's `piece.ini` [play]. Esc: running → pause menu; pause menu → continue;
  options → back to the pause menu (or out before the first start); finished → out. Space pauses without the
  menu. Reached from a Play button on the Library screen (song select comes with step 6); `--play <file>`,
  `--play-start wait|listen` open it directly (self-test `play`).
- **PV105 Not yet:** hands separately, loops and segments (step 5); audio/visual offset calibration (D72) isn't
  applied; Listen mode doesn't mark the sounding notes on the sheet (only the keyboard strip); no score or
  judging (later milestones); the computer keyboard can't play notes.

### Play screen after the owner's first review (D157–D160, 2026-11-24)

- **PV106 Control bar (D158):** opens when the mouse is within 48 px of the top, stays while the mouse is on it
  and 0.6 s after; compact (80 % sized widgets), one row from 1600 px width, else two: Play/Pause, Restart, each
  hand's Wait / Listen / Muted, tempo (20–200 %, 5 % steps), metronome, rubato. Owner's follow-up: no position
  slider; instead the sheet is dragged to move (paused while held, going on when released), and an 8 px
  minimap (12 px) along the top edge, also the top row of the bar, shows the whole piece by time (notes per bar: right hand pink above, left blue
  below, the part played lighter, the playhead); clicking or dragging it jumps. A setting hides the keyboard
  strip (`[display] play_keyboard`, Settings: "Keyboard under the sheet while playing"). A piece opens ready
  at bar 1 with the bar shown; Space, the Play button, or (when only waiting) playing the first chord starts.
  The bar shows only while hovered; a small arrow tab under the minimap marks it (D161). Esc:
  ready → back to the library; running → pause menu. H cycles left hand alone → right alone → both (D86).
- **PV107 Hand modes (D157, D140):** when any hand is played for you the music runs in tempo with a one-bar
  count-in, stopping exactly at the waiting hand's chords (the other hand's notes on that beat sound when the
  chord is complete); a chord completed before the music gets there doesn't make it jump. While a hand waits,
  the staves of the other hands are dimmed (D68); a muted hand's staff is always dimmed. Each hand's mode is
  saved per piece (`piece.ini` [play] right/left).
- **PV108 Chord rule (D160):** the keys must be struck within 120 ms of each other; a key that the score still
  holds from an earlier note (e.g. a held bass) isn't wrong; releasing a wrong key, or the previous chord's keys
  played legato, completes the chord at that moment.
- **PV109 Keyboard strip (D159):** keys to play get a band in their hand's colour; keys sounding (hands played
  for you) and keys pressed right fill in that colour; a wrong key fills red; other pressed keys are tinted by
  the hand side of middle C.
- **PV110 Changes while playing:** tempo, metronome and hand changes no longer strike sounding notes again (they
  only drop and redo what is scheduled; sounding notes get their new release times); resuming after a pause
  doesn't strike them again either.
- **PV111 Drawing fixes (owner's screenshots):** ties are one filled shape (a strip of quads sharing their edges
  with a one-pixel fading fringe, `Renderer.curve`) instead of 14 round-capped segments whose overlaps showed as
  dots when translucent; dimmed staves (D68) use an opaque mix of ink and background instead of transparency.
  Settings screen: the status message sits beside Save / Reload / Defaults, so the button row ends at the panel
  padding at every UI scale, with a divider above it.


## Milestone 2 step 3: rest of D33 (D162–D169, 2026-11-25)

Checked against MuseScore 4.7's SVG output of the hand-written fixture `test/data/engrave/notation.musicxml` and of
six CC0 OpenScore Lieder piano parts (D169; kept outside the repo).
- **PV112 How written files sound (D164):** dynamic levels as velocities pppp 10, ppp 20, pp 33, p 49, mp 64, mf 80,
  f 96, ff 112, fff 120, ffff 127 (the file's `<sound dynamics>` wins); marks apply to both staves (as in MuseScore).
  sf, sfz, fz, rf, rfz: 104 for the notes on their beat only; sffz 116; fp, sfp, sfpp, pf: the first level on the
  beat, the second after. A hairpin moves the level evenly to the mark at its end (within a quarter after it),
  else one level (16) up or down. Accent and stress +16, marcato +26. Staccato sounds half its value,
  staccatissimo a third, portato three quarters, tenuto and the rest in full. Converted MIDI keeps its recorded
  velocities and timing (D151).
- **PV113 Pedal marks without a staff** go under the lowest staff; a release written at the end of a measure is
  drawn before its barline; at one tick a release sorts before a press.
- **PV114 Grace notes (drawing):** 70 % size (MuseScore), stems up (in a lower voice down), a stroke through the
  stem and flag of slashed ones; they take room in front of their note (after its accidentals and arpeggio),
  0.3 apart and 0.45 from it. Grace notes that no note of their voice follows in the measure are drawn after the
  note before them.
- **PV115 Ornaments in Listen mode (D163):** a trill starts on the main note and alternates with the note above in
  32nds at the tempo (55–110 ms per note), an odd number of notes so it ends on the main note; a turn plays upper,
  main, lower, main in 32nds and holds the last; a delayed turn holds the main note and turns at its end;
  mordents play main, neighbour, main and hold the last. The neighbour notes follow the accidental printed with
  the ornament, else an earlier note on that step in the bar, else the key. Slashed grace notes come just before
  the beat (a 32nd each, at most 70 ms); unslashed ones start on the beat with their written value, together at
  most half the main note, which waits for them (its voice only). Tremolo strokes repeat the note (1 stroke 8ths,
  2 16ths, 3 32nds); a two-note tremolo alternates its notes. An arpeggio rolls 35 ms per note from the bottom
  (from the top when the file says down); the notes end together.
- **PV116 Fermatas (D164):** the time under a note or rest with a fermata (its written length; fermatas at one
  moment in several voices merge) runs twice as long, in steady and rubato tempo; metronome clicks under it are
  skipped.
- **PV117 Wait-mode steps (D162):** grace notes are steps at their main note's beat, in written order (those after
  a note first); a turn's first step is the chord with the upper note (inverted turn: lower) instead of the main
  note, then main, lower, main; a delayed turn: the chord, then upper, main, lower, main; mordents: the chord,
  then the neighbour, then the main note. During these steps the chord's other notes count as held (D160). A
  rolled chord has no 120 ms window. Trills and tremolos: their notes as written (a two-note tremolo: both
  notes once).
- **PV118 Placement (MuseScore-like):** staccato, staccatissimo and tenuto next to the notehead, in a space when
  inside the staff (with several voices on the stem side); fingering next to them (Edwin 1.6; above, on the
  lowest staff of a grand staff below; chords stacked); accents, ornaments and fermatas are placed after the
  slurs, outside them, ornaments and fermatas at least 0.6 outside the staff, accidentals of ornaments at 60 %
  above / below the sign. Dynamics centred on their note with the baseline at least 2.3 below the staff,
  hairpins (1.2 open, 0.12 thick) with their middle at least 2.45 below (both measured from MuseScore); a row of
  touching dynamics and hairpins shares one height; a hairpin starts after a dynamic at its start and stops
  before one at its end. Words above unless the file says below (Edwin roman 2.0, italic as the file says, bold
  2.4 for tempo text); words and a metronome mark at one point go on one line ("Allegro ♩ = 120"). Ottavas as
  "8" / "15" (MuseScore 4's style) with a dashed line and a hook at the last note. A trill's wavy line runs to
  its end. Everything placed outside the staff keeps 0.5 from what is there (per-staff skylines).
- **PV119 Slurs:** on the file's side, else below when both ends have their stems up and above otherwise (with
  several voices on the first note's stem side); they end 0.75 off the notehead, or just past the stem end on the
  stem side. Drawn as cubic curves (control points a quarter of the length in from each end), 0.05–0.21 thick
  (Leland). They clear their own voice's notes, stems, beams and close marks by 0.4: first by bending more (up to
  1 + 0.25 × length, at most 4), then by moving out (at most 2.5; past that they may cross). A slur from one staff
  to the other belongs to the whole system so it doesn't push the staves apart; one continuing after a jump gets
  a stub, like ties.
- **PV120 Arpeggios:** Leland's wiggle turned upright (the renderer can now draw a glyph turned a quarter), 1.1
  room left of the chord, the arrow at the end it rolls to when the file gives a direction; chords the file links
  (same number) across the staves get one long arpeggio. Non-arpeggio: a bracket.
- **PV121 Tremolo strokes:** on the stem, halfway between the notehead and the stem end (above a stemless note);
  two-note tremolos as beams between the two stems, clear of half-note stems.
- **PV122 Cross-staff (D165):** a voice's own staff is the one with at least two thirds of its notes; notes on the
  other staff keep its hand unless the voice sounds on both staves at the same time in that measure (then it is
  two parts sharing a number and hands go by staff). Beams over both staves run level between them; stems from
  the upper staff come down to the beam's lower edge, stems from the lower staff up to its upper edge; further
  beams stack towards the first chord's notes. Stem directions from the file, else upper staff down, lower up.
- **PV123 Starts and stops** of slurs, hairpins, ottavas and wavy lines are paired in time order once the whole
  file is read (a file lists one voice after the other, so a hairpin under the second voice can stop on the first
  voice's last note before it starts in the file); a line never stopped ends with the piece.
- **PV124 MIDI pedal marks (D167):** each press and release snapped to the nearest converted onset within a 16th,
  else to the 16th grid; a lift shorter than a 16th becomes a change; a press shorter than a 16th is dropped;
  under the lowest staff in the default style (Ped. + line).
- **PV125 Known gaps after step 3:** dynamics are not centred between the staves (MuseScore's own output of these
  files doesn't do it either); a long hairpin or slur over a passage with very high or low notes can push the
  staves apart for the whole piece (D149); grace notes after a note in the middle of a measure count as before
  the next note; only one ornament per chord is drawn and played; no "cresc." dash lines (the words are shown);
  wrong-note ghosts ignore ottavas.

## Milestone 2 step 5: practice tools (D12, D68, D70, D86, D132, D170–D172; 2026-11-25)

`src/app/play_practice.c3`, looping in `Session` (`set_loop`).
- **PV126 Loops:** bars are counted in playing order (the first and second time through a repeat are different
  bars). L with nothing marked loops the bar at the playhead; [ sets the loop's start to the playhead's bar (the
  end stays when it is after it), ] its end. In tempo each pass starts again with a one-bar count-in (D12; replaced by
  PV164) and
  nothing after the loop's end is scheduled; when only waiting, the loop's first chord comes right after its last
  (no count-in, as PV102). Moving the position outside the loop by hand (sheet, minimap, bar keys) switches the
  loop off (the range stays marked). R restarts at the loop's start while it is on.
- **PV127 Marking by mouse (D170, D141):** a right-drag marks whole bars from the bar where it starts to the bar
  under the mouse (shaded while dragging) and switches the loop on when released. A left-drag starting within
  0.6 staff spaces (at least 6 px) of the shaded range's edge moves that edge to the nearest bar line.
- **PV128 Segments (D172):** saved in piece.ini as `[segment.N]` name, from, to (bars in playing order from 0),
  right, left (hand modes), tempo. A new segment is named after its bars ("bars 5-12", the written numbers); S
  saves the loop (or selects the saved segment with the same bars). Choosing a segment applies its hand modes and
  tempo, loops it and starts at its first bar (with a count-in when running; none since D204). While a segment is active, changes
  to hand modes and tempo are kept in it (written when leaving the piece, renaming with Enter, saving or deleting
  a segment). ← / → go to the previous / next segment (from the active one, or the one around the playhead); with
  none saved they move a bar. Keys 1–9 pick segments 1–9; more can be saved (clicked in the list or reached with
  ← / →).
- **PV129 Control bar (D171):** a row more (the second row on wide windows, else the third): the Loop switch, the
  marked bars, Save as segment, the saved segments numbered like their keys, and for the active one its name
  field and Delete. The minimap shades the loop and marks each segment with a thin line under the notes.
- **PV130 `--play <file>`** with a file inside the library uses its folder's piece.ini (setup and segments), so
  segments can be tried without the library screen.
- **PV131 Known gap:** Nunito's en dash comes out as two dots from the SDF generator (probably its overlapping
  contours), so bar ranges are written with a hyphen for now.

## Milestone 2 step 6: main menu and song select (D124, D80, D122, D174–D177; 2026-11-25)

`src/app/main_menu.c3`, `src/app/song_select.c3`; `Library.touch_played`, `Library.remove`.
- **PV132 Main menu (D174):** a pink treble clef and "mtrain"; the
  app starts on it. Five big buttons; Import opens the file browser over it. Esc does nothing there (Quit is a
  button). Debug builds add "Developer: test screens", the former hub with the renderer, text, UI, library and
  sheet test screens (D124).
- **PV133 Back (Esc):** menu screens go to the main menu; the MIDI monitor and audio test go to Settings (a
  Diagnostics row at the end of the settings list, D124); test screens go to the developer hub; the play screen's
  Quit goes to song select (D139).
- **PV134 Song select (D80):** the carousel's cards show title and composer · format · length; the selected card
  stands out to the left, the others curve away to the right, and the list glides to keep the selection in the
  middle. Up / Down (Ctrl+P / Ctrl+N, the wheel, MIDI navigation) pick a piece, Page Up / Page Down move 6, a
  click selects, a click on the selected card or Enter plays. The search matches title or composer (any case);
  letters always go to it (as in the file browser, D102), Esc clears it, then goes back. Sorting (D175): Title,
  Composer (then title), Last played (most recent first, never played last, by title). The details: title,
  composer, Play, Remove, format · bars · length · notes per hand, when it was last played, its saved segments,
  and a piano roll that follows the preview.
- **PV135 Preview (D176):** loads 0.35 s after the selection settles, parsed in the background (the file
  browser's worker); Listen with both hands at 100 % from bar 1, no count-in or metronome; the file's velocities (D286); plays once to the end;
  stops when the selection changes, a piece is opened or the screen is left.
- **PV136 Last played (D175):** written to piece.ini `[piece] last_played` (Unix time) when a piece is opened from
  song select.
- **PV137 Removing (D177):** the Remove button, or Delete while the search is empty; the dialog: Remove (Enter) /
  Cancel (Esc), the screen below gets no input. It deletes the files in the piece's library folder and the
  folder; the next piece in the list is selected and the status line says what happened.
- **PV138 Imports** (the main menu's Import, files dropped on the window) end on song select with the (last)
  imported piece selected and the outcome in its status line; the developer's Library screen keeps its own.

## Symbol info (D178-D186; 2026-11-25)

`src/engrave/engraving.c3` (`What`, `item_at`, `symbol_items`), `src/help/symbols.c3`, `src/app/play_info.c3`,
`resources/i18n/en.ini` (`sym.*`, `term.*`).
- **PV139 Hit test (D186):** a click finds a symbol up to 6 px away (at least 0.2 staff spaces). When the mouse is on
  several, symbols drawn as glyphs or text win over lines (a notehead over the ledger line, stem or slur through
  it), then the smallest; otherwise the nearest. A symbol's parts are the items with the same tag and reference
  that follow each other within 1.5 staff spaces (so a repeated passage written out again is a separate symbol);
  key and time signatures, barlines, repeat signs, slurs, beams, stems and arpeggios count across both staves.
  A notehead lights up alone (not its stem or flag; those are their own symbols with their own text).
- **PV140 Click (D178):** a press that moves less than 4 px before it is let go is a click. As before, the press
  pauses a running piece at once, so the symbol stops under the mouse. A click on empty sheet closes the panel
  (and plays on, D179), or without a panel plays on as a drag did. A click on another symbol switches to it.
- **PV141 Panel (D180):** on the right of the sheet area, 30 % of its width (320-480 px), its full height, sliding
  in; the name (bold), the text, a "Here" list of facts, a Close button; it scrolls when long. Esc closes it first
  (before the pause menu); Space / Play / R close it and go on; the end of the piece closes it. Dragging the sheet,
  the minimap and the control bar still work while it is open.
- **PV142 Glide (D183):** worked out once when a symbol opens (dragging afterwards moves the sheet normally): the
  symbol ends 24 px left of the panel, never further left than 24 px from the sheet's edge; the playhead moves
  with the view. It glides back when the panel closes.
- **PV143 Colours (D184):** the open symbol is gold (#ffc440), apart from the hands' pink and blue (the chord to
  play); the one under the mouse is drawn 60 % of the way from the ink to gold. Hover shows while the piece is not
  running (ready, paused) and with the panel open.
- **PV144 Facts (D181):** notes: pitch (♯/♭, "middle C"), the written pitch under an octave line, the length in
  beats of the time signature's bottom number as fractions ("1 1/2 beats"), bar and beat, hand, finger, the chord's
  notes, ties, the marks on it. Ornaments are spelled out as Listen mode plays them (D163); trills name the helper
  note. Key signatures name the sharps/flats and both keys (the minor first if the file says minor); time
  signatures say what a beat is and when 6/8-like metres are felt in threes; metronome marks also give the speed at
  your tempo %. Lines say which bars they cover; pedal marks where the pedal goes down and up. Places use the bar
  numbers as written (a repeated passage says the same bar).
- **PV145 Glossary (D182):** about 190 Italian terms (tempo, changes of tempo and loudness, character, touch,
  pedals, jumps), looked up case-insensitively, longest match first (up to four words), a trailing full stop
  ignored ("rit." = "rit"); words not found are listed once as "Other words (...)", and text with no known word
  gets the "instruction from the composer or editor" line.
- **PV146 Texts:** I wrote all the names, explanations and glossary meanings; names give the British term in
  brackets (quarter note (crotchet)). Please review the wording.
- **PV147 Fix found on the way:** `i18n::unload` left its tables marked initialised, so loading strings a second
  time (a language change, or a second test) stopped with an assertion. It now resets them.
- `--play-info <kind>` (with `--play`) opens the info of the first symbol of that kind, for screenshots; the
  self-tests use it (`play-info`).

## Colours, colour picker, folders (D187-D190; 2026-11-25)

`src/ui/ui.c3` (`Theme`), `src/store/settings.c3` (`ThemeColors`, `default_colors`), `src/ui/color_picker.c3`,
`src/app/settings_screen.c3`, `src/app/open_folder.c3`.
- **PV148 New theme colours (D187)** with the old fixed values as defaults: `overlay` #00000078 (behind dialogs and
  menus), `well` #0a0a12c8 (piano rolls, the keyboard strip's frame, the minimap), `key_white` #ececf2,
  `key_black` #1c1c24, `paper` #f8f6f0, `paper_ink` #141418, `highlight` #ffc440 (symbol info). Derived shades:
  a primary button's hover is its accent 25 % towards the text colour, pressed 15 % towards it; a text field's hover
  5 % towards it; the file browser's shade is the overlay at 1.25x opacity, its list areas at 0.5x; the minimap is
  the well at 1.15x, the keyboard frame at 1.1x; the key labels sit 40 % from the black-key to the white-key colour;
  the played part of the minimap is the text colour at 16 %. Pressed keys and the chord to play still lighten the
  hand colours towards white (so they follow those colours). The renderer and text test screens keep fixed colours.
  The settings list shows each colour's name (translated) instead of its key, with a checkerboard behind
  translucent ones.
- **PV149 Picker (D188, D190):** a popup centred over the settings (the screen below gets no input); the square is
  160-260 px depending on the window height; the markers are white with a dark edge; "Before" (the colour when the
  picker opened) goes back to it when clicked; the hex field; Done and Default (this colour only). Esc or a click
  outside closes it. The square and strips are mouse-only; the hex field is the keyboard way. Changes apply at once
  and Save writes them, like the other settings.
- **PV150 Folders (D189):** each folder is a row with its name and its path as a link (the second accent,
  underlined on hover); a long path is shortened from the left with "…". A click or Enter runs `xdg-open` (`open` on
  macOS, `explorer` on Windows) in the background; the status line says "Opening ..." and, when the opener exits
  with an error, "Opening ... failed (exit code N)". Finished openers are collected every frame.
- `--pick-color <key>` opens the picker on a theme colour (screenshots; self-test `picker`).


## Playback fixes (2026-11-25, owner: "keys seem to get stuck and the piano sounds very out of tune")

Checked on piano-midi.de's `bk_xmas2.mid` against FluidSynth rendering the raw file with the same SoundFont: the
notes, pitches and timing already matched (tuning identical, -4 cents from equal temperament in both); the sound
did not, for these reasons, now fixed in `src/play/timeline.c3` and `src/play/session.c3`:
- **Repeated notes were silenced:** a key released and struck again at the same moment (266 times in that piece)
  had its new note-on queued before the old note-off, so the release cut the new note. Releases are now queued
  first, then the pedal, then new notes.
- **PV151 One sound per key and hand:** a key struck again while it still sounds ends the earlier note there (as
  on a piano; otherwise the earlier release silences the new note); the same key twice at once (unisons between
  voices) sounds once, as loud and long as the louder and longer.
- **The end never let go:** the pedal release after the last barline was dropped and nothing was sent once the
  piece finished, so the last chords rang on under a held pedal. Pedal events after the last bar now stay (at the
  last bar's tempo), and when the piece finishes all outstanding releases and pedal changes are still sent.
- **PV152 Pedal on resume:** going on (resume, a jump, a restart) inside a pedalled passage presses the pedal again
  at once (pausing lets it up).
- **PV153 The file's controllers (D192):** a MIDI file's volume (CC7), expression (CC11), pan (CC10) and reverb send
  (CC91) are kept by the importer and played on both hands' channels (a file's channels are not the hands, so a
  pan per hand is not kept); wherever playing starts (a start, resume or jump) they are set to their values at that
  point, or to FluidSynth's defaults (100, 127, centre, no reverb) when the file has none, so nothing carries over
  from the piece before. MusicXML pieces play as before (the defaults: no reverb).
Still different from the provider's mp3: the steady tempo (D191 keeps it; the Rubato switch follows the file's
tempo map exactly) and the piano sound itself (the mp3 is not Salamander).

## Ghost keys, right click, keyboard switch (D193, D194; 2026-11-25)

- **PV154 Score channels out of reach (fix):** the score played on synth channels 1 and 2 while the keyboard's own
  notes, pitch bend and controllers go to the synth on whatever channel they arrive (D07). A keyboard sending on
  MIDI channel 2 or 3 (a split zone, another setting) struck, released, bent or detuned the hands mtrain plays
  ("that hand sounds completely out of tune"). The synth now has 32 channels; the score plays on 16 (right) and 17
  (left), which no MIDI device can address. (A future MIDI out for the score, D03, has to map them to real
  channels.) A test bends all 16 MIDI channels and checks the score's channel stays in tune.
- **PV155 Right click (D193):** a right press let go within 4 px is a click (as for the symbol info, D178); while
  the mouse has not moved yet, no range is shaded. A short right-drag inside one bar still marks that bar.
- **PV156 Keyboard switch (D194):** "Keyboard" after Rubato in the control bar's second row; the bar uses one row
  only from 1760 px wide (it now needs that much), two rows below.

## Playable key range (D195-D202; 2026-11-25)

`src/app/keyboards.c3`, `Session.set_range` / `play_auto` (`src/play/session.c3`), `OutOfRange` (`src/app/sheet_view.c3`),
`Settings.key_range` (`[keyboards]` in settings.ini, e.g. `Launchkey MK4 49:Launchkey MK4 49 MIDI In = C2-C6`).
- **PV157 The keyboard played on (D195):** the MIDI port the last note-on came from (remembered as
  `[midi] last_keyboard`, so the range applies right after starting). A pad or another port sending notes becomes
  the keyboard played on too. Settings → Keyboards lists every port that sent a note this run or has a range.
- **PV158 Without a range** every key counts as playable (as before). Typing one end of an unset range makes the
  other end A0 or C8 (an 88-key piano). Names: middle C = C4, sharps or flats (C#2, Bb0), octaves -1 to 9.
- **PV159 Played for you (D196):** in tempo the notes outside the keyboard are scheduled like a listening hand's,
  up to the chord being waited for, so those at that chord come the moment it is complete; in pure Wait mode they
  sound as the playhead glides past them (a chord of only such notes is not waited for). They sound on the
  waiting hand's channel, which now also gets the pedal and the file's controllers (any hand that is not muted).
  Changing the range while playing stops what the waiting hands' channels sound and looks for the chord again.
- **PV160 Strip (D198):** exactly the range; a range ending on a black key also shows the white key beside it. A
  key to play keeps its band in the hand colour also when the other hand sounds that key at the same moment
  (before, the sounding fill hid it: a three-note chord showed two keys); only a key held down is one fill.
- **PV161 Sheet (D197):** noteheads, accidentals, dots, ties and fingering of notes outside the range in the faded
  ink, in every hand mode; stems, flags and beams stay (they are shared with the chord).
- **PV162 Detect (D201):** the next two note-ons from that keyboard while Settings is open (either order); they do
  nothing else. Detect again (or leaving Settings) cancels. Ranges are saved with Save, like the other settings.

## Text encoding (2026-11-25, owner: "german umlaute are not rendered correctly")

- **PV163 Older MIDI text:** MIDI files do not say how their text is encoded; older ones (piano-midi.de's) use
  Windows-1252, so "Fantasie über" arrived as a byte the UI cannot show. Text that is valid UTF-8 stays as it is,
  anything else is read as Windows-1252 and converted (`src/score/text.c3`): MIDI titles and track names, and
  titles, composers and words from MusicXML (for files declaring Latin-1). Library entries imported before this are
  repaired when the library loads, and their piece.ini is written back in UTF-8.

## Count-in removed, falling blocks dropped (D204, D207; 2026-11-25)

- **PV164 Loop passes without a count-in (D204):** in tempo, the next pass starts at the loop's start at the moment
  its end was reached on the audio clock, not when the frame noticed it, so the passes keep the tempo exactly (no
  drift). What still sounds at the loop's end stops there, as before. Known limit: the next pass's first notes are
  sent when the frame notices the end, so they can sound up to about one frame plus one audio buffer late (at the
  default FPS cap a few ms, at most ~15 ms); everything after them is on time. Starting, restarting, resuming,
  jumping to a bar and choosing a segment all start the music at once.
- **PV165 No blocks view (D207):** the "Switch view (sheet / blocks)" action (Tab while playing, D58) is removed; a
  `switch_view` line left in an older bindings.ini is ignored.

## Keyboard control bar (D212-D215; 2026-11-25)

`App.play_bar_open` / `play_bar_close` (`src/app/play_screen.c3`), `Bindings.play_below` / `Bindings.live`
(`src/bind/bindings.c3`).
- **PV166 Opening (D212):** the action "Open the control bar" (`control_bar`, PLAY), default Enter and keypad Enter.
  The keyboard focus starts on Play/Pause (which keeps its focus when it turns from Play into Pause). The mouse
  works on the open bar as before.
- **PV167 What gets the focus:** every control the play screen shows while the bar is open: the bar's (including
  the loop and segment row) and, when the symbol info is open, its Close button. A segment name being edited takes
  all keys until it is confirmed or cancelled (as every text field).
- **PV168 The menu wins per trigger (D214):** a play action keeps working through each of its triggers that no menu
  action uses, MIDI triggers included; a piano key bound to both a menu and a play action is the menu's while the
  bar is open (and stays silent, D114).
- **PV169 Closing (D215):** Esc closes the symbol info first (D179), then the bar; the bar then slides up unless the
  mouse is on it. It also closes when the pause menu or the end-of-piece panel opens.
- `--play-bar` (with `--play`) opens the bar as Enter does, for screenshots (self-test `play-bar`).

## Set up, then play it through (D224-D239; 2026-11-25)

`PlayPhase` SETUP / RUN, `App.play_start_run` / `play_retry` / `play_to_setup`, `draw_setup_bar` / `draw_run_bar`
(`src/app/play_screen.c3`); marked bars `play_set_bars` (`src/app/play_practice.c3`); `Session.set_end` (`src/play/session.c3`).
This replaces the loop (D12's "over and over" is now Retry, D226) and the live changes of D157/D158.
(The same day the setup moved into song select, D240-D247, see the next section: PV170, PV172, PV173 and the setup
parts of PV177-PV179 no longer apply.)
- **PV170 The setup bar (D230):** Start (focused) and each hand's mode; tempo, metronome, rubato, keyboard strip; then
  "Whole piece" (selected when nothing is marked; pressing it clears the marks), the marked bars, "Save as segment"
  (only while the marks aren't a saved segment yet) and the saved segments with name and Delete. The sheet and title
  line sit below the bar and move up when the run starts (the bar slides away). The Loop switch, the Play/Pause and
  Restart buttons and the "Loop on / off" action (L) are gone.
- **PV171 The setup is remembered:** hands, tempo, metronome, rubato and the marked bars (`[play] from, to` in
  piece.ini, -1 = whole piece) are saved at Start and when leaving; the piece opens with them, the view at the run's
  start. Marks that match a saved segment select it.
- **PV172 Keys in the setup (D236):** Enter or Space press the focused control; the menu's keys win, so tempo ↑/↓,
  H (hands), ←/→ (segments) and Space (the "Play / pause" action, now "Start (in the setup)") only work through MIDI
  bindings there. 1-9, [ ], Shift+←/→ (moves the view by a bar), S and M work. During a run: Enter (bar), M, hold R,
  the zoom keys; everything else does nothing.
- **PV173 Playing in the setup** starts nothing (the old "first chord starts in Wait mode" is gone); the keys sound
  and light the strip.
- **PV174 A run's end (D224):** marked bars end at the end of the last one: the pedal goes up and the score's notes
  stop there; no click at the end. The whole piece ends as before (the recording's own releases). Waiting, the run
  ends when the playhead reaches the end after the last chord.
- **PV175 The run's bar (D229):** Keyboard, Piano volume, Metronome, Click volume (the metronome volume). The volumes
  are the Settings values and are saved with them; "Piano volume" is new in Settings (the synth only: the piece and
  your own playing; Master volume still scales everything).
- **PV176 Hold R (D234):** 0.5 s; the screen darkens towards 75 % black while held; a MIDI-bound Retry works the same
  (note or button held).
- **PV177 After a run (D231):** the end panel has Retry (focused) and Back; Esc there = Back. The pause menu's Quit
  goes back to the setup too; Esc in the pause menu = Continue. Back to the setup puts the view at the run's start.
- **PV178 Percentage (D237, D238):** whole percent rounded down, bold 34 px at the right end of the title line; in the
  setup it shows where the view is. The title line now starts with what is to play ("to play: bars 5-12").
- **PV179 During a run** the sheet can't be dragged, the minimap not clicked, no symbol lights up or opens (D233); the
  marked bars stay shaded.
- D212-D215 now apply to the run's reduced bar: Enter opens it with the focus on Keyboard; in the setup the bar is
  always there and Enter presses the focused control.

## The setup in song select (D240-D247; 2026-11-25)

`src/app/song_setup.c3` (setup, sheet preview, bar fields), `song_select.c3` (loading, preview), `play_screen.c3`
(`play_load_score`, `play_start_run`, `play_lead_in`, segment-only drawing), `engrave_line_start` (`src/engrave/engrave.c3`).
- **PV180 The panel (D240, D244):** 55 % of the width. Title, Play and Remove, facts · last played; each hand's mode
  (one row per hand when the panel is narrower than 700 px); tempo, metronome, rubato; Whole piece, "from bar" / "to"
  and Save as segment; the sheet preview (the rest of the height); the saved segments with name and Delete. The
  keyboard switch isn't there (Settings and the run's bar); the piano roll is gone.
- **PV181 Loading:** the selected piece is read in the background 0.35 s after the selection settles, then engraved on
  the main thread into the play screen's state; Play reads it at once if it isn't loaded yet. Its setup is saved when
  the selection changes, on Play and when leaving song select.
- **PV182 The bar fields (D241):** written bar numbers: "from" is the first bar with that number, "to" the first with
  its number at or after it (a repeat's second time is marked on the sheet); one field empty = from the start / to the
  end, both empty = the whole piece; applied while typing as soon as they fit.
- **PV183 The sheet preview (D241, D245):** the grand staff fits its height (2-9 px per staff space); the wheel scrolls
  6 staff spaces a notch; a thin line shows where the preview plays; choosing a segment, Whole piece or typing in the
  fields scrolls it to the start of the bars (marking by mouse doesn't move it).
- **PV184 The preview's sound (D247):** both hands at 100 % (the setup's hands and tempo don't apply), the marked bars
  once, starting again whenever the marks change.
- **PV185 Lead-in (D242):** 1.5 s, also on Retry and after Continue when paused during it; none when only waiting (the
  run waits at its first chord anyway).
- **PV186 Only the run's bars (D242):** left of a segment's first bar only its line start, right of its last bar
  nothing (not even the next bar's signatures); a segment from bar 1 shows the piece's own opening.
- **PV187 Line start (D246):** brace, system line, the clefs, key signature (no cancelling naturals) and time
  signature in force at the first bar, spaced like the piece's opening; it scrolls away with the bar.
- **PV188 Symbol info while paused (D243):** the dimming is half as dark so the sheet stays readable; a click on a
  symbol outside the pause panel opens its info (the run stays paused); the symbol under the mouse lights up; Esc
  closes the info first, then continues. The pause and end panels are a little taller (their buttons didn't fit).
- **PV189 Practice actions in song select:** through MIDI bindings only (the search field takes the keys): Play / pause
  = Play, tempo +/-, hands, metronome, segments 1-9 and previous / next, [ ] at the bar in the middle of the preview,
  Shift+←/→ scroll the preview by a bar, S saves the marked bars as a segment.
- **PV190 Edge scrolling (D249):** within 60 px of the preview's left or right edge (a quarter of its width at most) it
  scrolls that way while marking bars or dragging the range's edges, up to 30 staff spaces a second at the edge and
  twice that further out; the marked range follows the mouse.
- The minimap is gone (D248, PV106's top strip): the title line starts 8 px from the top and the run's bar slides
  down from the top edge, its arrow tab there too.

## Milestone 3 step 1: Play mode, judging, live view (D208, D211, D219, D250-D253; 2026-11-26)

`src/play/judge.c3` (targets, zones, judging in the session), `src/app/play_judge.c3` (live view, --play-bot).
- **PV191 What is judged (D208, D253):** every key of every Wait-mode step of a Play hand (written notes struck
  together; tied continuations not), at the step's written position; not the notes outside the player's keyboard
  (D196, they are played for you) or outside the run. A press takes the nearest open note of its key within ±180 ms
  (a timed note before an ornament's at the same distance). The hand buttons read Wait / Play / Listen / Muted.
- **PV192 Ornaments (D71):** grace notes, the steps of turns and mordents and the notes of rolled chords count when
  their key is pressed from 0.35 s before to 0.6 s after their beat (their order isn't checked yet); a hit scores
  100 %, a missed one 0 %, and neither counts in nor breaks the combo. While a trill (its note and the one above) or a
  tremolo lasts (±0.1 s), presses of its notes are neither judged nor wrong; the trill's own note is judged like any
  other. Not yet: checking that a trill keeps alternating, or an arpeggio's order.
- **PV193 Accuracy:** the mean over every judged note, wrong press and ornament note, all weighted the same.
- **PV194 Press times:** the MIDI event's own timestamp on the audio clock (not the frame that handles it), less
  Settings → Audio offset (D19; set by hand until the calibration wizard, step 4).
- **PV195 Live view (D219):** judged noteheads tinted (Perfect cyan, Great green, Good yellow, Meh orange, Miss red:
  four new theme colours, editable in Settings; a Miss uses "Bad"); one label per chord and hand (its worst
  judgement) above its top notehead, rising and fading over 0.7 s; an ornament's notes get no label; a wrong press
  shows "Miss" at its red ghost (D131). The hit-error bar is 320 px wide (±180 ms), centred 22 px above the keyboard
  strip (near the bottom without it), with the windows in the judgement colours, a tick per hit for 4 s (late to the
  right) and an arrow at the average of the last ten. The combo ("12x") at the bottom left of the sheet, the
  accuracy (two decimals) under the percentage.
- **PV196 Keyboard strip in a scored run:** the keys of the Play hands' notes due in about the next third of a second
  get their hand colour's band; a wrong key held down is red.
- **PV197 Staves:** with a hand on Play, a Listen hand's staff is dimmed too (as with a waiting hand, D68).
- **PV198 End of a scored run:** the end panel shows accuracy, max combo and wrong notes (until the results screen,
  step 2).
- `--play-start play` (right hand Play, left Listen) and `--play-bot` (presses the notes with made-up errors) for the
  self-test shot `play-judged`.
- **PV199 Judgement colours** (replacing PV195's first ones; **replaced by D390: osu!'s colours**): Perfect blue
  `#338ced`, Great aqua `#00a888`, Good amber `#d28e05`, Meh violet `#9887ef`, Miss the theme's red; picked so that
  neighbouring judgements stay apart for colour-blind players too (checked with a palette validator against the dark
  background; the labels carry the rest). Still editable in Settings.

## Milestone 3 step 2: the results screen (D79, D232, D254-D257; 2026-11-26)

`src/play/result.c3` (RunResult), `src/app/play_results.c3` (the screen).
- **PV200 Which runs get results:** any run with a hand on Play (timed) or waiting (D232); a run with only Listen and
  Muted hands ends with the small end panel as before.
- **PV201 Layout:** the title and what was played (bars, hands, tempo) at the top; on the left the grade letter
  (112 px, in its colour), the accuracy, then Perfect / Great / Good / Meh / Miss / wrong notes with colour chips,
  ornaments hit (when there were any), max combo, time taken; on the right Timing (a 10 ms histogram over ±180 ms,
  early left, late right, each column in its window's colour, an arrow at the average and "on average 12 ms late"),
  Accuracy per bar, Weak spots; Retry (focused) and Back at the bottom left. Hovering a column shows its numbers.
  Not yet: ± against the personal best (step 3 brings the history).
- **PV202 Grade colours:** SS and S like Perfect, A Great, B Good, C Meh, D Miss (the same validated set).
- **PV203 Accuracy per bar (D256):** bars with nothing to play have no column; a red mark under bars with misses or
  wrong notes; a dashed line at 90 % (weak below it); the written bar numbers under the columns, spaced so they don't
  collide. A Wait run's columns are its chords right first time.
- **PV204 Weak spots (D254):** a bar is weak below 90 % (a Wait run: chords right first time); weak neighbours are
  merged (an empty bar between them ends a stretch); the three lowest, worst first. Practise (D255) marks the stretch
  in the setup and goes back to song select, its preview at the stretch.
- **PV205 Counting:** a timed run's bar accuracy counts its judged notes, ornament notes and wrong presses alike (as
  the whole run's accuracy does); the time taken leaves out pauses and the lead-in. A Wait run's wrong keys spoil the
  chord being played ("right first time" counts chords, and the steps of grace notes and turns are chords too).
- **PV206 Repeats in bar names:** a stretch, segment or "to play" whose first bar was played before in the run reads
  "bars 1-2, time 2" (D39 keeps the written numbers).
- `--play-bot` now plays Wait runs too (the chord when the playhead reaches it, now and then a wrong key first);
  self-test shot `play-results`.

## Milestone 3 step 3: the run history (D217-D222, D258-D261; 2026-11-26)

`src/stats/history.c3` (records, History), `src/app/history_screen.c3`, `play_results.c3` (recording, practice time).
- **PV207 runs.csv columns:** time, piece, from_bar, to_bar, kind (play / wait), hands (right / left / both), tempo_percent,
  rubato, accuracy, grade, max_combo, perfect, great, good, meh, miss, wrong, ornaments_hit, ornaments_missed,
  chords, first_try, mean_err_ms, duration_s. The bars are positions in playing order (-1 = the whole piece); their
  names are worked out from the piece when shown. This replaces milestone 1's draft layout (nothing had been written
  with it).
- **PV208 Personal bests (D258):** the highest accuracy with the same piece, bars, kind, hands and tempo (to 0.1 %);
  rubato is stored but not part of the key. The results say "a new best: +1.23 %" (in the good colour), "0.50 %
  below your best (93.10 %)" or "the first run like this". A piece played from outside the library has no history.
- **PV209 Practice time (D222, D261):** a line goes into practice.csv when a run finishes, on Retry, when leaving
  the play screen and when mtrain closes, with the running time since the last line (pauses and lead-ins don't
  count, under a second is skipped); mode play / wait / listen.
- **PV210 Song select (D259):** "Best like this: A 91.23 % (3 days ago)" or "No runs like this yet." (nothing for a
  setup without a Play or Wait hand), then "Last runs:" the piece's three newest; a History button between Play and
  Remove.
- **PV211 History screen (D218, D260):** buttons "All bars" and each range of bars played (in bar order); it opens on
  the bars set up now if they were played, else on All. The accuracy chart (0-100 %, the points in their grade's
  colour, a dashed 90 % line) and the tempo chart (0 to the highest, rounded up to 50 %), the runs evenly spaced
  oldest to newest, hovering a point shows its run; below, the runs newest first: when, bars, what was played,
  tempo, grade (with its colour chip), accuracy, max combo (Play runs), wrong notes, time. Esc goes back to song
  select or the results.
- `--history` (with `--play`) opens it for self-tests (shot `history`; the self-test library has made-up runs).

## Milestone 3 step 4: the calibration wizard (D19, D72, D262, D263; 2026-11-26)

`src/play/calibrate.c3` (the analysis), `src/app/calibrate_screen.c3` (the wizard, play_view_pos).
- **PV212 Taps and beats:** both parts at 100 bpm; four beats to settle in that don't count, then 50 counted beats
  (30 s). A tap is a piano key press (its MIDI timestamp on the audio clock), not the computer keyboard. Each tap's
  error to the nearest beat; the result is their median (a stray tap doesn't move it), its spread the median
  distance from it; at least 12 taps.
- **PV213 The parts:** the clicks are the metronome's (accented every fourth beat, at the metronome volume),
  scheduled sample-accurately; the visual part shows a large circle that is lit for 90 ms from each beat (on the
  audio clock), no sound. A progress bar and the taps so far; Skip and Cancel.
- **PV214 Results:** "Audio offset: +25 ms (45 taps, ±6 ms)", "not enough taps" or "skipped"; a warning when a spread
  is above 40 ms. Save puts them (whole ms) into Settings → Timing, kept with the other settings (D120); Try again;
  Cancel or Esc changes nothing.
- **PV215 What they do:** judging takes the audio offset off every press (D19, PV194); the play screen draws the
  sheet ahead by the visual offset less the audio offset while the music runs on its own (no hand waiting), so what
  you see lines up with what you hear.
- `--calibrate` (opens the wizard, self-test shot `calibrate`) and `--cal-bot` (taps by itself, 16 counted beats).

## Back in song select (2026-11-26)

- **PV216 Back follows the binding (replaces "Esc" in PV134 and PV137):** in song select the Pause/back action (its
  keys and MIDI controls) cancels the remove dialog, else stops editing a bar or segment name field (D101), else
  clears the search, else goes to the main menu. A bound key that types a character (a letter, digit, Space, … without
  Ctrl/Alt/Super) still goes to the search field.

## Speed in Wait runs and the one history chart (D264-D267; 2026-11-26)

- **PV217 Setup with a waiting hand:** "Tempo 100 % (waiting)" replaces the slider, the tempo keys do nothing; the
  tempo set for Play / Listen is kept (also in segments) and comes back when no hand waits. Listening hands play at
  100 % during a Wait run. New Wait runs are stored with tempo_percent 100.
- **PV218 The achieved tempo:** "100 %" is the piece with the run's own rubato setting; the time is duration_s as
  stored (without pauses and lead-in). Shown in the history (list, chart, hover) and on the results screen; "-" if the
  piece no longer has those bars. The ends aren't corrected: waiting alone finishes about half a second after the last
  chord (not after its written length), and a whole piece with a listening hand runs 0.3 s past its end.
- **PV219 The chart (replaces PV211's two):** "Progress", one % axis from 0 to 100 or the highest tempo rounded up to
  50, the dashed 90 % line; accuracy blue, tempo amber (fixed colours) with a legend; points no longer take the grade's
  colour (the list below still does); hovering shows one run's grade, accuracy and tempo.

## The monitor stays on (D268; 2026-11-26)

`src/gfx/screen_awake.c3`.
- **PV220 How:** mtrain's own X connection (libX11, libXext): XResetScreenSaver restarts the server's idle time, at
  most once a second; MIDI input also forces DPMS back on if the monitor is off. The user's xset settings aren't
  touched. X11 only (under Wayland it does nothing for the compositor).
- **PV221 What counts:** every MIDI message from a connected source except SysEx (keys, pedals, knobs, pads, bound
  controls). Music "runs" while the playhead moves: a run or song select's preview, not paused, and not stopped at a
  chord waiting for you. Playback alone doesn't wake a monitor switched off by hand. The calibration wizard and the
  audio test count only through your key presses.

## The history chart's axis (D269; 2026-11-26)

- **PV222 Gridlines (changes PV219):** solid hairlines every 10, 20, 25 or 50 % (the finest that divides the axis and
  keeps 22 px apart), labelled left and right; the 90 % line stays dashed, labelled where there is room; the chart is
  taller (36 % of the window's height, 130-400 px), giving up height in a small window so the list keeps about five
  rows.

## What a Wait run times (D272; 2026-11-26)

`src/play/session.c3` (wait_seconds).
- **PV223 Details (changes PV218's note on the ends):** a first key pressed before the music reaches the first note
  leaves the time running unless that note is still open when it gets there (then it stands until the next key). A
  chord stamped a moment before the music arrived counts from the arrival. A whole piece is timed to its end (not the
  0.3 s after it). Pauses don't count; practice time (D222) still counts all running time.
- **PV224 With D274:** only waiting now clicks the metronome when it is on and sounds the notes outside the keyboard
  (D196) in tempo; there is still no lead-in (D242, PV185); chords can still be played ahead of the music (D140).

## Playtime and attempts (D275-D280; 2026-11-26)

`src/stats/history.c3` (practice.csv, totals), `src/play/session.c3` (count_practice).
- **PV225 Counting:** a setup is the piece, bars, Play or Wait and the hands, at any tempo. A finished run counts as an
  attempt even without a key (a Play run missed altogether). Listen runs add time only. The 30 s run from the music
  reaching the note or from the last key, whichever is later; music that moves always counts.
- **PV226 Lines:** one per run, written when it finishes, on Retry, on leaving, when mtrain closes or another piece
  replaces it; runs under a second without a key are left out. start is now less the running time.
- **PV227 Showing (changes PV210's best line):** in the piece's panel a "This piece" line, then "This setup" with the
  best on the same line (only with a Play or Wait hand; no "No runs like this yet" any more); the overall total beside
  the "Song select" heading; "under a minute", "12 min", "2 h 8 min".

## Where a wrong note is drawn (D131; 2026-11-26)

- **PV228 Staff:** a wrong note's ghost is drawn on the staff (and in the clef there) of the player's own note it was
  most likely meant for, not by "middle C and up on top": waiting, the closest in pitch among the chord's keys to play;
  in a Play run, the closest in pitch among the judged notes within 1 s (else the closest in time).

## German (D281-D285; 2026-11-26)

`src/i18n/i18n.c3` (languages, note names), `resources/i18n/de.ini`, `test/i18n/i18n_test.c3`.
- **PV229 The list:** at the top of Settings, one row per file in `resources/i18n/` under its own name (`language.name`),
  English first; saved with the other settings (D120); Defaults goes back to English. A test checks every translation
  has English's keys and the same % placeholders in order.
- **PV230 Wording and limits:** MIDI notes are C Cis D Dis E F Fis G Gis A B H (minor keys small: "fis-Moll"); the
  keyboard range accepts German and international names; settings.ini and bindings.ini stay international. Key names in
  the binding editor are translated (still by US layout position, as before). Numbers keep the decimal point. Names
  already saved (segments such as "bars 1-8") stay as written. Some German labels are shortened to fit: "Suchen",
  "Zuletzt", "Persönlich", "Versteckte (Strg+H)", "Nochmal".

## Composers, groups and favorites (D287-D292; 2026-11-30)

`src/score/composers.c3` (the list), `src/import/midimeta.c3` (title and composer of a MIDI file),
`src/library/library.c3` (favorite, edited, meta), `src/app/song_select.c3` (groups, star, editing).
- **PV231 The list:** 32 composers (those in the owner's library plus a few common ones: Czerny, Handel, Joplin, Satie,
  Scarlatti, Scriabin); a name's first word that is a known surname or misspelling names the composer, compared without
  case or accents (so "Frediric Chopin in der Bearbeitung von Godowsky" is Chopin). English spellings: Frédéric Chopin,
  Pyotr Ilyich Tchaikovsky, Modest Mussorgsky, Sergei Rachmaninoff, Friedrich Burgmüller. Unknown names stay as written.
- **PV232 Reading a MIDI file:** only the first track. Title: its first two track names when it has no notes (format 1)
  or is the only track (format 0), the second left out when it is the same or names a hand. Composer: the first text
  event unless the copyright line contains it (the sequencer), it starts with a tempo or character word (Allegro,
  Andante, ... 31 words), or it is no short name (unknown names: at most 4 words, no digits or colon); else a known
  composer's "Name: " in front of the title. A known composer's surname in front of the title is dropped ("Chopin
  Prelude No. 6" → "Prelude No. 6"); runs of spaces become one, punctuation in front of a name goes (": Sonate in C"). MusicXML: its composer through the list.
- **PV233 Reading again:** piece.ini `meta` (now 2; 2 also trims punctuation in front); pieces with an older one get title and composer read again when
  the library is scanned (MIDI: meta events only, fast), unless `edited = true`; written back at once. On the owner's
  library: 334 of 336 get a composer (2 files name none), duplicate titles fall from many to 4 (files that don't name
  their movement).
- **PV234 Editing:** Edit in the panel shows Title and Composer fields (focus in Title) with Save / Cancel; Enter in
  either saves, Esc cancels; an empty title becomes the file name; the composer is kept as typed (not through the list).
- **PV235 The carousel (D294):** a group's card is 50 px high (a piece's 72), corners 4 px (pieces 12), filled with
  the accent colour mixed into the background (stronger under the mouse and for the cursor), a 5 px accent stripe on
  the left, ▶ closed / ▼ open, the name in bold, "N pieces" at the right; pieces are indented 34 px more. Favorites
  first, named "★ Favorites"; a favorite's card has a ★ at its right; inside Favorites a card's second line names the
  composer, inside a composer's group not. Groups A–Z by the name as shown (D308), Unknown composer last.
- **PV237 The cursor (D293):** the cursor is on a card; reaching a piece selects it (panel, preview), resting on a
  group's card keeps the piece selected (marked by its stripe). Nav right on one of a group's pieces closes the group (the
  cursor goes to its card); nav left goes to the panel (it never could before: the search field
  keeps the keys), where the four directions navigate its widgets; all four follow the nav bindings, except keys that
  type (h/j/k/l stay letters), and left / right only while the search is empty. Page Up / Page Down go to the previous / next group's card (from a piece,
  Page Up goes to its own group's card first). A click on a group's card puts the cursor there and opens or closes it;
  a click on a piece selects it, a second click plays. Open groups are remembered until the app closes (not saved);
  a piece selected another way (on entering, after an import or removal) opens its group. While searching every group
  is open and left / right move in the search text. Ctrl+D stars the piece in the panel, also with the cursor on a
  group's card. When a group opens or closes, its card stays where it is on screen.
- **PV236 Favorite star:** the panel's ★ button (just the star, so the row fits in German), highlighted when on; the
  composer line shows only when there is a composer; a piece selected in Favorites that is
  unstarred moves to its composer's group.

## Sight-reading (D295-D307; 2026-11-30)

`src/sight/sight.c3` (setup, choosing notes, a round, the files), `src/app/sight_screen.c3` (the screen),
`test/sight/sight_test.c3`; `--selftest sight [--sight-start [--sight-bot]]` for screenshots.
- **PV238 The setup:** Clef (Treble C4–C6, Bass C2–C4, Grand staff C2–C6; choosing one sets that range), the range as
  two note-name fields, Sharps and flats (None / On the notes / Key signatures), Notes at once (single, 2, 3, 4), for
  chords their width (a fifth 7, sixth 9, octave 12, tenth 16 semitones), notes per round (10 / 20 / 30 / 50, default
  30). Saved in settings.ini `[sight]`. Start narrows the range to the keyboard's (Settings → Keyboards) and says so;
  less than 5 keys left refuses with a line.
- **PV239 Choosing notes:** "On the notes": white keys as naturals, each black key as ♯ or ♭ (both spellings are
  candidates; no E♯ / C♭). Key signatures: one of the 13 from 6 flats to 6 sharps per round, the notes of its major
  scale spelled through it. Grand staff: middle C and up on the top staff. A chord: a weighted bottom note, then
  random others on its staff above it within the width, one per letter (no F with F♯), lowest first; never the same
  prompt twice in a row when there is a choice.
- **PV240 Adapting (D300):** per note as read (clef + spelled pitch, "G:F#4"): a moving average of its time (newest
  weight 0.3) and of "a wrong key first"; weight = (its time / the median over notes seen)² × (1 + 3 × misses),
  0.3–6; never shown: 2. A chord's time counts for each of its notes. `sight_notes.csv` (rewritten after each round).
- **PV241 Timing:** from the frame the prompt is first drawn plus the visual offset (Settings → Timing, D72) to the
  MIDI timestamp of the key that completes it. A chord's keys must each be struck after it appeared (keys held from
  the last one don't count). Outside a round (get ready, results) keys count for nothing. During a round the binding
  context is the play one, so MIDI keys bound to menu actions don't steer the screen; Esc goes back to the setup and
  drops the round.
- **PV242 The round screen:** "Get ready…" 1.2 s; the prompt engraved by the real engraver (a bar of whole notes, no
  time signature) up to 26 px per staff space; the hit pop-up (ms, "first try" / "N tries") in its own band above,
  rising and fading over 1.3 s; colours: green under 800 ms, yellow under 1600 ms, red from 1600 ms or after a wrong
  key (**replaced by D391:** the judgement colours in five steps); a wrong key tints the prompt red for 0.35 s and puts "try N" under it; the trail: the last 10 hits (notes,
  ms, ×attempts) with a colour bar. UI sounds: click on a hit, the combo-break blip on a wrong key.
- **PV243 Ghosts (D306):** each wrong key of the prompt as a red notehead (with ledger lines and an accidental when
  the key needs one) 3.8 staff spaces right of the prompt, up to three side by side, fading over 1.2 s (as D131);
  on the grand staff on the staff the key belongs to; cleared when the prompt is hit.
- **PV244 Results and history:** Average, Median, First try %, Total time (first prompt shown to last hit); the 5
  slowest prompts (those with a wrong key first ranked first), engraved with their time; the chart: average ms per
  round with the same setup (clef, range, sharps and flats, notes at once, width for chords, length; the key of a
  key-signature round not included), the last 60, axis rounded up to a second, hover for the round. `sight.csv` one
  line per finished round. Enter on Another round, Esc to the setup.

## Song select sort in the config (D291; 2026-11-30)
- **PV245 Kept sort:** `[songs] sort = title | last_played`, default title; changed by the sort buttons, read each time
  Song select opens, saved with the other settings when mtrain closes.

## Profiles (D310-D313; 2026-11-30)
- **PV246 Storage:** `~/.local/share/mtrain/profiles/<id>/` with `profile.ini` ([profile] name + the personal
  sections [gameplay], [replays], [sight], [songs], [interface], [theme]), `runs.csv`, `practice.csv`, `sight.csv`,
  `sight_notes.csv`, and `pieces/<hash>.ini` ([piece] favorite, last_played; [play]; [segment.N]). The id is a
  number (1, 2, ...) that never changes; the name is free text. `settings.ini` keeps the shared sections and
  `[profile] current`. Personal settings found in settings.ini (from before profiles) count until the profile saves
  its own; a new profile starts with the defaults.
- **PV247 Migration:** on the first start without a profiles folder: the four history files move into profile 1;
  from every piece.ini, `favorite`, `last_played`, [play] and [segment.N] move into the profile's pieces file (the
  rest stays). Once only.
- **PV248 The dropdown (D314):** at (20, 20), 280 px wide; one rounded shape in the secondary buttons' colour with the name,
  which grows downwards with a thin border when open (the name keeps its colour, a rounded highlight on hover);
  it slides open in about 0.2 s (the list is clipped while it grows; the rows have no background of their own). Open while the mouse is over the name or the open list, after a click / Enter on
  the name until a click elsewhere or Esc, while a field in it is being typed in, and while the right-click menu is
  open. The profile playing is marked ✓ and highlighted. The main menu's buttons get no clicks under it.
- **PV249 Fields and right-click menu (D315):** a small panel at the mouse with Rename and Delete (Delete greyed out for
  the only profile). The field's hint: "Name", or "Type <name> to delete". Enter confirms; Esc, or a click elsewhere,
  cancels. A new profile is switched to at once and the dropdown closes.
- **PV250 Switching:** saves the settings and the open piece's setup to the profile leaving, then loads the other's
  settings (language and colours apply at once), history, sight-reading statistics, favourites and last played.
  Song select's open groups and search stay as they were.
- **PV251 Removing a piece** deletes its file in every profile's pieces folder; its runs stay in the history files.

## Song select's piece panel (D316; 2026-11-30)
- **PV252 Header:** the title 24 px bold; ☆ (★ in the accent colour when a favourite) and ⋯ as round icon buttons at its
  right. ⋯ opens a small menu under it: Edit, Remove (Remove still asks first). History moved onto the stat tiles.
- **PV253 Meta line:** "<composer> · N bars · m:ss · played … ago"; the file format and the note counts per hand are gone.
- **PV254 Stat tiles:** 50 px high, three equal tiles: time played ("–" when none) / "played"; "N tries" / "N finished";
  the last three grades in their colours ("–" when none) / "best of this setup: B 85.9 %" or "last runs". The whole row
  is one button that opens the piece's history.
- **PV255 Setup:** labels 90 px wide (a 5 px dot in the hand's colour before Right / Left); each hand's switch up to
  440 px, the mode picked an accent pill inside it; tempo: label, slider (no label column of its own), 50 / 75 / 100 %
  picks; Metronome and Rubato on the next row.
- **PV256 Bars:** tabs above the sheet: Whole piece, "N · name" per saved segment, + (only while bars are selected and
  not saved). Right-click on a segment: Rename (the chip becomes a name field with the name selected; Enter keeps it,
  Esc or a click elsewhere drops it), Delete (no confirmation; it can be saved again with +). A segment named after its
  bars is saved without a name, so its label follows the language. On the sheet's top right a pill: "Type bars…" or the
  bars selected with ✕; clicking it shows the from / to fields there until neither has the focus. The minimum sheet
  height is 70 px.
- **PV257 Play:** at the bottom right, 1.15 x the widget height, at least 220 px: "▶ Play", "▶ Play bars 3-12" or
  "▶ Play <segment>".
- **PV258 Following (D317):** the sheet glides (rate 6/s) to put the line a quarter from the left once it leaves the
  middle 10-90 % of the view; not while bars are being marked or an edge dragged.
- **PV259 Pause button (D318):** 0.9 x the bars' widget height, 8 px in from the sheet's top left, ❚❚ / ▶; the pause
  state is not saved (mtrain starts playing previews again). A new piece selected while paused starts from its start
  when unpaused.
- **PV260 Click (D319):** "without moving" = less than 4 px; the second is the playback tick between the engraving's
  columns around the click; outside the bars selected, the preview starts at the selection's start.

## Mouse side buttons (D320; 2026-11-30)
- **PV261 Buttons:** GLFW buttons 4-8 (numbered from 1 as on most mice and in xev's 8/9 = GLFW 4/5); in bindings.ini
  `mouse:[Shift+][Ctrl+][Alt+][Super+]N`; shown as "Mouse N" ("Maustaste N"). They fire on press, are held until
  released (D234), don't repeat, and reach the bindings also while a text field has the keys (they type nothing); not
  while the file browser is open. None are bound by default.

## Sight-reading screen (D321, D322; 2026-11-30)
- **PV262 Switch cells:** a connected switch's cells are as wide as their labels with the room left shared out evenly
  (so "Key signatures" fits at 1280 px); the hand mode switches of D316 use the same switch now.
- **PV263 Chart:** speed in the accent colour (pink), accuracy in accent2 (blue); both axes in five steps, the ms axis
  in whole hundreds per step from 0 up past the slowest round (at least 1000 ms); the last 60 rounds; the newest round
  and the hovered one drawn larger, a thin line marks the hovered round.
- **PV264 Labels:** "Range", "Accidentals", "Chord width", "Notes" (shorter for the label column); tiles "rounds",
  "best speed", "last speed", "last accuracy".

## SDL3 instead of GLFW (D324, D327–D330; 2026-11-30)

`src/gfx/sdl.c3`, `src/gfx/keys.c3`, `src/gfx/window.c3`, `src/gfx/screen_awake.c3`, `csrc/sdl_check.c`.
- **PV265 Key codes (D328):** mtrain's own key, mouse button, modifier and action constants in `gfx` (`gfx::KEY_A`,
  `gfx::MOD_SHIFT`, `gfx::PRESS`, ...) as plain `int` constants, not a C3 enum, with the numbers GLFW used. The code
  relies on ranges (Shift..Super, the printable keys, the keypad) and InputEvent.key holds keys and mouse buttons alike,
  so the switch from GLFW was a rename of `glfw::` to `gfx::`. Alternative: a `Key` enum, which would touch every key
  comparison and InputEvent.
- **PV266 Scancode table:** SDL scancodes map to those codes by US position; the ISO key left of Z is `KEY_WORLD_1`,
  the ISO # key beside Enter is `KEY_BACKSLASH`, the context-menu key `KEY_MENU`; keys without a code (media keys,
  F25 never comes) are dropped instead of arriving as "unknown".
- **PV267 Layout check:** `csrc/sdl_check.c` static-asserts the event struct offsets and constants declared in
  `sdl.c3` against SDL's headers, so a changed SDL stops the build instead of misreading events.
- **PV268 Window:** app id / window class "mtrain" (SDL_SetAppMetadata); resizable, high pixel density; created
  hidden and grown by display scale ÷ pixel density so 1280×720 means 100 % (as GLFW's scale-to-monitor did; Wayland
  scales by itself); borderless fullscreen is SDL's desktop fullscreen on the window's display, which also restores
  the window. Text input is on all the time on desktop (on Android it would show the on-screen keyboard; later).
- **PV269 Primary selection (D92):** now through SDL, so select-to-copy / middle-click paste also works on Wayland.
- **PV270 Screen hold (D330):** SDL holds the screensaver off from MIDI input or moving music until 5 s after the last
  of either; mtrain re-enables the screensaver right after SDL starts (SDL's default is to keep it off while running).
- **PV271 Debug overlay:** (removed by D331.) `lib/glfw.c3l` and the GLFW backend files were removed.

## The Android port (D323–D338; 2026-11-30, owner away: "work on the engine and make everything including the UI work on android")

Built without a phone: everything below compiles into `build/android/mtrain.apk` and the shared code is tested on
desktop, but **none of it has run on a device yet**. `scripts/android/build.sh`, `android/`, `src/gfx/platform.c3`,
`src/midi/android.c3`, `csrc/android_midi.c`, `csrc/android_glue.c`.
- **PV272 Dependencies:** SDL3 3.4.20 and FluidSynth 2.6.3 (the desktop's versions) are downloaded by the build script
  from their release tarballs (checked SHA-256) and built with the NDK into `build/android/prefix`, **not committed to
  `lib/`** as D31 says for third-party code (SDL's source is 15 MB). FluidSynth without glib (`osal=cpp11`), its audio
  drivers, libsndfile (so **no .sf3** SoundFonts on Android), OpenMP, LADSPA, network, DLS and signalsmith.
- **PV273 The app:** id `io.github.teero888.mtrain`, version 0.1.0 (code 1), landscape (either way round), immersive
  full screen, launcher icon: an adaptive icon (the launcher's own shape, filled), Leland's treble clef in the default accent (#2961eb, D345) on the background gradient, drawn by scripts/android/make_icon.py
  (`android/res/mipmap-xxxhdpi/ic_launcher.png`). Signed with the standard debug key (`~/.android/debug.keystore`,
  created by the script if missing).
- **PV274 Building:** c3c builds a static library (`mtrain-android` target, C files at -O2), the NDK's clang links
  `libmain.so` (`-z defs`, 16 KB pages): c3c's own Android link of a shared library used the executable's start file
  and no compiler-rt. `libmain.so`, `libSDL3.so`, `libfluidsynth.so`, `libc++_shared.so` go uncompressed into the APK.
  `lib/opengl.c3l/manifest.json` got an `android-aarch64` entry (GLESv3).
- **PV275 Storage:** everything in the app's internal storage: `config/`, `data/`, `cache/` (`paths::set_root`), and
  `resources/`, unpacked from the APK's assets on the first start and again when the APK's `files.txt` (with a build
  stamp) changes. Uninstalling the app deletes it all.
- **PV276 OpenGL ES 3.0:** the same shaders under `#version 300 es` + highp. `MTRAIN_GLES=1` makes the desktop build
  use OpenGL ES too: all self-test screens pass that way and look the same as with OpenGL 3.3 (Mesa).
- **PV277 MIDI (D325):** up to 32 devices (slots = the "client" numbers) with up to 16 output ports each; the reader
  thread polls the open ports every 1 ms (AMidi can't wait); every device is auto-connected like on Linux. Bluetooth
  MIDI devices appear once connected in the system's settings (mtrain doesn't pair them). The MIDI monitor's test
  note goes to input port 0 of every device that has one. Raw bytes are parsed by `MidiParser` (midi.c3, tested).
- **PV278 Importing:** Import (main menu, song select) opens the system's file picker (several files, any type); the
  picked files are copied into the app's cache under their own names, imported as if dropped on the window, then
  deleted. mtrain's own file browser (D87) isn't used on Android.
- **PV279 SoundFonts (D57: none bundled):** a picked `.sf2` moves into `data/soundfonts/`, becomes the SoundFont and
  loads at once (the old one is unloaded). With "auto", the first SoundFont in that folder is used. While none is
  installed, the main menu says the piano is silent and offers "Choose a SoundFont…" (also in Settings → Audio).
- **PV280 Touch:** a vertical drag of 10+ units that starts in a scroll area scrolls it (the tap underneath isn't a
  click), with a fling of 0.35 s of the finger's speed at release; sideways drags stay with the widgets (sliders). A
  finger held still for 0.5 s is the right button (right click; held on: right drag, e.g. marking bars, D170). The
  last touch position stays the hover point, so hover-only things (chart details, the profile dropdown) still show.
  The run's bar (D229) opens with a tap at the top edge and closes with a tap below it. `MTRAIN_TOUCH=1` turns the
  touch behaviour on in the desktop build (with the mouse as the finger).
- **PV281 On-screen keyboard:** shown while a text field the player tapped (or one mtrain focuses for them, like a
  rename) has the keys; fields that only hold the keys (song select's search, D104) don't bring it up.
- **PV282 Size:** on a touch screen the system's scale is capped so the UI has at least 1280 × 720 units, the size
  every screen is laid out for: a phone gets about 1.5× (text and buttons are small; Settings → UI scale enlarges).
- **PV283 Cutouts:** ~~the UI is drawn inside the system's safe area~~ replaced by D339: the UI fills the whole screen.
- **PV284 Background:** mtrain keeps running there (SDL_ANDROID_BLOCK_ON_PAUSE = 0) but draws nothing; going there
  pauses a run (pause menu), pauses song select's preview, stops all notes and saves the settings and bindings. The
  audio stream keeps running (silent): stopping it would disturb the audio clock.
- **PV285 Back button:** it is Esc (D58 back); on the main menu it does nothing.
- **PV286 Log:** stdout and stderr go to the system log under the tag `mtrain` (`adb logcat -s mtrain`).
- **PV287 Hidden on Android:** the borderless fullscreen switch (always full screen), opening folders (the folder
  paths in Settings are plain text). Quit stays.
- **PV288 Fallback fonts (D117):** instead of fontconfig, `/system/fonts`, Roboto and Noto Sans first, no emoji,
  serif or mono fonts.
- **PV289 Unchanged on Android:** the FPS cap (D30; vsync is on by default there, D344), the language (English until changed), the
  sample rate (48 kHz) and the low-latency audio profile.
- **PV290 Sliders on touch screens:** a press only arms a slider; it moves on a sideways drag (past the 10-unit slop)
  or a tap, so a finger scrolling the Settings list over "Sheet music size" no longer sets it (on the owner's phone
  the sheet came out about three times too big).
- **PV291 Android audio buffer:** 2 x 256 frames (10.7 ms at 48 kHz) instead of the desktop's 2 x 128; 128-frame
  blocks crackled in dense passages on the owner's phone. AAudio's buffer is set by mtrain (allowSetBufferCapacity),
  where AAudio's own default had been about 50 ms in total.

## Windows port, step 1 (2026-12-01)

- **PV292 Windows dependencies:** the official prebuilt Windows zips (SDL3 3.4.20 VC, FluidSynth 2.6.3
  win10-x64 / win11-arm64), not built from source. SDL's own `SDL3.dll` is shipped, not the older one in FluidSynth's
  zip (FluidSynth on ARM64 links SDL3; 3.4 is ABI-compatible with the 3.2 it was built with).
- **PV293 Deps script in bash:** `scripts/windows/get-deps.sh` runs in Git Bash like the other scripts, instead of the
  PowerShell script the plan named. The MSVC build steps in CI use pwsh, because Git Bash's `link` shadows link.exe.
- **PV294 Static C runtime (`wincrt: static`):** no Visual C++ redistributable needed; the FluidSynth and SDL DLLs
  don't need it either.
- **PV295 GUI subsystem:** `main` is `@winmain` on Windows, so no console window opens. As a result, log output isn't
  visible on Windows yet. Attaching to the parent console when started from a terminal is a later option.
- **PV296 Windows MIDI stub:** `src/midi/winmm.c3` is a stub with no sources until step 5. `test/midi/midi_test.c3`
  (real ALSA clients) is Linux only.
- **PV297 Opening folders on Windows:** explorer.exe's exit code is ignored (it is 1 even on success).

## Windows port, step 2 (2026-12-01)

- **PV298 "/" inside mtrain on Windows:** paths keep "/" as the separator (Windows file functions accept it), and
  backslashes become slashes where a path comes from Windows: %APPDATA%, %LOCALAPPDATA%, %USERPROFILE%, the exe path,
  $MTRAIN_RESOURCES, dropped files. Showing "\" to the player is part of step 4 (file browser).
- **PV299 Config and data in one folder:** with D351 both are %APPDATA%\mtrain; their files don't collide
  (settings.ini and bindings.ini vs songs/, profiles/, sight*.csv, soundfonts/).
- **PV300 Saves on Windows:** the atomic "write .tmp, rename over" uses MoveFileExW (replace existing, write through),
  because Windows' rename() fails when the target exists. A SoundFont that moves into <data>/soundfonts may also be
  copied across drives.
- **PV301 Default profile name on Windows:** %USERNAME%, capitalised like $USER on Linux (D313).

## Windows port, step 3 (2026-12-01)

- **PV302 Windows fallback fonts (D352):** first a fixed list of the Windows UI fonts per script (Segoe UI, Segoe UI
  Symbol, Segoe UI Historic, Segoe UI Emoji, Nirmala UI, Ebrima, Microsoft YaHei, Yu Gothic, Malgun Gothic, Leelawadee
  UI, ... Microsoft Sans Serif, Arial), then every font in %WINDIR%\Fonts, then %LOCALAPPDATA%\Microsoft\Windows\Fonts
  (fonts installed without admin rights). Segoe UI Emoji is allowed: unlike Android's emoji font it has outlines.
  Checked under Wine with stand-in fonts.
- **PV303 SoundFont chooser (D355):** the file browser in a SoundFont mode. It lists only .sf2/.sf3, takes one file
  ("Use this SoundFont"), has no "Import whole folder" and no recent folders, and its preview panel says the file is
  copied. It starts in the import browser's last folder, else home.
- **PV304 Copying (D356):** on a thread, through "<name>.part", renamed over an older copy with the same name. The
  original file stays. Choosing is disabled while a copy runs; quitting stops the copy and removes the partial file.
  Picking a file that is already in <data>/soundfonts just selects it.
- **PV305 Main-menu hint everywhere:** "No SoundFont yet" with its button shows on every platform when no SoundFont was
  found or chosen, and shows the copy while it runs. (Before, only on Android; on Linux it shows only without the
  system SoundFont packages.)
- **PV306 Audio backends:** `wasapi` and `dsound` join the settings' audio backend values. `default` is miniaudio's
  order, WASAPI first on Windows.
- **PV307 `--choose-soundfont <dir>`:** opens the chooser at startup, for screenshots, like `--browse`.

## Windows port, step 4 (2026-12-01)

- **PV308 Places on Windows:** Home, Desktop, Documents, Downloads and Music from the Known Folders (they follow
  OneDrive and moved folders), then every drive as "<volume name> (C:)", or "C:" without a name. Only local drives
  are asked for their name, because a network drive that's gone can take seconds to answer. Empty card readers and
  DVD drives show no "insert a disk" dialog. No bookmarks section (GTK only).
- **PV309 Up and roots:** "Up" stops at a drive ("C:/") or a network share ("//server/share/"). Drives are reached
  through the sidebar; there is no "all drives" level. A typed "d:" opens D:\, and a path starting with "\" is on the
  current drive.
- **PV310 Hidden on Windows:** the hidden or system attribute, or a name starting with "." (as on Linux), behind the
  same toggle and Ctrl+H.
- **PV311 Backslashes on screen:** the path field, "not found" messages and the folders in Settings show "\" on
  Windows; typed paths may use either. Explorer gets the "\" form.

## Windows port, step 5 (2026-12-01)

- **PV312 WinMM devices:** each input device is a source with one port, kept by name (WinMM's device numbers shift
  on hot-plug). A second device with the same name shows as "Name (2)". Hot-plug is noticed by comparing the device
  list twice a second, since WinMM sends no notice.
- **PV313 Event times:** WinMM's millisecond stamp plus the smallest stamp-to-callback delay seen so far. This drops
  the callback's jitter, is never later than the callback, and lets the offset creep up by 0.1 ms per second to
  follow clock drift. To be checked on the owner's PC (step 6).
- **PV314 SysEx:** four 1 KB buffers per device, re-queued from the callback (as RtMidi does). Longer messages span
  buffers and are joined by the parser (D118).
- **PV315 MIDI out:** every output port except software synths (the Microsoft GS Wavetable Synth), opened on the first
  send so mtrain doesn't hold them otherwise.
- **PV316 Device in use:** a device another program has shows "(in use by another program)" in the MIDI monitor, is
  logged, and is tried again on each rescan. There is no notice outside the MIDI monitor yet.
- **PV317 Source names in the MIDI monitor:** a port named like its device shows the name once ("Launchkey MK4 49"
  instead of "Launchkey MK4 49: Launchkey MK4 49"); this also affects Android.
- **PV318 SDL struct check:** csrc/sdl_check.c uses a negative-size array instead of _Static_assert, which MSVC's
  C compiler only knows with /std:c11. This was the first CI failure.

## Windows port, step 6 (2026-12-01)

- **PV319 Frame pacing on Windows:** the first capped frame sets the system timer to 1 ms (timeBeginPeriod; Windows
  drops it when mtrain ends), and the busy-wait covers the last 2 ms instead of 1.5 ms. Without this, Windows' default
  15.6 ms sleep would cut a 240 fps cap to about 64 fps.

## Windows port, step 7 (2026-12-01)

- **PV320 Windows layout:** the zip and the install folder hold mtrain.exe, the DLLs and resources/ side by side, so
  resource_dir also tries <executable dir>/resources (after <executable dir>/../resources for Linux's bin/mtrain).
- **PV321 Exe icon:** make_icon.py also writes packaging/windows/mtrain.ico (16 to 256 px, the Android launcher's
  rounded square); scripts/windows/build.ps1 compiles packaging/windows/mtrain.rc with rc.exe and links it in with
  -z. SDL uses the exe's first icon for its windows.
- **PV322 Windows build script:** scripts/windows/build.ps1 <arch> (used by CI) also names the cross cl.exe when the
  developer shell's host differs from the target, instead of a per-architecture value in the workflow.
- **PV323 Packaging script:** scripts/windows/package.sh (Git Bash like get-deps.sh, not the plan's package.ps1) zips
  a top-level mtrain/ folder with 7-Zip and runs Inno Setup 6 (installed with choco in CI when the runner lacks it).
- **PV324 Installer:** one fixed AppId for all versions and architectures (a new installer updates the old install);
  English and German wizard; resources/ is cleared before files are copied; the uninstaller leaves %APPDATA%\mtrain
  alone; "Launch mtrain" at the end.
- **PV325 Job names:** the Windows jobs are named windows-x64 / windows-arm64; values both share (runner, C3 zip and
  checksum) left the matrix, because GitHub lists every matrix value in a job's name.

## Vsync stutter (2026-12-01)

Owner: "vsync turns the fps into a stuttery mess. very much noticeable on android and windows tablets", and "on my
phone, with vsync off i get about 200 fps, but with vsync on i get 30".
- **PV326 No FPS cap with vsync:** the limiter is off while vsync is on (the display paces the frames). With both, the
  limiter resynchronised every few frames and slept after a swap, which can make the next frame miss its refresh.
  The cap setting stays and applies again when vsync is off.
- **PV327 Even frame times with vsync (gfx/frame_clock.c3):** vsync'd swaps return unevenly, so drawing each frame for
  the moment its swap returned made the scrolling jump. A frame is drawn for the last frame's time plus whole refresh
  periods (at least one; two after a dropped frame or on a 120 Hz screen shown at 60), pulled 10 % of the way toward
  the measured time each frame; the period is learned within 10 % of the reported refresh rate; more than four
  periods off (a stall) starts again from the measured time. App.play_now, gfx time and dt all use that time within
  a frame; MIDI presses keep their own timestamps.

## Rendering and UI performance (2026-12-01)

Owner: "can you do profiling and optimization on the rendering/UI code? it seems to be pretty heavy on lower end
devices". Measured headless (Xvfb, software OpenGL) with the new --frame-report; build = making a frame on the CPU,
swap = submitting and drawing it. Before → after, mean ms: menu 0.22/1.76 → 0.10/1.75, song select 0.45/2.74 →
0.18/2.00, settings 6.41/4.99 → 0.78/3.50, play (Liszt, listening) 0.53/2.12 → 0.27/2.02. Draw calls per frame:
settings 145 → 49, play 60 → 4, menu 16 → 2.
- **PV328 --frame-report:** prints, at exit, the mean/median/p95/max of building a frame and of its swap (first 30
  frames left out), the fill per shape kind in screens' worth of pixels, quads and draw calls. For profiling.
- **PV329 Kerning cache:** every glyph pair went through stb_truetype's GPOS lookup on every measure and draw (most of
  the settings screen's 6.4 ms). Fonts keep the result per pair in a hash map, with a 2048-slot direct-mapped cache in
  front of it; the ASCII glyphs are kept in a plain array beside the glyph map.
- **PV330 Shapes don't switch textures:** rectangles and rounded shapes don't sample a texture, so they no longer bind
  the white texture; text and boxes in between share a draw call.
- **PV331 Lazy clipping:** a clip change sets the scissor only when the next quad comes, and ends the draw call only if
  the scissor box in pixels changes.
- **PV332 Big rounded rectangles in parts:** only strips along the edges work out the rounded shape per pixel; the
  inside of a fill is a plain quad, that of an outline isn't drawn (a panel's 1-pixel border used to shade the whole
  panel).
- **PV333 fit_left:** the folder rows' shortened paths are found by a binary search instead of measuring once per
  character.

## Specks in glyphs (2026-12-02)

Owner: "why are there artifacts in the font rendering" (grey dots where the strokes of 1, 7 and m join).
- **PV334 Distances to the real outline:** fonts build glyphs from overlapping contours, and the SDF generator measured
  the distance to every contour edge, including those buried inside the overlap. The outline is now cut into
  half-pixel pieces and only pieces with the inside on one side and the outside on the other count for the distance
  (consecutive ones merged back into one segment); inside/outside still comes from the whole outline. Glyph
  generation costs about 15-30 % more (ASCII in Nunito: 96 → 123 ms, then cached on disk). The glyph cache version
  goes to 5, so old caches are rebuilt.

## Instruments of MIDI files (2026-12-07)

Building D365/D366 (round 85).
- **PV335 A part:** the notes of one track on one channel (so format 0 files with an instrument per channel have parts
  too); its program is the channel's at its first note. A part that is an exact copy of an earlier one on the same
  channel (Tropic Fever has one) is left out. Files with one part show nothing new; their sheet and sound are as before.
- **PV336 Defaults without a piano-family part:** the part with the most notes is played, a bass (General MIDI 32-39) or
  drum part only when there is nothing else. A drum part (channel 10) can't be played when the file has anything
  else, and one part is always played (the switch refuses to take the last one off Play).
- **PV337 Where it is kept:** `[parts] modes = play,listen,muted,...` in the profile's file for the piece, next to the
  hands' modes; a list that doesn't fit the file gives the defaults. piece.ini's note counts and range stay those of
  the defaults.
- **PV338 Sound of the parts played along:** on synth channels 32 + their channel in the file (SYNTH_CHANNELS 32 → 48),
  with their programs, pitch bends and controllers 1, 6, 7, 10, 11, 38, 64, 91, 100, 101; a seek or a start in the
  middle sets each channel as the file has it there. The hands get the pedal and controllers of the channels played
  (and of channels without notes), no longer those of every channel.
- **PV339 Their instruments:** from a General MIDI SoundFont loaded beside the player's when a piece with parts played
  along opens: the first of /usr/share/soundfonts/FluidR3_GM.sf2, FluidR3_GM.sf3, freepats-general-midi.sf2 that
  exists and isn't the player's own, its banks moved up by 200 so the hands and live playing keep the player's
  SoundFont. An instrument neither SoundFont has becomes the nearest one of its family of eight that one has, else the
  piano; a drum kit the standard kit, else silence. While it loads (about 0.1 s for freepats) the synth is silent.
  freepats has only 45 of the 128 instruments (no orchestral strings or brass): FluidR3 sounds much closer.
- **PV340 Setup panel:** a row "Instruments" under Metronome / Rubato, only for files with an instrument other than
  the piano family (a piano piece on several tracks has nothing to choose), shows the instruments played (each name
  once; "2 of 11 played" when they don't fit) and how many there are. Clicking it opens a panel over the list of
  pieces, so the sheet stays in view and follows the changes; a click outside, ✕ or Esc closes it. Each instrument has
  its General MIDI name (drums: "Drums"), its notes and track name (when they fit) and a Play / Listen / Muted switch
  (drums: Listen / Muted).
- **PV341 Switching without a stall:** the switch moves at once; the piece is read again on song select's loader thread
  and replaces the one loaded when it is in (a newer switch or another piece drops it). Building the timeline of the
  parts played along uses insertion sorts (they come nearly in order; quicksort took 300 ms on On a Razor-Blade, now
  the whole timeline takes at most 55 ms).

## 32-bit ARM Android (D367-D372; 2026-12-08)

The c3c fork (~/software/c3c, branch `android-arm`, based on the 0.8.6 commit f86ceff that mtrain used, not on the
fork's master, which is 172 commits further) and mtrain's side of it.
- **PV342 The target:** `android-arm`, triple `armv7a-unknown-linux-androideabi`; CPU features as the NDK's clang uses
  for armeabi-v7a (VFPv3 with 32 registers, NEON, thread pointer from TPIDRURO), floats passed in core registers
  (androideabi is a soft-float ABI); ARM mode, not Thumb. jmp_buf 64 words (bionic's _JBLEN on arm).
- **PV343 The calling convention:** a new `c_abi_arm.c` following Clang's ARMABIInfo for AAPCS and AAPCS-VFP:
  aggregates up to 4 bytes returned in r0, larger ones in memory; arguments as [N x i32] (or [N x i64] when 8-byte
  aligned), over 64 bytes byval; small ints extended. Checked by comparing the LLVM IR of matching C (NDK clang) and C3
  functions, and by a static armv7 test binary under qemu-arm: structs both ways, varargs, threads, 64-bit atomics.
  (32-bit bionic aborts when the host's pids are over 65535; the test runs in a new pid namespace: `unshare -Urp --fork
  --mount-proc qemu-arm ./rt`.)
- **PV344 Fixed along the way in c3c:** ARM's setup treated every OS as Windows (`if (os)`) and ended in an UNREACHABLE;
  the names of the VFP4 features were missing; `$$syscall` on ARM (svc #0, number in r7), which std::thread needs;
  linking for android-arm with c3c itself (NDK folder arm-linux-androideabi, /system/bin/linker, compiler-rt's builtins
  for __aeabi_idiv and the like; mtrain links with the NDK's clang, this is for `c3c test` and other users).
  Stdlib, wrong for 32-bit bionic: `struct stat` (bionic's ARM layout, 104 bytes: st_mode was read from the wrong place,
  so nothing was a directory), `dirent.d_off` (64 bits on every Android), `Pthread_key_t` (int on Android, passed by
  value). Layouts checked against the NDK's clang (offsetof) and with real stat/readdir/pthread-key calls under qemu.
- **PV348 Testing armv7 without a phone:** the unit tests built for android-arm (and for android-aarch64, to tell
  32-bit bugs from Android-under-qemu artifacts), linked static with the NDK's clang (android_glue.o left out: it moves
  stdout to logcat; SDL/FluidSynth left unresolved), each test run alone under qemu with `--test-noleak` (the leak
  tracker calls backtrace(), which bionic for API 29 lacks) and a throwaway HOME, one architecture at a time (the tests
  share build/test-tmp). Before the stdlib fixes armv7 failed 13 tests more than arm64 (all file related); after them
  both give the same result: 193 of 199 pass. The 6 others fail the same way on both and are not 32-bit bugs: 4 synth
  tests (FluidSynth isn't linked into this test binary), the settings defaults test (it expects the desktop's vsync off;
  Android's is on, D344) and resource unpacking (it reads through SDL, not linked either).
- **PV345 mtrain's 32-bit fixes:** only the MIDI reader: chunk and meta lengths are uint, the position sz (32 bits on
  ARM), so `MidiReader.end_after` / `skip` clamp to the end of the data instead of adding (a huge length from a broken
  file could otherwise move the position backwards).
- **PV346 Build layout:** SDL3 and FluidSynth per ABI in build/android/<abi>/prefix (arm64 moved from build/android/prefix),
  sources and Java built once; `--abi` builds one; `--install` / `--run` without `--abi` build only the phone's ABI
  (`ro.product.cpu.abi`). Both APKs get the same versionCode (D342's run number): sideloaded, each phone only ever has
  one of them, so they need not differ (a store would want different ones).
- **PV347 CI:** a `c3c` job builds the fork at `C3_COMMIT` for Linux (Ubuntu 22.04) and Windows with c3c's own prebuilt
  LLVM (`C3_FETCH_LLVM`, pinned to llvm_23.1.5, the version on the owner's machine), cached per commit, handed to the other
  jobs as an artifact. Release files: mtrain-<version>-arm64.apk and mtrain-<version>-armv7.apk. c3c's CMake always adds
  -Werror; Ubuntu 22.04's GCC 11 stopped on a false maybe-uninitialized warning in upstream's sema_expr.c (upstream builds
  on 24.04), so CI deletes that line before configuring (not built on 24.04: that compiler might need a newer glibc than
  the 22.04 Linux job has). The same for MSVC's /WX on Windows: windows-latest's MSVC 14.52 (Visual Studio 18) warns
  C4047 where 0.8.6 returns pointers as bool (upstream moved to 14.52 only after 0.8.6).

## Sight-reading as a row (D373-D379; 2026-12-09)

- **PV349 The row is chosen at the start of a round:** all its prompts at once, each by the note statistics as they
  were when the round started (D300) and different from the one before. Before, each prompt was chosen after the
  previous hit, so a round adapted to itself; a row has to be on screen ahead. Alternative: choose a few notes ahead and
  engrave again as the round goes on.
- **PV350 Clef and key stay at the left:** the line's start (clef, key signature, brace) is drawn fixed at the left
  and the notes scroll past it (clipped there), so the clef and key are always in view; the play screen lets them
  scroll away. Engraved with `engrave_line_start`, which now takes the engrave options (no time signature).
- **PV351 Size and place:** the row has the play screen's sheet size (D138's zoom; smaller when the row's ledger lines
  need it), the note to play at a third of the width as the play screen's playhead (D129), on Wait mode's soft band; the
  glide eases out over 0.15 s and moves by notes, so changing the spacing keeps the note to play at the point.
  Played notes use the play screen's dim colour. "Get ready" hides the row as before; the first note's time starts
  when the row is first drawn (D72's visual offset added, as before).
- **PV352 How the row is laid out:** each prompt engraved as its own 1/4 bar with a whole-note head (so accidentals
  never carry from note to note), no time signature, bar lines not drawn except the row's final one. The spacing is
  done when drawing: each note's reach left (accidentals) and right (notehead, seconds, ledger lines) is measured
  once, and notes are the slider's distance apart but never closer than 1 staff space between one note's symbols and
  the next one's.
- **PV353 Spacing slider:** labelled "Spacing" ("Abstand"), the value shown as a percentage of 4.5 staff spaces
  (67-200 %), arrow keys in steps of 0.25; centred between the title and the numbers, placed for the widest numbers so
  it doesn't move; left out when the window leaves it less than 200 px. Saved as `spacing` in the profile's [sight].
- **PV354 Wrong keys' ghosts (D306) in a row:** in one column 1.6 staff spaces right of the note's symbols (before:
  staggered up to three columns right of a lone prompt). A wrong key opens room after the note for them (eased in about
  0.1 s), so they never cover the next note; it closes again once the note is played.
- **PV355 Old note statistics:** sight_notes.csv is kept as it is; its times were reaction times, the row's are
  times from the previous note, and the running averages (EMA 0.3) move to the new ones within a few hits of each note.
- **PV356 Slowest notes on the results screen:** drawn like the row, without bar lines, the staff ending where the bar
  does (before, the staff ran a space past the final bar line, which looked like stubs or a repeat sign).
- **PV357 Thin lines vanishing (owner: "some of the staff lines aren't shown"):** the shape shader took its edge
  softening from fwidth of the distance, which is about zero across the middle of a thin shape (the distance is
  symmetric there), so a line under a pixel thick could vanish depending on where it fell. The softening now never
  goes below the pixel size taken from the shape's local coordinates; edges of everything else draw as before.
- **PV358 Leak fixed:** SightView.build initialised the engraving before engrave() initialised it again, leaking the
  first set of lists for every prompt built (each prompt before, the slowest notes now).

## Sight-reading's Listen mode (D380-D386; 2026-12-09)

- **PV359 The flow of a listening round:** after "Get ready" the reference plays; the first note 1.6 s later; each
  next note 0.5 s after the one before is found (so the found note is written and the row has moved first). Keys
  pressed before a note is heard don't count (as before a note is shown in reading).
- **PV360 Notes heard and the staff:** the reference and the notes found are drawn in the ink, not dimmed (nothing
  ahead to tell them from); the band at the point glows while the note sounds; a wrong key's ghost is drawn at the
  point itself (the note isn't drawn there) and no room is opened for it. The staff still runs to the row's end.
- **PV361 Channel and loudness:** the notes heard play on the play screen's right-hand channel (16), velocity 90;
  one still ringing is struck again when it comes up again; leaving or restarting a round lets go of everything.
- **PV362 Statistics apart (D300):** notes heard are kept in sight_notes.csv under their key alone ("L:F#4", for F#4
  and Gb4 alike), so how well a note is read and how well it is heard adapt apart.
- **PV363 Storage:** `mode = read | listen` in the profile's [sight]; sight.csv got a 15th column `mode`; rows
  without it (all rounds so far) read as Read. The file's header line stays as it was written first.
- **PV364 Strings:** Mode / Read / Listen, "reference", "higher" / "lower" (German: Modus / Lesen / Hören,
  "Referenz", "höher" / "tiefer").
- **PV365 The Size slider (D387):** shown as a percentage (100 % = Settings' 1.00), steps of 5 % for keys; the two
  sliders share the room between the title and the numbers (each up to 320 px with its value), only Spacing when there
  is no room for both, neither without room for Spacing. The limits 0.4-3.0 are now one pair of constants
  (store::SHEET_ZOOM_MIN/MAX) used by Settings, the zoom keys, the sheet test and sight-reading. A size the row can't
  fit (its ledger lines in the window's height) is still capped there, so the slider's top end may change nothing.

## The file name on song select's cards (D389; 2026-12-09)

- **PV366 Look:** 13 px (the line beside it is 15 px), the dim text colour at 80 % opacity, right-aligned to the line's
  end, at least 20 px after the format and length.
- **PV367 Too long:** the extension is kept and the end of the rest is cut with "…"
  ("Hungarian_Rhapsody_No2_in_C-shar….musicxml"); when not even "…" and the extension fit, nothing is shown.
- **PV368 The name:** the library entry's `original_name` (the name it was imported with; the library copy has the same
  name).

## osu!'s judgement colours (D390; 2026-12-09)

- **PV369 Replacing the old defaults:** after the theme is read (settings.ini, then the profile's), Bad, Perfect, Great,
  Good and Meh are each replaced by the new default when they equal the old one exactly (`ThemeColors.replace_old_defaults`,
  alpha included; a `#rrggbb` without alpha counts as opaque). The file is rewritten with the new colours on the next
  save. Not shown anywhere; Settings' Default buttons give the new colours too.

## The playhead on the noteheads, silent keys while calibrating (D392, D393; 2026-12-14)

- **PV370 The middle:** a fixed 0.65 staff spaces right of the column (half a black or half notehead,
  `Engraving.playhead_x`), also between notes and over rests, so the line moves as evenly as before. Not exact for whole
  notes (their middle is 0.1 spaces further right) and for heads on the stem's other side in a second, which stand a
  notehead's width beside the line.
- **PV371 Song select:** a click on the sheet (D319) plays from where the line will be drawn, so it starts under the mouse.
- **PV372 Silent keys:** only new presses are kept from the synth (`Midi.keys_muted`, all MIDI backends); releases and the
  pedal still reach it, so nothing held from before goes on sounding. Only while a part runs, not on the wizard's first
  and last page. The first page says so ("Your keys make no sound meanwhile.").

## Hidden notes in sight-reading (D397-D401; 2026-12-14)

- **PV373 The choice:** a switch Off / 1 / 2 / 3 / 4 under the chord width, default Off, only shown in the Read mode
  (Listen draws no note before it is found anyway; the setting is kept). With chords a hidden "note" is a whole chord.
  Strings: Hidden notes / Off (German: Versteckte Noten / Aus).
- **PV374 Vanishing:** a note fades out over 0.15 s, as long as the row's glide, with its accidental and ledger lines;
  nothing marks its place. The band still shows where the note to play is, and the final bar line stays. A note shown
  after a wrong key comes back at once and fades the same way when it is played.
- **PV375 The countdown:** 3, 2, 1 where the hit pop-up comes, "Get ready…" small under it. Spacing and Size work
  meanwhile.
- **PV376 Storage:** `hidden = 0-4` in the profile's [sight]; sight.csv got a 16th column `hidden` (0 in Listen
  rounds); rows without it (all rounds so far) have none hidden, so the charts so far stay as they are.

## A choppy sheet, Space for the preview, unzip on Windows (D402; 2026-12-14)

- **PV377 Gliding between ticks:** the sheet's place was rounded to whole ticks. A MusicXML file may have 1 or 2 ticks a
  quarter (its `divisions`), so the sheet jumped once or twice a beat; MIDI files have hundreds. What moves is now placed
  between ticks (`Timeline.tick_pos_at`, `Engraving.x_at_pos`): the play screen and song select's preview line. Still on
  whole ticks: where a wrong key's ghost is drawn in a run in tempo and where a click on the preview starts it (at most
  a quarter beat off with 2 ticks a quarter). Alternative: more ticks for such files on import.
- **PV378 Space (D402):** fixed, like Delete and Ctrl+D there, not in Bindings. Only while the search field has the
  keyboard; held down it counts once. A preview that has played to its end starts again (the button too; before, it
  took two presses).
- **PV379 Windows' dependencies:** `get-deps.sh` unpacks with Windows' own tar.exe where Git Bash has no unzip (GitHub's
  runners).
- **PV380 The line of a paused preview** (owner: "why does pausing the preview hide the play line"): it stays where the
  preview goes on from: where it was paused, where the sheet was clicked since, or the start of the piece or the marked
  bars. Before, it was only drawn while playing.

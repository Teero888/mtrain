# Windows port plan

Decided in round 80 (D347–D354): WinMM MIDI, built on native Windows CI runners, released as a portable zip and an
Inno Setup installer, no bundled SoundFont, data in AppData, font fallback by scanning C:\Windows\Fonts, tested on
a real Windows PC, x64 and ARM64.

## Steps

1. **Toolchain and first build**
   - Add a `mtrain-windows` target to `project.json` (x64; ARM64 as a second target), linking `SDL3`, `fluidsynth` and
     `winmm`, with the GUI subsystem so no console window opens, and an icon/version `.rc`.
   - Add `scripts/windows/get-deps.sh` (Git Bash, PV293), which fetches the official SDL3 and FluidSynth Windows
     binaries with pinned versions and SHA-256 checks.
   - Checked: c3c 0.8.6 has a `windows-aarch64` target and a native ARM64 compiler, and FluidSynth and SDL publish
     ARM64 Windows builds. D354 needs no fallback.
   - Compile with a stub `Midi` (`src/midi/none.c3`, `@feat(WIN32)`) so the app starts before MIDI exists.
2. **Paths and libc** (D351)
   - `store/paths.c3`: `%APPDATA%\mtrain` for CONFIG and DATA, `%LOCALAPPDATA%\mtrain` for CACHE, the exe path from
     `GetModuleFileNameW`, and a join helper that handles drive roots.
   - Replace the atomic rename (`libc::rename` in `ini.c3`, `gfx/font.c3`, `app/import.c3`) with one helper that uses
     `MoveFileExW(MOVEFILE_REPLACE_EXISTING)` on Windows.
   - `localtime_r` becomes `localtime_s`, `$USER` becomes `%USERNAME%`, and the `S_IFDIR` check goes through the stdlib.
   - Make every path UTF-8 to UTF-16, including FluidSynth's `fluid_synth_sfload` with non-ASCII paths.
3. **Fonts and sound** (D350, D352)
   - `csrc/font_shim.c`: a `_WIN32` branch that scans `%WINDIR%\Fonts`, with Segoe UI, Segoe UI Symbol and
     Segoe UI Emoji first. It reuses the Android scanner's structure.
   - `audio/fluidsynth.c3`: no system SoundFont list on Windows. With no SoundFont, show a first-run prompt that picks
     a `.sf2`/`.sf3` and copies it to `<data>/soundfonts`. (The UX is still to be decided with the owner.)
   - `csrc/audio_shim.c` and the Backend enum: add WASAPI and DirectSound, and hide ALSA/Pulse/JACK on Windows.
4. **File browser**
   - Places: Home, Known Folders (Desktop, Documents, Downloads, Music) and every drive letter. GTK bookmarks are
     Linux only.
   - Navigation: accept `\` and `/`, show `\`, "up" stops at `C:\`, and the root is a list of drives.
   - Hidden files use the Windows hidden attribute, not a leading dot.
5. **WinMM MIDI backend** (D347): `src/midi/winmm.c3`, `@feat(WIN32)`, with the same API as `alsa.c3`
   - `midiInGetNumDevs`/`midiInGetDevCapsW` for the source list. Poll the device list from the reader thread for
     hot-plug (WinMM has no notifications).
   - `midiInOpen` with `CALLBACK_FUNCTION`: the callback pushes onto the event queue (both main and audio
     consumers) and respects `blocked_notes`.
   - SysEx: prepare and queue `MIDIHDR` buffers, and re-queue them after each `MIM_LONGDATA`.
   - Timestamps: the callback's milliseconds since `midiInStart` are anchored to `clock::now()` when the device opens,
     and the anchor is re-checked like `Midi.reanchor()`.
   - MIDI out through `midiOutOpen`/`midiOutShortMsg`.
   - A device that another app has open fails with `MMSYSERR_ALLOCATED`, so show a clear status message for that case.
6. **Timing**
   - `gfx/frame_limiter.c3`: on Windows, call `timeBeginPeriod(1)` or use a high-resolution waitable timer, and keep
     the busy-wait tail.
   - On the real PC: check MIDI-to-judge timing and audio latency (WASAPI shared mode) and compare them with Linux.
7. **Packaging and CI** (D348, D349)
   - `build.yml`: a `windows` job on `windows-latest` for x64 and ARM64 (ARM64 cross-compiled, D359) that installs c3c for
     Windows, runs build-deps, builds, runs `c3c test`, then packages.
   - `scripts/windows/package.ps1` builds `mtrain-<ver>-windows-<arch>.zip` (exe, DLLs, resources, LICENSE, README)
     and `mtrain-<ver>-windows-<arch>-setup.exe` (Inno Setup: Start-menu entry, uninstaller). Both are attached to
     releases.
   - README: Windows download and build sections. Unsigned binaries trigger a SmartScreen warning (code signing is
     still to be decided).
8. **Testing on the real PC** (D353)
   - Launchkey input and hot-plug, sustain, SysEx bindings.
   - High-DPI and mixed-DPI monitors, fullscreen/borderless, GL on Intel/AMD/NVIDIA.
   - Non-ASCII user names and paths, both the installer and the zip, the screensaver hold.

## Still to raise with the owner when the step comes up
- First-run SoundFont prompt: its wording, where it appears, and whether it links to a SoundFont download page.
- Installer details: per-user or all-users install, desktop icon, file associations for .mid/.musicxml/.mxl.
- Code signing (none for now, or a certificate).
- ARM64 fallback if the c3c or FluidSynth ARM64 builds aren't available.

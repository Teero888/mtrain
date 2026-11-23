# Provisional decisions (need owner review)

Made autonomously during the overnight session (2026-11-23/24) while the owner was away, as agreed
("decide provisionally, log for review"). Each item is the simplest reversible option. **None of these is a
final decision.** Confirm, change or reject them; confirmed items move into `DECISIONS.md`.

Format: **choice**, then alternatives considered and why this was picked.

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

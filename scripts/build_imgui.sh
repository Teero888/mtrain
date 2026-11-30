#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Builds Dear ImGui + cimgui + the SDL3/OpenGL3 backends + csrc/imgui_glue.cpp into
# build/imgui/libmtimgui.a, linked only by the mtrain-debug target (D37, D77).
# Usage: scripts/build_imgui.sh   (CXX=g++ to use another compiler)
set -euo pipefail
cd "$(dirname "$0")/.."
out=build/imgui
mkdir -p "$out/obj"
cxx=${CXX:-clang++}
flags=(-O2 -fPIC -std=c++17 -Ilib -Ilib/imgui -Ilib/imgui/backends -Ilib/cimgui
       '-DIMGUI_IMPL_API=extern "C"' -DCIMGUI_USE_OPENGL3 $(pkg-config --cflags sdl3))
srcs=(lib/imgui/imgui.cpp lib/imgui/imgui_draw.cpp lib/imgui/imgui_tables.cpp lib/imgui/imgui_widgets.cpp
      lib/imgui/imgui_demo.cpp lib/imgui/backends/imgui_impl_sdl3.cpp lib/imgui/backends/imgui_impl_opengl3.cpp
      lib/cimgui/cimgui.cpp lib/cimgui/cimgui_impl.cpp csrc/imgui_glue.cpp)
objs=()
pids=()
for src in "${srcs[@]}"; do
	obj="$out/obj/$(basename "${src%.cpp}").o"
	objs+=("$obj")
	if [[ ! -f $obj || $src -nt $obj || $0 -nt $obj ]]; then
		echo "CXX $src"
		"$cxx" "${flags[@]}" -c "$src" -o "$obj" &
		pids+=($!)
	fi
done
for pid in "${pids[@]}"; do wait "$pid"; done
rm -f "$out/libmtimgui.a"
ar rcs "$out/libmtimgui.a" "${objs[@]}"
echo "built $out/libmtimgui.a"

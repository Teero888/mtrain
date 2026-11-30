#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Builds SDL3 and FluidSynth into a prefix, for Linux release builds on systems that lack them (CI's Ubuntu 22.04,
# kept old so the AppImage runs on older distributions too). Same pinned versions as scripts/android/build.sh.
#   scripts/linux/build-deps.sh <prefix>
# Then: CPATH=<prefix>/include LIBRARY_PATH=<prefix>/lib LD_LIBRARY_PATH=<prefix>/lib c3c build mtrain
set -euo pipefail
cd "$(dirname "$0")/../.."

prefix=$(realpath -m "${1:?usage: build-deps.sh <prefix>}")
SDL_VERSION=3.4.20
SDL_SHA256=f3bb06f55bed9557227a700af2ea62e49497ebdf58037732a731a5fb3ef8581f
FS_VERSION=2.6.3
FS_SHA256=c51ebe04c8a445f4a7dd5a86e09a27b5c5af547756574edc52fc61c88ebe8427

work=build/linux-deps
mkdir -p "$work" "$prefix"
fetch() { # url file sha256
	[[ -f $work/$2 ]] || curl -fsSL -o "$work/$2" "$1"
	echo "$3  $work/$2" | sha256sum -c --quiet -
}
cmake_common=(-G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" -DCMAKE_INSTALL_LIBDIR=lib)

if [[ ! -f $prefix/lib/libSDL3.so ]]; then
	fetch "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_VERSION/SDL3-$SDL_VERSION.tar.gz" \
		"SDL3-$SDL_VERSION.tar.gz" $SDL_SHA256
	rm -rf "$work/SDL3-$SDL_VERSION" "$work/sdl3-build"
	tar -xzf "$work/SDL3-$SDL_VERSION.tar.gz" -C "$work"
	cmake -S "$work/SDL3-$SDL_VERSION" -B "$work/sdl3-build" "${cmake_common[@]}" -DSDL_SHARED=ON -DSDL_STATIC=OFF \
		-DSDL_TEST_LIBRARY=OFF
	cmake --build "$work/sdl3-build"
	cmake --install "$work/sdl3-build"
fi

# FluidSynth without glib (osal=cpp11) and without its own audio/MIDI drivers (miniaudio plays, mtrain reads MIDI);
# libsndfile stays on for .sf3 SoundFonts.
if [[ ! -f $prefix/lib/libfluidsynth.so ]]; then
	fetch "https://github.com/FluidSynth/fluidsynth/archive/refs/tags/v$FS_VERSION.tar.gz" \
		"fluidsynth-$FS_VERSION.tar.gz" $FS_SHA256
	rm -rf "$work/fluidsynth-$FS_VERSION" "$work/fs-build"
	tar -xzf "$work/fluidsynth-$FS_VERSION.tar.gz" -C "$work"
	off=()
	for o in alsa aufile dbus ipv6 jack ladspa midishare opensles oboe network oss sdl3 pulseaudio pipewire readline \
	         openmp native-dls signalsmith systemd; do
		off+=("-Denable-$o=OFF")
	done
	cmake -S "$work/fluidsynth-$FS_VERSION" -B "$work/fs-build" "${cmake_common[@]}" -Dosal=cpp11 \
		-DBUILD_SHARED_LIBS=ON "${off[@]}"
	cmake --build "$work/fs-build"
	cmake --install "$work/fs-build"
fi
echo "SDL3 $SDL_VERSION and FluidSynth $FS_VERSION in $prefix"

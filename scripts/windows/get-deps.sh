#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Fetches the official Windows builds of SDL3 and FluidSynth (same versions as scripts/linux/build-deps.sh) into
# build/windows/<arch>: include/ (SDL headers for csrc/sdl_check.c), lib/ (import libraries), bin/ (DLLs to ship).
# Runs in Git Bash (CI's Windows runners, D348).
#   scripts/windows/get-deps.sh <x64|arm64>
# Then: c3c build mtrain-windows (x64) or c3c build mtrain-windows-arm64
set -euo pipefail
cd "$(dirname "$0")/../.."

arch=${1:?usage: get-deps.sh <x64|arm64>}
SDL_VERSION=3.4.20
SDL_SHA256=1ec3009655ee37b1f73e52b3b120acc5afd8abaf9532f3303b1bf1dfe91b5969
FS_VERSION=2.6.3
case $arch in
	x64) fs_build=win10-x64-cpp11; FS_SHA256=5522023a247de0e7d27c7678733d5abe7a591ef3b5fa400a520b8b50e0ae3791 ;;
	arm64) fs_build=win11-arm64-cpp11; FS_SHA256=6e43f8cf3733551a104b6deb36fc8cc4b99e7fbf913ed1ae4142ea82d22bfb90 ;;
	*) echo "unknown architecture $arch (x64 or arm64)" >&2; exit 1 ;;
esac

work=build/windows/dl
prefix=build/windows/$arch
mkdir -p "$work"
fetch() { # url file sha256
	[[ -f $work/$2 ]] || curl -fsSL -o "$work/$2" "$1"
	echo "$3  $work/$2" | sha256sum -c --quiet -
}
# Git Bash doesn't always come with unzip (GitHub's Windows runners lost it); Windows' own tar.exe reads zips too.
extract() { # zip folder
	if command -v unzip > /dev/null; then
		unzip -q "$1" -d "$2"
	else
		"$(cygpath -u "${SYSTEMROOT:-C:\\Windows}")/System32/tar.exe" -xf "$1" -C "$2"
	fi
}

fetch "https://github.com/libsdl-org/SDL/releases/download/release-$SDL_VERSION/SDL3-devel-$SDL_VERSION-VC.zip" \
	"SDL3-devel-$SDL_VERSION-VC.zip" $SDL_SHA256
fs_name=fluidsynth-v$FS_VERSION-$fs_build
fetch "https://github.com/FluidSynth/fluidsynth/releases/download/v$FS_VERSION/$fs_name.zip" "$fs_name.zip" $FS_SHA256

rm -rf "$prefix" "$work/x"
mkdir -p "$prefix/include" "$prefix/lib" "$prefix/bin" "$work/x"
extract "$work/SDL3-devel-$SDL_VERSION-VC.zip" "$work/x"
extract "$work/$fs_name.zip" "$work/x"
sdl=$work/x/SDL3-$SDL_VERSION
cp -r "$sdl/include/SDL3" "$prefix/include/"
cp "$sdl/lib/$arch/SDL3.lib" "$prefix/lib/"
cp "$sdl/lib/$arch/SDL3.dll" "$prefix/bin/"
cp "$work/x/$fs_name/lib/libfluidsynth-3.lib" "$prefix/lib/"
# FluidSynth's zip carries an older SDL3.dll of its own; the one from SDL's release is shipped instead.
for dll in "$work/x/$fs_name"/bin/*.dll; do
	[[ $(basename "$dll") == SDL3.dll ]] || cp "$dll" "$prefix/bin/"
done
rm -rf "$work/x"
echo "SDL3 $SDL_VERSION and FluidSynth $FS_VERSION for $arch in $prefix"

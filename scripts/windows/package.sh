#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Packages a built build/mtrain.exe for Windows release downloads, into build/dist (D349):
#   mtrain-<version>-windows-<arch>.zip         mtrain/ with mtrain.exe, the SDL3/FluidSynth DLLs, resources/,
#                                               LICENSE and README.md (portable: unzip and run)
#   mtrain-<version>-windows-<arch>-setup.exe   the same as an installer (Inno Setup 6, packaging/windows/mtrain.iss)
#   scripts/windows/package.sh <version> <x64|arm64> [--no-installer]
# Runs in Git Bash (CI's Windows runners); needs 7-Zip and, for the installer, Inno Setup 6 (iscc).
set -euo pipefail
cd "$(dirname "$0")/../.."

version=${1:?usage: package.sh <version> <x64|arm64> [--no-installer]}
arch=${2:?usage: package.sh <version> <x64|arm64> [--no-installer]}
installer=1
[[ ${3:-} == --no-installer ]] && installer=0
[[ -f build/mtrain.exe ]] || { echo "build/mtrain.exe is missing: scripts/windows/build.ps1 $arch first" >&2; exit 1; }

dist=build/dist
name=mtrain-$version-windows-$arch
rm -rf "$dist"
mkdir -p "$dist/mtrain"
cp build/mtrain.exe build/windows/"$arch"/bin/*.dll "$dist/mtrain/"
cp -r resources "$dist/mtrain/"
rm -f "$dist/mtrain/resources/.gitkeep"
cp LICENSE README.md "$dist/mtrain/"
(cd "$dist" && 7z a -tzip -mx=9 -bso0 "$name.zip" mtrain)
echo "built $dist/$name.zip"

if (( installer )); then
	iscc=$(command -v iscc || true)
	[[ -n $iscc ]] || iscc="/c/Program Files (x86)/Inno Setup 6/ISCC.exe"
	[[ -x $iscc ]] || { echo "Inno Setup 6 (iscc) is missing" >&2; exit 1; }
	# "-" options, not "/": Git Bash would turn "/Q" and "/D..." into Windows paths. Absolute paths: iscc resolves
	# relative ones from the .iss file's folder.
	"$iscc" -Q "-DAppVersion=$version" "-DArch=$arch" "-DSourceDir=$(cygpath -aw "$dist/mtrain")" \
		"-DOutputDir=$(cygpath -aw "$dist")" "$(cygpath -aw packaging/windows/mtrain.iss)"
	echo "built $dist/$name-setup.exe"
fi
rm -rf "${dist:?}/mtrain"

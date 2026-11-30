#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Packages a built build/mtrain for Linux release downloads, into build/dist:
#   mtrain-<version>-linux-x86_64.tar.gz   bin/mtrain + resources/ (uses the system's SDL3, FluidSynth, ...)
#   mtrain-<version>-x86_64.AppImage       the same with those libraries inside (linuxdeploy)
#   scripts/linux/package.sh <version> [--no-appimage]
# mtrain finds its resources next to its binary's folder (<bin>/../resources), so both keep that layout.
set -euo pipefail
cd "$(dirname "$0")/../.."

version=${1:?usage: package.sh <version> [--no-appimage]}
appimage=1
[[ ${2:-} == --no-appimage ]] && appimage=0

LINUXDEPLOY_TAG=1-alpha-20251107-1
LINUXDEPLOY_SHA256=c20cd71e3a4e3b80c3483cef793cda3f4e990aca14014d23c544ca3ce1270b4d

dist=build/dist
rm -rf "$dist"
mkdir -p "$dist"
[[ -x build/mtrain ]] || { echo "build/mtrain is missing: c3c build mtrain first" >&2; exit 1; }

# ---- tarball
name=mtrain-$version-linux-x86_64
mkdir -p "$dist/$name/bin"
cp build/mtrain "$dist/$name/bin/"
strip "$dist/$name/bin/mtrain"
cp -r resources "$dist/$name/"
cp LICENSE README.md "$dist/$name/"
tar -czf "$dist/$name.tar.gz" -C "$dist" "$name"
rm -rf "${dist:?}/$name"
echo "built $dist/$name.tar.gz"

(( appimage )) || exit 0

# ---- AppImage: linuxdeploy copies in the libraries mtrain links (not the ones every system has: libc, GL, fontconfig)
tool=build/linuxdeploy-$LINUXDEPLOY_TAG-x86_64.AppImage
if [[ ! -f $tool ]]; then
	curl -fsSL -o "$tool.part" \
		"https://github.com/linuxdeploy/linuxdeploy/releases/download/$LINUXDEPLOY_TAG/linuxdeploy-x86_64.AppImage"
	mv "$tool.part" "$tool"
fi
echo "$LINUXDEPLOY_SHA256  $tool" | sha256sum -c --quiet -
chmod +x "$tool"
app=$dist/AppDir
mkdir -p "$app/usr/bin"
cp build/mtrain "$app/usr/bin/"
cp -r resources "$app/usr/"
mkdir -p "$app/usr/share/icons/hicolor/192x192/apps"
cp android/res/mipmap-xxxhdpi/ic_launcher.png "$app/usr/share/icons/hicolor/192x192/apps/mtrain.png"
# APPIMAGE_EXTRACT_AND_RUN: no FUSE needed (CI runners have none)
(cd "$dist" && APPIMAGE_EXTRACT_AND_RUN=1 LDAI_OUTPUT="mtrain-$version-x86_64.AppImage" "../../$tool" \
	--appdir AppDir --executable AppDir/usr/bin/mtrain --desktop-file ../../packaging/linux/mtrain.desktop \
	--icon-file AppDir/usr/share/icons/hicolor/192x192/apps/mtrain.png --output appimage > linuxdeploy.log 2>&1) \
	|| { cat "$dist/linuxdeploy.log"; exit 1; }
rm -rf "$app" "$dist/linuxdeploy.log"
echo "built $dist/mtrain-$version-x86_64.AppImage"

#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Renders every milestone-1 test screen and the file browser headless (Xvfb) into build/shots/<screen>.png, with throwaway
# XDG folders so your real settings/library are untouched and the silent audio device so nothing plays.
# Usage: scripts/selftest.sh [binary]   (default build/mtrain)
set -uo pipefail
cd "$(dirname "$0")/.."
bin=${1:-build/mtrain}
xdg=build/selftest-xdg
rm -rf "$xdg"
mkdir -p "$xdg"/{config,data,cache} build/shots
fail=0
for screen in hub renderer text ui midi audio settings bindings library; do
	log="build/shots/$screen.log"
	if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
	   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest "$screen" --frames 60 \
	   --screenshot "build/shots/$screen.png" >"$log" 2>&1; then
		if grep -q '^layout:' "$log"; then
			echo "FAIL  $screen ($(grep '^layout:' "$log"))"
			fail=1
			continue
		fi
		echo "ok    $screen"
	else
		echo "FAIL  $screen (see $log)"
		fail=1
	fi
done
# The file browser (D87), opened on test/data so the preview shows the MusicXML fixture.
log=build/shots/browser.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest library --browse test/data --frames 60 \
   --screenshot build/shots/browser.png >"$log" 2>&1; then
	echo "ok    browser"
else
	echo "FAIL  browser (see $log)"
	fail=1
fi
exit $fail

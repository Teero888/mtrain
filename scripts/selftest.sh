#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Renders the main menu, song select, every test screen and the file browser headless (Xvfb) into build/shots/<screen>.png, with throwaway
# XDG folders so your real settings/library are untouched and the silent audio device so nothing plays.
# Usage: scripts/selftest.sh [binary]   (default build/mtrain)
set -uo pipefail
cd "$(dirname "$0")/.."
bin=${1:-build/mtrain}
xdg=build/selftest-xdg
rm -rf "$xdg"
mkdir -p "$xdg"/{config,data,cache} build/shots
# One piece in the throwaway library, so song select has something to show.
mkdir -p "$xdg/data/mtrain/songs/selftest"
cp test/data/engrave/notation.musicxml "$xdg/data/mtrain/songs/selftest/"
# Bars 2-3 marked and saved as a segment (D241, D171), so song select shows its setup with them.
printf '[piece]\ntitle = Notation Test\nformat = musicxml\noriginal_name = notation.musicxml\nmeasures = 4\nduration_s = 8\n[play]\nfrom = 1\nto = 2\n[segment.1]\nname = Middle\nfrom = 1\nto = 2\n' \
	> "$xdg/data/mtrain/songs/selftest/piece.ini"
# Made-up runs of the first piece, for song select's best and last runs and the history screen (M3 step 3).
now=$(date +%s)
{
	echo "time,piece,from_bar,to_bar,kind,hands,tempo_percent,rubato,accuracy,grade,max_combo,perfect,great,good,meh,miss,wrong,ornaments_hit,ornaments_missed,chords,first_try,mean_err_ms,duration_s"
	for i in 1 2 3 4 5 6 7 8; do
		echo "$((now - (9 - i) * 86400)),selftest,1,2,play,both,$((60 + i * 5)).0,0,$((70 + i * 3)).5,B,$((10 + i)),$((5 + i)),4,3,2,1,1,0,0,0,0,12.0,9.5"
	done
	echo "$((now - 3600)),selftest,-1,-1,wait,right,100.0,0,91.0,A,0,0,0,0,0,0,2,0,0,22,20,0.0,40.0"
} > "$xdg/data/mtrain/runs.csv"
# A second piece: two bars at 200 %, for a short scored run to the results screen.
mkdir -p "$xdg/data/mtrain/songs/selftest2"
cp test/data/features.musicxml "$xdg/data/mtrain/songs/selftest2/"
printf '[piece]\ntitle = Results Test\nformat = musicxml\noriginal_name = features.musicxml\n[play]\ntempo = 200\nfrom = 0\nto = 1\n' \
	> "$xdg/data/mtrain/songs/selftest2/piece.ini"
# Sight-reading (D295): a short round of three-note chords on the grand staff with key signatures.
mkdir -p "$xdg/config/mtrain"
sight_ini='[sight]\nclef = grand\nlowest = C2\nhighest = C6\naccidentals = keys\nchord = 3\nspan = 12\nlength = 10\n'
printf "$sight_ini" > "$xdg/config/mtrain/settings.ini"
# Made-up rounds with that setup, for the setup's tiles and its speed and accuracy chart (D321).
{
	echo "time,clef,lo,hi,accidentals,chord,span,length,fifths,avg_ms,median_ms,first_try,total_s,notes"
	for i in 1 2 3 4 5 6 7 8; do
		echo "$((now - (9 - i) * 86400)),grand,36,84,keys,3,12,10,0,$((2600 - i * 180 + (i % 3) * 150)).0,$((2400 - i * 170)).0,$((4 + i * 7 / 10 - (i % 4 == 2))),$((30 - i)).0,10"
	done
} > "$xdg/data/mtrain/sight.csv"
fail=0
for screen in menu songs midi audio settings bindings sight; do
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
# The engraved sheet music (milestone 2) of the computed-notation fixture.
log=build/shots/sheet.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest sheet --sheet test/data/engrave/computed.musicxml --frames 60 \
   --screenshot build/shots/sheet.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    sheet"
else
	echo "FAIL  sheet (see $log)"
	fail=1
fi
# The rest of the notation (milestone 2 step 3): grace notes, ornaments, slurs, dynamics, pedal, ...
log=build/shots/notation.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest sheet --sheet test/data/engrave/notation.musicxml --frames 60 \
   --screenshot build/shots/notation.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    notation"
else
	echo "FAIL  notation (see $log)"
	fail=1
fi
# The play screen (milestone 2 step 2), Wait mode on the features fixture.
log=build/shots/play.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play test/data/features.musicxml --play-start wait \
   --frames 60 --screenshot build/shots/play.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    play"
else
	echo "FAIL  play (see $log)"
	fail=1
fi
# The colour picker (D188) over the settings.
log=build/shots/picker.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest settings --pick-color accent --frames 30 \
   --screenshot build/shots/picker.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    picker"
else
	echo "FAIL  picker (see $log)"
	fail=1
fi
# Symbol info (D178): the panel for a symbol that starts under it (the view glides aside, D183).
log=build/shots/play-info.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play test/data/engrave/notation.musicxml \
   --play-info pedal_release --frames 90 --screenshot build/shots/play-info.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    play-info"
else
	echo "FAIL  play-info (see $log)"
	fail=1
fi
# A segment run (D242, D246): only bars 2-3, the first one starting like a new line (clefs, key, time).
log=build/shots/play-segment.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play "$xdg/data/mtrain/songs/selftest/notation.musicxml" \
   --play-start wait --frames 60 --screenshot build/shots/play-segment.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    play-segment"
else
	echo "FAIL  play-segment (see $log)"
	fail=1
fi
# A scored run (M3 step 1): the right hand on Play, pressed by --play-bot: tinted notes, labels, the hit-error bar,
# combo and accuracy (D219).
log=build/shots/play-judged.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play test/data/features.musicxml --play-start play \
   --play-bot --frames 900 --screenshot build/shots/play-judged.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    play-judged"
else
	echo "FAIL  play-judged (see $log)"
	fail=1
fi
# The results screen (D79, M3 step 2) after that short run, pressed by --play-bot.
log=build/shots/play-results.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play "$xdg/data/mtrain/songs/selftest2/features.musicxml" \
   --play-start play --play-bot --frames 1400 --screenshot build/shots/play-results.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    play-results"
else
	echo "FAIL  play-results (see $log)"
	fail=1
fi
# The history screen (D218): the made-up runs, the bars of the setup picked, accuracy and tempo charts, the list.
log=build/shots/history.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play "$xdg/data/mtrain/songs/selftest/notation.musicxml" \
   --history --frames 60 --screenshot build/shots/history.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    history"
else
	echo "FAIL  history (see $log)"
	fail=1
fi
# The calibration wizard (D72, M3 step 4): its first page.
log=build/shots/calibrate.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest settings --calibrate --frames 30 \
   --screenshot build/shots/calibrate.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    calibrate"
else
	echo "FAIL  calibrate (see $log)"
	fail=1
fi
# Sight-reading (D303, D304): a round under way, played by the bot, and its results.
for shot in sight-run sight-results; do
	log="build/shots/$shot.log"
	frames=150
	[[ $shot == sight-results ]] && frames=2500
	if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
	   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest sight --sight-start --sight-bot --frames "$frames" \
	   --screenshot "build/shots/$shot.png" >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
		echo "ok    $shot"
	else
		echo "FAIL  $shot (see $log)"
		fail=1
	fi
done
# Hidden notes (D397): the look at the whole row (D398), then the next two notes vanished and a wrong key.
for shot in sight-look sight-hidden; do
	log="build/shots/$shot.log"
	frames=60
	[[ $shot == sight-hidden ]] && frames=560 # (about 140 a second: past the 3 s look)
	# Fresh folders each time: the first start moves [sight] into the profile (D310).
	rm -rf "$xdg/config-hidden" "$xdg/data-hidden"
	mkdir -p "$xdg/config-hidden/mtrain"
	printf '[sight]\nclef = treble\nlowest = C4\nhighest = C6\naccidentals = written\nchord = 1\nlength = 10\nhidden = 2\n' \
		> "$xdg/config-hidden/mtrain/settings.ini"
	if XDG_CONFIG_HOME="$PWD/$xdg/config-hidden" XDG_DATA_HOME="$PWD/$xdg/data-hidden" XDG_CACHE_HOME="$PWD/$xdg/cache" \
	   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest sight --sight-start --sight-bot --frames "$frames" \
	   --screenshot "build/shots/$shot.png" >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
		echo "ok    $shot"
	else
		echo "FAIL  $shot (see $log)"
		fail=1
	fi
done
# The run's bar opened with Enter (D212, D229): it stays open with the keyboard focus on its first control.
log=build/shots/play-bar.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest play --play test/data/features.musicxml --play-start listen \
   --play-bar --frames 60 --screenshot build/shots/play-bar.png >"$log" 2>&1 && ! grep -q '^layout:' "$log"; then
	echo "ok    play-bar"
else
	echo "FAIL  play-bar (see $log)"
	fail=1
fi
# The file browser (D87), opened on test/data so the preview shows the MusicXML fixture.
log=build/shots/browser.log
if XDG_CONFIG_HOME="$PWD/$xdg/config" XDG_DATA_HOME="$PWD/$xdg/data" XDG_CACHE_HOME="$PWD/$xdg/cache" \
   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" --selftest songs --browse test/data --frames 60 \
   --screenshot build/shots/browser.png >"$log" 2>&1; then
	echo "ok    browser"
else
	echo "FAIL  browser (see $log)"
	fail=1
fi

# The same screens in German (D281): longer words must still fit their panels (the file browser isn't checked for
# that in either language yet).
# The language is the profile's (D310): the German runs get a copy of the data with it set there.
mkdir -p "$xdg/config-de/mtrain"
printf '[interface]\nlanguage = de\n'"$sight_ini" > "$xdg/config-de/mtrain/settings.ini"
rm -rf "$xdg/data-de"
cp -r "$xdg/data" "$xdg/data-de"
sed -i 's/^language = .*/language = de/' "$xdg/data-de/mtrain/profiles/1/profile.ini"
for shot in menu songs settings bindings midi audio history play-results play-info calibrate browser sight sight-results profile-menu; do
	log="build/shots/de-$shot.log"
	case $shot in
		history) args=(--play "$xdg/data/mtrain/songs/selftest/notation.musicxml" --history) ;;
		play-results) args=(--selftest play --play "$xdg/data/mtrain/songs/selftest2/features.musicxml" --play-start play --play-bot) ;;
		play-info) args=(--selftest play --play test/data/engrave/notation.musicxml --play-info pedal_release) ;;
		calibrate) args=(--calibrate) ;;
		browser) args=(--browse test/data) ;;
		sight-results) args=(--selftest sight --sight-start --sight-bot) ;;
		profile-menu) args=(--profile-menu) ;;
		*) args=(--selftest "$shot") ;;
	esac
	frames=60
	[[ $shot == play-results ]] && frames=1400
	[[ $shot == sight-results ]] && frames=2500
	if XDG_CONFIG_HOME="$PWD/$xdg/config-de" XDG_DATA_HOME="$PWD/$xdg/data-de" XDG_CACHE_HOME="$PWD/$xdg/cache" \
	   xvfb-run -a -s "-screen 0 1280x720x24" "$bin" "${args[@]}" --null-audio --frames "$frames" \
	   --screenshot "build/shots/de-$shot.png" >"$log" 2>&1 && { [[ $shot == browser ]] || ! grep -q '^layout:' "$log"; }; then
		echo "ok    de-$shot"
	else
		echo "FAIL  de-$shot (see $log)"
		fail=1
	fi
done
exit $fail

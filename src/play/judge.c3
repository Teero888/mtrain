// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Judging a run in tempo (milestone 3 step 1): the hands on Play (D208) are judged note by note (D11, D27) at the
 notes' written positions (D253), with one fixed set of windows (D211): Perfect ±35 ms, Great ±70, Good ±120, Meh
 up to ±180 (D250), Miss beyond. Accuracy per note follows D51/D63 (100 % within ±15 ms, falling to 0 % at ±180 ms);
 a Miss and a wrong note score 0 % and break the combo (D52), Meh keeps it. Every press that hits nothing is a
 wrong note (D251), except presses of a trill's or tremolo's notes while it lasts. The notes of ornaments (grace
 notes, turns, mordents, rolled chords) only have to be played near their beat; their timing isn't judged and they
 never break the combo (D71).

 Times: a press at audio-clock time t (less the player's offset, D19) is at song second
 anchor_pos + (t - offset - anchor_now) * tempo; errors are in real seconds (song seconds / tempo), + = late.
*>
module mtrain::play;
import mtrain::score;
import std::collections::list, std::math, std::sort;

<* D52/D250: what a judged note shows. *>
enum Judgement : char (String key)
{
	NONE { "" },          // not decided yet
	PERFECT { "perfect" },
	GREAT { "great" },
	GOOD { "good" },
	MEH { "meh" },
	MISS { "miss" },
}

const double WIN_PERFECT = 0.035;  // D211, seconds either side
const double WIN_GREAT = 0.070;
const double WIN_GOOD = 0.120;
const double WIN_MEH = 0.180;      // D250; beyond: Miss
const double ACC_PLATEAU = 0.015;  // D51/D63: full accuracy within this
const double LENIENT_BEFORE = 0.35; // D71: an ornament's note counts from this long before its beat ...
const double LENIENT_AFTER = 0.6;   // ... to this long after it
const double ZONE_SLACK = 0.1;      // a trill's or tremolo's notes also count this long before and after it
const double ERR_KEEP = 4;          // seconds the hit-error bar shows a hit

fn Judgement judgement_of(double err)
{
	double a = math::abs(err);
	if (a <= WIN_PERFECT) return PERFECT;
	if (a <= WIN_GREAT) return GREAT;
	if (a <= WIN_GOOD) return GOOD;
	if (a <= WIN_MEH) return MEH;
	return MISS;
}

<* D51: 100 % within the plateau, falling linearly to 0 % at the Miss boundary. *>
fn double accuracy_of(double err)
{
	double a = math::abs(err);
	if (a <= ACC_PLATEAU) return 1;
	return math::max(0.0, 1 - (a - ACC_PLATEAU) / (WIN_MEH - ACC_PLATEAU));
}

<* A written note to play in tempo, at its written position (D253). *>
struct Target
{
	double sec;     // song seconds
	long tick;      // play tick
	char midi;
	Hand hand;
	int note;       // index into Score.notes (for the sheet)
	bool lenient;   // D71: an ornament's note
}

<* D71: while a trill or tremolo lasts, presses of its notes belong to it. *>
struct Zone
{
	double from;    // song seconds
	double to;
	char a;
	char b;
	Hand hand;
}

<* How a target was decided. *>
struct Hit
{
	Judgement j;
	double err;     // real seconds, + = late (0 for an ornament's note)
	double at;      // audio-clock time it was decided
}

<* A timing error, for the hit-error bar (D219). *>
struct ErrMark
{
	double err;
	double at;
	Judgement j;
}

<* The run's score so far (D51, D52). *>
struct Tally
{
	int[Judgement::len] counts; // timed notes, by judgement
	int wrong;                  // D251: presses that hit nothing
	int ornaments_hit;          // D71
	int ornaments_missed;
	int combo;
	int max_combo;
	double acc_sum;
	int acc_n;
}

<* Accuracy so far (1 before anything is judged). *>
fn double Tally.accuracy(&self) => self.acc_n ? self.acc_sum / self.acc_n : 1.0;

fn void Tally.add(&self, double acc, bool keeps_combo, bool counts_combo = true)
{
	self.acc_sum += acc;
	self.acc_n++;
	if (!keeps_combo)
	{
		self.combo = 0;
		return;
	}
	if (!counts_combo) return;
	self.combo++;
	self.max_combo = math::max(self.max_combo, self.combo);
}

// ---------------------------------------------------------------------------------------------
// Timeline: the targets and zones

<* Index of the first target at or after song second sec. *>
fn sz Timeline.target_at(&self, double sec)
{
	sz lo = 0;
	sz hi = self.targets.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (self.targets[mid].sec < sec)
		{
			lo = mid + 1;
		}
		else
		{
			hi = mid;
		}
	}
	return lo;
}

<*
 The targets from the Wait-mode steps (D28, D162): every key of every step, at the step's written position; grace
 notes, the steps of turns and mordents and rolled chords are an ornament's notes (D71).
*>
fn void Timeline.build_targets(&self, Score* s)
{
	foreach (&c : self.chords)
	{
		for (int k = c.first; k < c.first + c.count; k++)
		{
			ChordKey* key = &self.keys[k];
			bool grace = key.note >= 0 && key.note < (int)s.notes.len() && s.notes[key.note].grace;
			self.targets.push({ c.sec, c.tick, key.midi, key.hand, key.note, c.main >= 0 || grace || c.rolled });
		}
	}
	sort::quicksort(self.targets.array_view(), fn int(Target* a, Target* b) => a.sec < b.sec ? -1 : (a.sec > b.sec ? 1 : 0));
}

// ---------------------------------------------------------------------------------------------
// Session: judging

fn bool Session.playing(&self) => self.hands[0] == PLAY || self.hands[1] == PLAY;

<* D208: a run is scored when a hand is on Play and none waits (D252 keeps them apart). *>
fn bool Session.scored(&self) => self.playing() && !self.waiting();

<* A target this run judges: a Play hand's, on the player's keyboard (D196: the rest is played for you), in the run. *>
fn bool Session.judges(&self, Target* t)
{
	return self.hand(t.hand) == PLAY && self.playable(t.midi) && t.sec >= self.start_pos - 1e-6 && t.sec < self.end_sec() - 1e-6;
}

<* Song second of audio-clock time `now`, as the player meant it (less the offset). *>
fn double Session.song_at(&self, double now) => self.anchor_pos + (now - self.offset - self.anchor_now) * self.tempo;

<* A fresh tally, nothing decided. *>
fn void Session.judge_reset(&self)
{
	self.hits.clear();
	foreach (i : self.tl.targets) self.hits.push({});
	self.judge_from = self.tl.target_at(self.start_pos - 1e-6);
	self.tally = {};
	self.errs.clear();
	self.wrong_down[..] = false;
}

<* A press of key midi at audio-clock time now while scoring (D251). *>
fn void Session.judge_press(&self, char midi, double now)
{
	Timeline* tl = self.tl;
	double song = self.song_at(now);
	int best = -1;
	double best_err = 1e9;
	for (sz i = tl.target_at(song - LENIENT_AFTER * self.tempo - 1e-6); i < tl.targets.len(); i++)
	{
		Target* t = &tl.targets[i];
		if (t.sec > song + LENIENT_BEFORE * self.tempo) break;
		if (t.midi != midi || self.hits[i].j != NONE || !self.judges(t)) continue;
		double err = (song - t.sec) / self.tempo;
		if (t.lenient ? (err < -LENIENT_BEFORE || err > LENIENT_AFTER) : math::abs(err) > WIN_MEH) continue;
		// The nearest note; a timed one before an ornament's at the same distance.
		double d = math::abs(err) + (t.lenient ? 1e-4 : 0);
		if (d < best_err)
		{
			best_err = d;
			best = (int)i;
		}
	}
	if (best >= 0)
	{
		self.decide(best, (song - tl.targets[best].sec) / self.tempo, now);
		return;
	}
	// D71: part of a trill or tremolo.
	foreach (&z : tl.zones)
	{
		if (self.hand(z.hand) != PLAY || (z.a != midi && z.b != midi)) continue;
		if (song >= z.from - ZONE_SLACK * self.tempo && song <= z.to + ZONE_SLACK * self.tempo) return;
	}
	// D251: a wrong note: 0 %, the combo breaks, a red ghost on the sheet (D131).
	self.wrongs.push({ self.tl.tick_at(math::max(song, 0.0)), midi, now });
	self.tally.wrong++;
	self.tally.add(0, false);
	self.wrong_down[midi] = true;
	self.add_ghost(midi, now);
}

<* Target i hit with error err (real seconds). *>
fn void Session.decide(&self, int i, double err, double now)
{
	Target* t = &self.tl.targets[i];
	if (t.lenient)
	{
		self.hits[i] = { PERFECT, 0, now };
		self.tally.ornaments_hit++;
		self.tally.add(1, true, false);
		return;
	}
	Judgement j = judgement_of(err);
	self.hits[i] = { j, err, now };
	self.tally.counts[j.ordinal]++;
	self.tally.add(accuracy_of(err), true);
	self.errs.push({ err, now, j });
}

<* Target i passed without being played. *>
fn void Session.miss(&self, sz i, double now)
{
	Target* t = &self.tl.targets[i];
	self.hits[i] = { MISS, 0, now };
	if (t.lenient)
	{
		self.tally.ornaments_missed++;
		self.tally.add(0, true, false); // D71: never breaks the combo
		return;
	}
	self.tally.counts[Judgement.MISS.ordinal]++;
	self.tally.add(0, false);
}

<* Targets whose window has passed are missed; all = the run ended. Old marks leave the hit-error bar. *>
fn void Session.judge_misses(&self, double now, bool all = false)
{
	Timeline* tl = self.tl;
	double song = self.song_at(now);
	sz i = self.judge_from;
	sz keep = 0;      // the first ornament's note still in its (longer) window ...
	bool kept = false; // ... if any
	for (; i < tl.targets.len(); i++)
	{
		Target* t = &tl.targets[i];
		if (!all && t.sec > song - WIN_MEH * self.tempo) break;
		if (self.hits[i].j != NONE || !self.judges(t)) continue;
		if (all || !t.lenient || (song - t.sec) / self.tempo > LENIENT_AFTER)
		{
			self.miss(i, now);
		}
		else if (!kept)
		{
			keep = i;
			kept = true;
		}
	}
	self.judge_from = kept ? keep : i;
	while (self.errs.len() && now - self.errs[0].at > ERR_KEEP) self.errs.remove_at(0);
}

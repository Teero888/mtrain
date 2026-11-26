// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 A finished run summed up for the results screen (D79, milestone 3 step 2) and, later, the run history.

 A timed run (a hand on Play, D208): the grade from its accuracy (D51), the judgement counts, wrong notes, max combo,
 the timing errors as a histogram and their average. A Wait run (D232, D257): the share of chords played right on
 the first try gives the grade, with the wrong notes and the time taken. Both: the accuracy of every bar of the run
 (D256) and its weak spots, the three worst stretches of bars below 90 % (D254).
*>
module mtrain::play;
import std::collections::list, std::math, std::sort;

<* D51: grades by accuracy. *>
enum Grade : char (String key)
{
	SS { "ss" },
	S { "s" },
	A { "a" },
	B { "b" },
	C { "c" },
	D { "d" },
}

fn Grade grade_of(double acc)
{
	if (acc >= 1 - 1e-9) return SS;
	if (acc >= 0.95) return S;
	if (acc >= 0.90) return A;
	if (acc >= 0.80) return B;
	if (acc >= 0.70) return C;
	return D;
}

const int HIST_BINS = 36;       // the timing histogram: 10 ms bins over ±180 ms
const double WEAK_BELOW = 0.90; // D254: a weak bar
const int WEAK_MAX = 3;

<* One bar of the run. *>
struct BarScore
{
	double acc_sum;
	int n;          // judged notes (Wait: chords) and wrong presses
	int misses;     // Wait: chords not right on the first try
	int wrong;
}

fn double BarScore.accuracy(&self) => self.n ? self.acc_sum / self.n : 1.0;

<* D254: neighbouring weak bars (playing order). *>
struct Stretch
{
	int from;
	int to;
	double accuracy;
	int misses;
	int wrong;
}

<* D257: a chord of a Wait run, completed. *>
struct ChordTry
{
	long tick;
	bool first;     // right on the first try: no wrong key while it was the one to play
}

<* A wrong press (D251), where it was. *>
struct WrongAt
{
	long tick;
	char midi;
	double at;
}

struct RunResult
{
	bool timed;           // a Play run; else a Wait run
	double accuracy;      // timed: D51; Wait: chords right on the first try
	Grade grade;
	int[Judgement::len] counts;
	int wrong;
	int max_combo;
	int ornaments_hit;
	int ornaments_missed;
	int chords;           // Wait
	int first_try;
	double seconds;       // time taken (not paused; Wait: without the stand at the first chord, D272)
	double tempo;         // 1 = 100 %
	double mean_err;      // timed: the average timing error (real seconds, + = late)
	int timed_hits;       // the hits the histogram and the average are made of
	int[HIST_BINS] hist;
	int first_bar;        // the run's first bar (playing order); bars[k] is bar first_bar + k
	List{BarScore} bars;
	Stretch[WEAK_MAX] weak; // worst first
	int weak_n;
}

fn void RunResult.free(&self) => self.bars.free();

<* Sums up the run ses just finished (or was played to here). *>
fn void RunResult.from_session(&self, Session* ses)
{
	self.free();
	*self = {};
	self.bars.init(mem);
	Timeline* tl = ses.tl;
	self.timed = ses.scored();
	self.seconds = ses.waiting() ? ses.wait_seconds() : ses.run_seconds;
	self.tempo = ses.tempo;
	self.wrong = (int)ses.wrongs.len();
	if (tl.bars.len() == 0) return;
	int a = (int)tl.bar_at(tl.tick_at(ses.start_pos));
	// The bar before the run's end (which is the next bar's first tick).
	int b = math::max((int)tl.bar_at(math::max(tl.tick_at(ses.end_sec()) - 1, 0L)), a);
	self.first_bar = a;
	for (int k = a; k <= b; k++) self.bars.push({});
	double err_sum = 0;
	if (self.timed)
	{
		Tally* y = &ses.tally;
		self.counts = y.counts;
		self.max_combo = y.max_combo;
		self.ornaments_hit = y.ornaments_hit;
		self.ornaments_missed = y.ornaments_missed;
		self.accuracy = y.accuracy();
		foreach (i, &t : tl.targets)
		{
			if (i >= ses.hits.len()) break;
			Hit* h = &ses.hits[i];
			if (h.j == NONE || !ses.judges(t)) continue;
			BarScore* bs = self.bar_of(tl, t.tick);
			bool miss = h.j == MISS;
			double acc = miss ? 0 : (t.lenient ? 1 : accuracy_of(h.err));
			if (bs)
			{
				bs.acc_sum += acc;
				bs.n++;
				if (miss) bs.misses++;
			}
			if (miss || t.lenient) continue;
			err_sum += h.err;
			self.timed_hits++;
			int bin = (int)math::floor((h.err + WIN_MEH) / (2 * WIN_MEH) * HIST_BINS + 1e-9); // an error on a bin edge goes up
			self.hist[math::clamp(bin, 0, HIST_BINS - 1)]++;
		}
	}
	else
	{
		self.chords = (int)ses.tries.len();
		foreach (&c : ses.tries)
		{
			if (c.first) self.first_try++;
			BarScore* bs = self.bar_of(tl, c.tick);
			if (!bs) continue;
			bs.acc_sum += c.first ? 1 : 0;
			bs.n++;
			if (!c.first) bs.misses++;
		}
		self.accuracy = self.chords ? (double)self.first_try / self.chords : 1;
	}
	foreach (&w : ses.wrongs)
	{
		BarScore* bs = self.bar_of(tl, w.tick);
		if (!bs) continue;
		bs.wrong++;
		if (!self.timed) continue; // Wait: the chord's first try already counts it
		bs.n++;
	}
	self.mean_err = self.timed_hits ? err_sum / self.timed_hits : 0;
	self.grade = grade_of(self.accuracy);
	self.find_weak();
}

<* The run's bar at play tick `tick`, or null outside the run. *>
fn BarScore* RunResult.bar_of(&self, Timeline* tl, long tick)
{
	int k = (int)tl.bar_at(tick) - self.first_bar;
	if (k < 0 || k >= (int)self.bars.len()) return null;
	return &self.bars[k];
}

<* D254: bars below 90 %, neighbours merged; the WEAK_MAX worst stretches. *>
fn void RunResult.find_weak(&self)
{
	List{Stretch} all;
	all.init(tmem);
	bool open = false;
	double sum = 0;
	int n = 0;
	foreach (k, &bs : self.bars)
	{
		bool weak = bs.n > 0 && bs.accuracy() < WEAK_BELOW;
		if (!weak)
		{
			open = false;
			continue;
		}
		int bar = self.first_bar + (int)k;
		if (!open)
		{
			all.push({ bar, bar, 0, 0, 0 });
			open = true;
			sum = 0;
			n = 0;
		}
		Stretch* st = &all[^1];
		st.to = bar;
		sum += bs.acc_sum;
		n += bs.n;
		st.accuracy = n ? sum / n : 1;
		st.misses += bs.misses;
		st.wrong += bs.wrong;
	}
	sort::quicksort(all.array_view(), fn int(Stretch* x, Stretch* y) => x.accuracy < y.accuracy ? -1 : (x.accuracy > y.accuracy ? 1 : 0));
	self.weak_n = (int)math::min(all.len(), (sz)WEAK_MAX);
	for (int i = 0; i < self.weak_n; i++) self.weak[i] = all[i];
}

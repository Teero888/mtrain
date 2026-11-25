// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Converter, last step: the chords of a voice become written notes and rests. Measures are filled (voice 1
 everywhere, voice 2 only in measures where it plays); durations become note values with ties, split at
 barlines and, where needed, at beats: a value shorter than a beat stays inside its beat and starts on a
 multiple of its own length (a note also halfway, for 16th-8th-16th); notes of whole beats may start on any beat; other longer values (and all
 longer rests) start on a multiple of their undotted length (none in compound meters). Where a voice uses a beat's triplet grid, the smallest part of the beat holding those notes becomes a
 tuplet (see tuplet_spans).
*>
module mtrain::convert;
import mtrain::score;
import std::collections::list, std::math;

struct Val
{
	long ticks;
	NoteType type;
	char dots;
}

<* A chord (notes ix[g0..g1)) or, with g0 < 0, a rest. *>
struct Event
{
	long a;
	long b;
	int g0;
	int g1;
}

<* Note values from the longest, with single dots. *>
fn int note_values(int ppq, Val[16]* out)
{
	long q = ppq;
	Val[15] v = {
		{ q * 6, WHOLE, 1 }, { q * 4, WHOLE, 0 }, { q * 3, HALF, 1 }, { q * 2, HALF, 0 },
		{ q * 3 / 2, QUARTER, 1 }, { q, QUARTER, 0 }, { q * 3 / 4, EIGHTH, 1 }, { q / 2, EIGHTH, 0 },
		{ q * 3 / 8, N16TH, 1 }, { q / 4, N16TH, 0 }, { q * 3 / 16, N32ND, 1 }, { q / 8, N32ND, 0 },
		{ q * 3 / 32, N64TH, 1 }, { q / 16, N64TH, 0 }, { q / 32, N128TH, 0 },
	};
	foreach (i, x : v) (*out)[i] = x;
	return 15;
}

<* Whether value v may start at pos (ticks from the measure start). *>
fn bool aligned(Val v, long pos, long beat, bool compound, bool rest)
{
	long base = v.dots ? v.ticks * 2 / 3 : v.ticks;
	// Inside a beat: a note may start halfway into its own value (16th-8th-16th), a rest only on it.
	if (v.ticks < beat) return pos % (rest ? base : base / 2) == 0 && pos % beat + v.ticks <= beat;
	// Notes of whole beats may start on any beat (a half on beat 2 of 3/4); rests show the beats.
	if (!rest && v.ticks % beat == 0 && pos % beat == 0) return true;
	if (compound) return false;
	return pos % base == 0;
}

fn void Conv.notate(&self, char st, char v, List{Note}* notes, List{Rest}* rests)
{
	Score* s = self.s;
	int[] ix = self.sorted(st, v);
	defer free(ix);
	if (ix.len == 0 && v != 1) return;
	Src* src = self.src.array_view().ptr;
	List{Event} chords;
	chords.init(mem);
	defer chords.free();
	sz g0 = 0;
	while (g0 < ix.len)
	{
		sz g1 = g0;
		while (g1 < ix.len && src[ix[g1]].on == src[ix[g0]].on) g1++;
		chords.push({ src[ix[g0]].on, src[ix[g0]].wend, (int)g0, (int)g1 });
		g0 = g1;
	}
	Val[16] vals;
	int nv = note_values(s.ppq, &vals);
	List{Event} ev;
	ev.init(mem);
	defer ev.free();
	sz ci = 0;
	foreach (&m : s.measures)
	{
		long ms = m.tick;
		long me = m.tick + m.length;
		ev.clear();
		while (ci < chords.len() && chords[ci].b <= ms) ci++;
		long t = ms;
		bool has_notes = false;
		for (sz k = ci; k < chords.len() && chords[k].a < me; k++)
		{
			long a = math::max(chords[k].a, ms);
			long b = math::min(chords[k].b, me);
			if (b <= a) continue;
			if (a > t) ev.push({ t, a, -1, -1 });
			ev.push({ a, b, chords[k].g0, chords[k].g1 });
			has_notes = true;
			t = b;
		}
		if (!has_notes)
		{
			if (v == 1) rests.push({ .tick = ms, .duration = m.length, .staff = st, .voice = v, .type = WHOLE, .whole_measure = true });
			continue;
		}
		if (t < me) ev.push({ t, me, -1, -1 });
		self.measure_events(st, v, m, ev.array_view(), ix, &vals, nv, notes, rests);
	}
}

<* A tuplet over [start, start + len): `number` notes in the time of `normal` (3:2, 6:4, 5:4, 7:4, ...). *>
struct Span
{
	long start;
	long len;
	int number;   // as shown
	int actual;   // number of units the span is divided into
	int normal;   // the written (binary) units it would hold
}

<* The odd factor of a grid: 3 for triplet grids, 5 / 7 for quintuplets / septuplets, 1 for duple grids. *>
fn int odd_part(int g)
{
	while (g % 2 == 0) g /= 2;
	return g;
}

<*
 Tuplets of a voice in one measure. In a beat with a triplet (quintuplet, septuplet) grid, the off-duple
 boundaries of the voice's notes and rests need a tuplet; it covers the smallest half (quarter, ...) of the
 beat that holds all of them and still divides into whole tuplet units, else the whole beat.
*>
fn void Conv.tuplet_spans(&self, char st, Event[] ev, sz b0, sz b1, List{Span}* out)
{
	for (sz b = b0; b < b1; b++)
	{
		Beat* bt = &self.beats[b];
		if (bt.span_n[st - 1] > 0)
		{
			// A tuplet over several beats (once, at its first beat): when the voice uses its steps.
			if (bt.start != bt.span_start[st - 1]) continue;
			long sx = bt.span_start[st - 1];
			long sl = bt.span_len[st - 1];
			int n = bt.span_n[st - 1];
			int normal = 1;
			while (normal * 2 <= n) normal *= 2;
			bool used = false;
			foreach (&e : ev)
			{
				foreach (p : (long[2]){ e.a, e.b })
				{
					if (p > sx && p < sx + sl && ((p - sx) * normal) % sl != 0) used = true;
				}
			}
			if (used) out.push({ sx, sl, n, n, normal });
			continue;
		}
		int g = bt.grid[st - 1];
		int t = odd_part(g);
		if (bt.compound || t == 1) continue;
		long u = bt.len / g;
		long lo = bt.start + bt.len;
		long hi = bt.start;
		foreach (&e : ev)
		{
			foreach (p : (long[2]){ e.a, e.b })
			{
				if (p <= bt.start || p >= bt.start + bt.len || ((p - bt.start) / u) % t == 0) continue;
				lo = math::min(lo, p);
				hi = math::max(hi, p);
			}
		}
		if (hi < lo) continue;
		long x = bt.start;
		long len = bt.len;
		while (len % 2 == 0 && (len / 2) % (t * u) == 0)
		{
			long half = len / 2;
			if (hi < x + half)
			{
				len = half;
			}
			else if (lo > x + half)
			{
				x += half;
				len = half;
			}
			else
			{
				break;
			}
		}
		// The number: how many of the coarsest units that every boundary inside falls on.
		long gu = len;
		foreach (&e : ev)
		{
			foreach (p : (long[2]){ e.a, e.b })
			{
				if (p > x && p < x + len) gu = gcd(gu, p - x);
			}
		}
		int n = (int)(len / gu);
		int normal = 1;
		while (normal * 2 <= n) normal *= 2;
		// Triplet grids finer than sextuplets are shown as 6 (same 3:2 ratio).
		out.push({ x, len, t == 3 && n > 6 ? 6 : n, n, normal });
	}
}

<* Writes the events of one measure (they cover it without gaps). *>
fn void Conv.measure_events(&self, char st, char v, Measure* m, Event[] ev, int[] ix, Val[16]* vals, int nv,
                            List{Note}* notes, List{Rest}* rests)
{
	long ms = m.tick;
	long me = m.tick + m.length;
	sz b0 = self.beat_at(ms);
	sz b1 = b0;
	while (b1 < self.beats.len() && self.beats[b1].start < me) b1++;
	List{Span} spans;
	spans.init(mem);
	defer spans.free();
	self.tuplet_spans(st, ev, b0, b1, &spans);
	long beat = self.beats[b0].len;
	bool compound = self.beats[b0].compound;
	foreach (&e : ev)
	{
		long a = e.a;
		while (a < e.b)
		{
			Span* in = null;
			foreach (&sp : spans)
			{
				if (a >= sp.start && a < sp.start + sp.len) in = sp;
			}
			if (in)
			{
				long end = math::min(e.b, in.start + in.len);
				self.emit_tuplet(st, v, e, a, end, in, ix, vals, nv, notes, rests);
				a = end;
				continue;
			}
			// A duple stretch up to the event end or the next tuplet.
			long end = e.b;
			foreach (&sp : spans)
			{
				if (sp.start > a && sp.start < end) end = sp.start;
			}
			while (a < end)
			{
				long rem = end - a;
				Val pick;
				bool rest = e.g0 < 0;
				for (int i = 0; i < nv; i++)
				{
					// Rests show the beats: no dotted rests in simple meters.
					if (rest && !compound && (*vals)[i].dots) continue;
					if ((*vals)[i].ticks <= rem && aligned((*vals)[i], a - ms, beat, compound, rest))
					{
						pick = (*vals)[i];
						break;
					}
				}
				if (pick.ticks == 0)
				{
					for (int i = 0; i < nv; i++)
					{
						if ((*vals)[i].ticks <= rem)
						{
							pick = (*vals)[i];
							break;
						}
					}
				}
				if (pick.ticks == 0) break; // less than a 128th: not on any grid, cannot happen
				self.emit(st, v, e, a, pick.ticks, pick, 0, 0, false, false, ix, notes, rests);
				a += pick.ticks;
			}
			a = math::max(a, end);
		}
	}
}

<* A piece [a, end) inside tuplet sp: written values are actual/normal times the time they take. *>
fn void Conv.emit_tuplet(&self, char st, char v, Event* e, long a, long end, Span* sp, int[] ix, Val[16]* vals,
                         int nv, List{Note}* notes, List{Rest}* rests)
{
	long n = sp.actual;
	long m = sp.normal;
	while (a < end)
	{
		long written_rem = (end - a) * n / m;
		Val pick;
		for (int i = 0; i < nv; i++)
		{
			if ((*vals)[i].ticks <= written_rem && (*vals)[i].ticks * m % n == 0)
			{
				pick = (*vals)[i];
				break;
			}
		}
		if (pick.ticks == 0) break;
		long actual = pick.ticks * m / n;
		self.emit(st, v, e, a, actual, pick, sp.number, (int)m, a == sp.start, a + actual == sp.start + sp.len, ix,
		          notes, rests);
		a += actual;
	}
}

<* One written value at tick a lasting `actual` ticks: a rest, or a piece of every note of the chord. *>
fn void Conv.emit(&self, char st, char v, Event* e, long a, long actual, Val val, int tuplet, int tuplet_normal,
                  bool tup_start, bool tup_stop, int[] ix, List{Note}* notes, List{Rest}* rests)
{
	char normal = (char)tuplet_normal;
	if (e.g0 < 0)
	{
		rests.push({ .tick = a, .duration = actual, .staff = st, .voice = v, .type = val.type, .dots = val.dots,
		             .tuplet_actual = (char)tuplet, .tuplet_normal = normal, .tuplet_start = tup_start,
		             .tuplet_stop = tup_stop });
		return;
	}
	for (int q = e.g0; q < e.g1; q++)
	{
		Src* x = &self.src[ix[q]];
		bool head = a == x.on;
		notes.push({ .tick = a, .duration = actual, .midi = x.midi, .velocity = x.velocity, .staff = st, .voice = v,
		             .hand = x.hand, .step = x.step, .alter = x.alter, .octave = x.octave, .type = val.type,
		             .dots = val.dots, .tie_stop = !head, .tie_start = a + actual < x.wend,
		             .tuplet_actual = (char)tuplet, .tuplet_normal = normal, .tuplet_start = tup_start,
		             .tuplet_stop = tup_stop, .perf_tick = x.tick, .perf_duration = head ? x.dur : 0,
		             .articulations = head && x.staccato ? score::ART_STACCATO : 0 });
	}
}

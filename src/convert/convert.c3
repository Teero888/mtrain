// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 MIDI → sheet converter (D24, milestone 2 step 4). Turns the played notes of a MIDI import into written
 notation, in place:

 1. Rhythm (D133, D153): per staff and beat, onsets struck together are clustered, then the simplest grid that
    fits them within a tolerance without merging two of them is chosen (whole beat, 8ths, triplets, 16ths,
    sextuplets, 32nds; 64ths and finer tuplets only when nothing coarser keeps the notes apart). Onsets and
    ends snap to it.
 2. Voices (D134): a note still sounding well after the next onset on its staff is "held". Where held notes
    overlap other notes, the held ones form one voice and the moving ones the other (the higher one is voice
    1); elsewhere a staff has one voice.
 3. Lengths (D154): a note lasts until the next onset of its voice when the silence before it is small (at
    most a quarter beat and a quarter of the time from its onset to the next); otherwise it ends with the beat it was released in (or at the next onset). A note
    played for at most half of its written value gets a staccato mark.
 4. Spelling (D135, spell.c3), note values with ties, tuplets and rests (notate.c3), clefs (D152, clefs.c3).

 Every converted note keeps the file's own timing in perf_tick/perf_duration (D151).
*>
module mtrain::convert;
import mtrain::score;
import std::collections::list, std::math, std::sort;

<* All grids (down to 128ths, 64th-note sextuplets, quintuplets, septuplets, 9-tuplets over two beats) fall on whole ticks when a quarter is a multiple of this (MuseScore uses 10080 too). *>
const int TICK_GRAIN = 96 * 5 * 7 * 3;
const int[*] SIMPLE_GRIDS = { 1, 2, 3, 4, 6, 8, 12, 16, 24, 32 };
const int[*] COMPOUND_GRIDS = { 1, 3, 6, 12, 24 };
// Uneven groups (quintuplets, septuplets): only where no grid above fits (D153: finer tuplets when needed).
const int[*] IRREGULAR_GRIDS = { 5, 10, 20, 7, 14, 28 };
// Tuplets over two beats or a whole bar (9 sixteenths in the time of 8 across a 2/4 bar): only where a beat
// fits no grid of its own.
const int[*] SPAN_GRIDS = { 3, 5, 6, 7, 9, 10, 12, 14, 15, 18 };
const int TOL_DIV = 16;      // an onset may be off by a sixteenth of its beat ...
const int GRID_TOL_DIV = 5;  // ... and by at most a fifth of the grid step
const int CHORD_DIV = 24;    // onsets closer than a 24th of a quarter are struck together
const int LEGATO_GAP_DIV = 4; // D154: a silence of up to a quarter beat, and a quarter of the time to the next note, is "small"

struct Src
{
	long tick;     // played onset
	long dur;      // played length
	char midi;
	char velocity;
	char staff;
	Hand hand;
	int cluster;   // onset cluster (per staff)
	long on;       // snapped onset
	long off;      // end of the played note, moved with the onset (on + played length)
	long wend;     // written end
	char voice;
	bool held;
	bool staccato;
	char step;
	ichar alter;
	char octave;
	float cog;     // spelling: centre of gravity on the line of fifths when it was spelled
}

struct Beat
{
	long start;
	long len;
	bool compound;   // a dotted beat (6/8, 9/8, 12/8)
	int measure;
	int[2] grid;     // chosen subdivision per staff (1 = the whole beat)
	bool[2] loose;   // no grid fitted its notes (a fallback was used)
	// A tuplet over several beats this beat belongs to (per staff; span_n 0 = none).
	long[2] span_start;
	long[2] span_len;
	int[2] span_n;
}

struct Cluster
{
	long tick;     // first onset in the cluster
	long snapped;
}

struct Conv
{
	Score* s;
	List{Src} src;
	List{Beat} beats;
	long end;      // end of the last measure
	bool loose_last; // choose_grid fell back
	int beats_played; // beats with onsets ...
	int beats_loose;  // ... and those needing more than 16ths / sextuplets, or fitting no grid within the tolerance
}

<*
 Converts a freshly imported MIDI score (notes with hands, measures from the time signatures) into written
 notation. key_known: the file has key signatures; otherwise the key is detected (D135).
*>
fn void to_sheet(Score* s, bool key_known)
{
	if (s.notes.len() == 0 || s.measures.len() == 0) return;
	scale_ppq(s);
	Conv c = { .s = s };
	c.src.init(mem);
	c.beats.init(mem);
	defer
	{
		c.src.free();
		c.beats.free();
	}
	// A key struck again on the same staff within the chord window is the same note doubled (files that
	// play each hand on two tracks): one note, as long as the longer of them.
	long win = math::max((long)s.ppq / CHORD_DIV, 1L);
	int[128][2] last;
	foreach (&row : last) (*row)[..] = -1;
	foreach (&n : s.notes)
	{
		if (n.grace) continue;
		char st = (char)math::clamp((int)n.staff, 1, 2);
		long dur = math::max(n.duration, 1L);
		int prev = last[st - 1][n.midi];
		if (prev >= 0 && n.tick - c.src[prev].tick <= win)
		{
			Src* p = &c.src[prev];
			p.dur = math::max(p.dur, n.tick + dur - p.tick);
			continue;
		}
		last[st - 1][n.midi] = (int)c.src.len();
		c.src.push({ .tick = n.tick, .dur = dur, .midi = n.midi, .velocity = n.velocity, .staff = st, .hand = n.hand,
		             .voice = 1 });
	}
	c.build_beats();
	for (char st = 1; st <= 2; st++) c.quantize(st);
	s.loose_beats = c.beats_played ? (float)c.beats_loose / c.beats_played : 0;
	if (!key_known) detect_key(s, c.src.array_view());
	spell_all(&c);
	for (char st = 1; st <= 2; st++) c.voices(st);
	for (char st = 1; st <= 2; st++)
	{
		for (char v = 1; v <= 2; v++) c.written_ends(st, v);
	}
	List{Note} notes;
	notes.init(mem);
	List{Rest} rests;
	rests.init(mem);
	for (char st = 1; st <= 2; st++)
	{
		for (char v = 1; v <= 2; v++) c.notate(st, v, &notes, &rests);
	}
	s.notes.free();
	s.notes = notes;
	s.rests.free();
	s.rests = rests;
	s.has_accidentals = false;
	s.has_beams = false;
	s.has_stems = false;
	pedal_marks(s);
	s.sort();
	s.assign_measures();
	choose_clefs(s);
}

<*
 D167: pedal marks for the sheet from the recorded pedal (Listen keeps playing it as recorded, D151): each
 press and release snapped to the nearest converted onset within a 16th (else to the 16th grid); a lift shorter
 than a 16th becomes a change; presses shorter than a 16th are dropped. Drawn under the lowest staff.
*>
fn void pedal_marks(Score* s)
{
	s.pedal_marks.clear();
	if (s.pedals.len() == 0) return;
	long grid = math::max((long)s.ppq / 4, 1L);
	List{long} onsets;
	onsets.init(mem);
	defer onsets.free();
	foreach (&n : s.notes)
	{
		if (onsets.len() == 0 || onsets[^1] != n.tick) onsets.push(n.tick);
	}
	sort::quicksort(onsets.array_view());
	List{PedalEvent} ev;
	ev.init(mem);
	defer ev.free();
	foreach (&p : s.pedals) ev.push(*p);
	sort::quicksort(ev.array_view(), fn int(PedalEvent* a, PedalEvent* b) => a.tick < b.tick ? -1 : (a.tick > b.tick ? 1 : (a.down == b.down ? 0 : (a.down ? 1 : -1))));
	char staff = (char)math::max((int)s.staves, 1);
	bool down = false;
	long down_at = 0;
	long up_at = -1; // a release waiting to see whether the pedal goes down again at once
	foreach (&p : ev)
	{
		if (p.down == down) continue;
		down = p.down;
		long t = snap_to(onsets.array_view(), p.tick, grid);
		if (down)
		{
			if (up_at >= 0 && p.tick - up_at < grid)
			{
				// A quick lift: a change where it was lifted.
				s.pedal_marks.push({ .tick = snap_to(onsets.array_view(), up_at, grid), .staff = staff, .kind = CHANGE, .measure = -1 });
			}
			else
			{
				if (up_at >= 0) s.pedal_marks.push({ .tick = snap_to(onsets.array_view(), up_at, grid), .staff = staff, .kind = STOP, .measure = -1 });
				s.pedal_marks.push({ .tick = t, .staff = staff, .kind = START, .measure = -1 });
			}
			up_at = -1;
			down_at = p.tick;
		}
		else
		{
			if (p.tick - down_at < grid && s.pedal_marks.len() && s.pedal_marks[^1].kind == START)
			{
				s.pedal_marks.pop()!!; // too short to show
				continue;
			}
			up_at = p.tick;
		}
	}
	if (up_at >= 0) s.pedal_marks.push({ .tick = snap_to(onsets.array_view(), up_at, grid), .staff = staff, .kind = STOP, .measure = -1 });
	// Their measures (a release at a measure's start shows there).
	foreach (&pm : s.pedal_marks) pm.measure = math::max(s.measure_at(pm.tick), 0);
}

<* The nearest onset within grid, else the nearest grid line. *>
fn long snap_to(long[] onsets, long t, long grid)
{
	sz lo = 0;
	sz hi = onsets.len;
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (onsets[mid] < t) { lo = mid + 1; } else { hi = mid; }
	}
	long best = -1;
	long dist = grid;
	for (sz i = lo > 0 ? lo - 1 : 0; i < onsets.len && i <= lo; i++)
	{
		long d = math::abs(onsets[i] - t);
		if (d <= dist)
		{
			dist = d;
			best = onsets[i];
		}
	}
	if (best >= 0) return best;
	return (t + grid / 2) / grid * grid;
}

fn long gcd(long a, long b)
{
	while (b != 0)
	{
		long t = a % b;
		a = b;
		b = t;
	}
	return a;
}

<* Multiplies all ticks so that every grid the converter uses falls on whole ticks. *>
fn void scale_ppq(Score* s)
{
	long f = TICK_GRAIN / gcd((long)s.ppq, TICK_GRAIN);
	if (f == 1) return;
	s.ppq *= (int)f;
	foreach (&n : s.notes)
	{
		n.tick *= f;
		n.duration *= f;
		n.perf_tick *= f;
		n.perf_duration *= f;
	}
	foreach (&t : s.tempos) t.tick *= f;
	foreach (&p : s.pedals) p.tick *= f;
	foreach (&c : s.controls) c.tick *= f;
	foreach (&m : s.measures)
	{
		m.tick *= f;
		m.length *= f;
	}
	foreach (&r : s.rests)
	{
		r.tick *= f;
		r.duration *= f;
	}
	foreach (&cl : s.clefs) cl.tick *= f;
	// D365: the parts played along keep time with the rest.
	foreach (&bn : s.backing)
	{
		bn.tick *= f;
		bn.duration *= f;
	}
	foreach (&e : s.backing_events) e.tick *= f;
}

<* Beat length of a time signature: the denominator's note, or a dotted one in compound meters. *>
fn long beat_len(TimeSig t, int ppq, bool* compound)
{
	long unit = (long)ppq * 4 / math::max((long)t.beat_type, 1L);
	*compound = t.beat_type >= 8 && t.beats % 3 == 0 && t.beats > 3;
	return *compound ? unit * 3 : unit;
}

fn void Conv.build_beats(&self)
{
	Score* s = self.s;
	foreach (mi, &m : s.measures)
	{
		bool compound;
		long bl = beat_len(m.time, s.ppq, &compound);
		for (long p = 0; p < m.length; p += bl)
		{
			self.beats.push({ .start = m.tick + p, .len = math::min(bl, m.length - p), .compound = compound,
			                  .measure = (int)mi, .grid = { 1, 1 } });
		}
	}
	self.end = s.measures[^1].tick + s.measures[^1].length;
}

<* Index of the beat containing t (the last beat for t at or after the end). *>
fn sz Conv.beat_at(&self, long t)
{
	sz lo = 0;
	sz hi = self.beats.len();
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (self.beats[mid].start <= t)
		{
			lo = mid;
		}
		else
		{
			hi = mid;
		}
	}
	return lo;
}

<* End of the beat containing t (t itself on a beat start). *>
fn long Conv.beat_ceil(&self, long t)
{
	if (t >= self.end) return self.end;
	Beat* b = &self.beats[self.beat_at(t)];
	return t == b.start ? t : b.start + b.len;
}

<* Grid step at t for a staff. *>
fn long Conv.step_at(&self, long t, char st)
{
	Beat* b = &self.beats[self.beat_at(t)];
	if (b.span_n[st - 1] > 0) return b.span_len[st - 1] / b.span_n[st - 1];
	return b.len / b.grid[st - 1];
}

<* Nearest point of n equal steps over [start, start + len), clamped like snap(). *>
fn long snap_span(long start, long len, int n, long t, long end)
{
	long step = len / n;
	long k = math::clamp((long)math::round((double)(t - start) / (double)step), 0L, (long)n);
	long p = start + k * step;
	if (p >= end) p = start + math::max(k - 1, 0L) * step;
	return p;
}

<* Nearest point of grid g in beat b, never at or after `end` (unless it is the beat start). *>
fn long snap(Beat* b, int g, long t, long end)
{
	long step = b.len / g;
	long k = (long)math::round((double)(t - b.start) / (double)step);
	k = math::clamp(k, 0L, (long)g);
	long p = b.start + k * step;
	if (p >= end) p = b.start + math::max(k - 1, 0L) * step;
	return p;
}

<* How well grid g fits clusters: the largest snapping error, or -1 if two clusters would merge. *>
fn long Conv.grid_error(&self, Beat* b, int g, Cluster[] cs)
{
	long max_err = 0;
	long prev = -(1L << 62);
	foreach (&c : cs)
	{
		long p = snap(b, g, c.tick, self.end);
		if (p <= prev) return -1;
		max_err = math::max(max_err, math::abs(c.tick - p));
		prev = p;
	}
	return max_err;
}

<* Onset tolerance: a sixteenth of the beat, but never less than a 64th note (eighth-note beats in 3/8). *>
fn long Conv.tolerance(&self, Beat* b) => math::max(b.len / TOL_DIV, (long)self.s.ppq / 16);

<* Simplest grid that fits the clusters of a beat (D133, D153). *>
fn int Conv.choose_grid(&self, Beat* b, Cluster[] cs)
{
	int[] grids = b.compound ? (int[])&COMPOUND_GRIDS : (int[])&SIMPLE_GRIDS;
	long tol = self.tolerance(b);
	self.loose_last = false;
	int fallback = 0;
	int finest = 1;
	foreach (g : grids)
	{
		if (b.len % g != 0) continue;
		finest = g;
		long step = b.len / g;
		long err = self.grid_error(b, g, cs);
		if (err < 0) continue;
		if (err <= math::min(tol, step / GRID_TOL_DIV))
		{
			self.beats_played++;
			if (b.len / g < (long)self.s.ppq / 6) self.beats_loose++; // finer than sextuplet 16ths
			return g;
		}
		// Played loosely: the coarsest grid that keeps the notes apart and moves none by more than a quarter step.
		if (fallback == 0 && err * 4 <= step) fallback = g;
	}
	if (!b.compound)
	{
		foreach (g : IRREGULAR_GRIDS)
		{
			if (b.len % g != 0) continue;
			long err = self.grid_error(b, g, cs);
			if (err >= 0 && err <= math::min(tol, b.len / g / GRID_TOL_DIV))
			{
				self.beats_played++;
				self.beats_loose++;
				return g;
			}
		}
	}
	self.beats_played++;
	self.beats_loose++;
	self.loose_last = true;
	return fallback ? fallback : finest;
}

<* Rhythm of one staff: onset clusters, a grid per beat, snapped onsets and ends. *>
fn void Conv.quantize(&self, char st)
{
	List{Cluster} cl;
	cl.init(mem);
	defer cl.free();
	long win = math::max((long)self.s.ppq / CHORD_DIV, 1L);
	foreach (&x : self.src)
	{
		if (x.staff != st) continue;
		if (cl.len() == 0 || x.tick - cl[^1].tick > win) cl.push({ .tick = x.tick });
		x.cluster = (int)cl.len() - 1;
	}
	// Clusters per beat: those inside it (one played just before the next beat snaps forward onto it).
	sz nb = self.beats.len();
	int[] cl_from = mem::new_array(int, nb);
	int[] cl_to = mem::new_array(int, nb);
	defer
	{
		free(cl_from);
		free(cl_to);
	}
	sz b = 0;
	sz i = 0;
	while (i < cl.len())
	{
		while (b + 1 < nb && cl[i].tick >= self.beats[b].start + self.beats[b].len) b++;
		Beat* bt = &self.beats[b];
		long limit = b + 1 < nb ? bt.start + bt.len : (1L << 62);
		sz k = i;
		while (k < cl.len() && cl[k].tick < limit) k++;
		int g = self.choose_grid(bt, cl.array_view()[i:k - i]);
		bt.grid[st - 1] = g;
		bt.loose[st - 1] = self.loose_last;
		cl_from[b] = (int)i;
		cl_to[b] = (int)k;
		for (sz j = i; j < k; j++) cl[j].snapped = snap(bt, g, cl[j].tick, self.end);
		i = k;
	}
	// Tuplets over two beats or the whole bar where a beat fitted nothing (D153).
	for (sz q = 0; q < nb; q++)
	{
		Beat* bt = &self.beats[q];
		if (!bt.loose[st - 1] || bt.span_n[st - 1] > 0 || bt.compound) continue;
		sz first = q;
		while (first > 0 && self.beats[first - 1].measure == bt.measure) first--;
		sz last = q;
		while (last + 1 < nb && self.beats[last + 1].measure == bt.measure) last++;
		sz pair = first + ((q - first) & ~(sz)1);
		sz[2][2] spans = { { pair, math::min(pair + 1, last) }, { first, last } };
		foreach (sp : spans)
		{
			if (sp[1] == sp[0] && sp[0] != first) continue; // a single beat was tried already
			if (self.fit_span(st, sp[0], sp[1], cl.array_view(), cl_from, cl_to)) break;
		}
	}
	foreach (&x : self.src)
	{
		if (x.staff != st) continue;
		x.on = cl[x.cluster].snapped;
	}
	// The played length moves with the onset; written ends are put on the grid later (written_ends).
	foreach (&x : self.src)
	{
		if (x.staff != st) continue;
		x.off = math::min(x.on + x.dur, self.end);
	}
}

<* Tries n equal steps (SPAN_GRIDS) over beats b0..b1 for their clusters; on a fit, snaps them and marks the span. *>
fn bool Conv.fit_span(&self, char st, sz b0, sz b1, Cluster[] cl, int[] cl_from, int[] cl_to)
{
	long start = self.beats[b0].start;
	long len = self.beats[b1].start + self.beats[b1].len - start;
	int from = -1;
	int to = -1;
	for (sz b = b0; b <= b1; b++)
	{
		if (cl_to[b] <= cl_from[b]) continue;
		if (from < 0) from = cl_from[b];
		to = cl_to[b];
	}
	if (from < 0 || b1 == b0) return false;
	long tol = self.tolerance(&self.beats[b0]);
	foreach (n : SPAN_GRIDS)
	{
		if (len % n != 0) continue;
		long step = len / n;
		long prev = -(1L << 62);
		bool ok = true;
		for (int j = from; j < to && ok; j++)
		{
			long p = snap_span(start, len, n, cl[j].tick, self.end);
			if (p <= prev || math::abs(cl[j].tick - p) > math::min(tol, step / GRID_TOL_DIV)) ok = false;
			prev = p;
		}
		if (!ok) continue;
		for (int j = from; j < to; j++) cl[j].snapped = snap_span(start, len, n, cl[j].tick, self.end);
		for (sz b = b0; b <= b1; b++)
		{
			Beat* bt = &self.beats[b];
			bt.span_start[st - 1] = start;
			bt.span_len[st - 1] = len;
			bt.span_n[st - 1] = n;
			bt.loose[st - 1] = false;
		}
		return true;
	}
	return false;
}

<* Indices of the notes of a staff (and voice, 0 = any), sorted by snapped onset, then pitch. Caller frees. *>
fn int[] Conv.sorted(&self, char st, char voice)
{
	int n = 0;
	foreach (&x : self.src) if (x.staff == st && (voice == 0 || x.voice == voice)) n++;
	int[] ix = mem::new_array(int, n);
	int k = 0;
	foreach (i, &x : self.src) if (x.staff == st && (voice == 0 || x.voice == voice)) ix[k++] = (int)i;
	Src* src = self.src.array_view().ptr;
	// Insertion sort: the notes are already almost in order (sorted by played onset).
	for (int a = 1; a < n; a++)
	{
		int v = ix[a];
		int b = a;
		while (b > 0 && (src[ix[b - 1]].on > src[v].on || (src[ix[b - 1]].on == src[v].on && src[ix[b - 1]].midi > src[v].midi)))
		{
			ix[b] = ix[b - 1];
			b--;
		}
		ix[b] = v;
	}
	return ix;
}

<* D134: up to two voices per staff, separating held notes from the notes moving under or over them. *>
fn void Conv.voices(&self, char st)
{
	int[] ix = self.sorted(st, 0);
	defer free(ix);
	sz n = ix.len;
	Src* src = self.src.array_view().ptr;
	// Held: still sounding half a beat or more after the next onset on the staff.
	sz g0 = 0;
	while (g0 < n)
	{
		sz g1 = g0;
		while (g1 < n && src[ix[g1]].on == src[ix[g0]].on) g1++;
		long next = g1 < n ? src[ix[g1]].on : -1;
		for (sz k = g0; k < g1; k++)
		{
			Src* x = &src[ix[k]];
			x.voice = 1;
			x.held = next >= 0 && x.off - next >= self.beats[self.beat_at(next)].len / 2;
		}
		g0 = g1;
	}
	// Regions covered by held notes: held notes in one voice, the others in the other.
	sz k = 0;
	while (k < n)
	{
		if (!src[ix[k]].held)
		{
			k++;
			continue;
		}
		long rs = src[ix[k]].on;
		long re = src[ix[k]].off;
		sz first = k;
		while (first > 0 && src[ix[first - 1]].on == rs) first--;
		sz j = first;
		while (j < n && src[ix[j]].on < re)
		{
			if (src[ix[j]].held) re = math::max(re, src[ix[j]].off);
			j++;
		}
		double held_sum = 0;
		double move_sum = 0;
		int held_n = 0;
		int move_n = 0;
		for (sz q = first; q < j; q++)
		{
			Src* x = &src[ix[q]];
			if (x.held)
			{
				held_sum += x.midi;
				held_n++;
			}
			else
			{
				move_sum += x.midi;
				move_n++;
			}
		}
		if (move_n == 0)
		{
			// Only overlapping held notes (a broken chord held down): one voice, cut at the next onsets.
			for (sz q = first; q < j; q++) src[ix[q]].held = false;
		}
		else
		{
			bool held_above = held_sum / held_n > move_sum / move_n;
			for (sz q = first; q < j; q++)
			{
				Src* x = &src[ix[q]];
				x.voice = x.held == held_above ? 1 : 2;
			}
		}
		k = j;
	}
}

<* D154: written ends of one voice (to the next onset, or a shorter value with a staccato mark). *>
fn void Conv.written_ends(&self, char st, char v)
{
	int[] ix = self.sorted(st, v);
	defer free(ix);
	sz n = ix.len;
	Src* src = self.src.array_view().ptr;
	sz g0 = 0;
	while (g0 < n)
	{
		sz g1 = g0;
		while (g1 < n && src[ix[g1]].on == src[ix[g0]].on) g1++;
		long on = src[ix[g0]].on;
		long next = g1 < n ? src[ix[g1]].on : -1;
		long chord_end = on;
		bool all_staccato = true;
		for (sz q = g0; q < g1; q++)
		{
			Src* x = &src[ix[q]];
			long played = x.off - on;
			long we;
			long small_gap = next >= 0 ? math::min(self.beats[self.beat_at(x.off)].len, next - on) / LEGATO_GAP_DIV : 0;
			if (next >= 0 && next - x.off <= small_gap)
			{
				we = next; // legato (or overlapping, or a small gap): up to the next note
			}
			else
			{
				// To the end of the beat it was released in (a little late still counts as on the beat).
				long late = self.beats[self.beat_at(x.off)].len / TOL_DIV;
				we = math::max(self.beat_ceil(math::max(x.off - late, on + 1)), on + self.step_at(on, st));
				if (next >= 0) we = math::min(we, next);
			}
			chord_end = math::max(chord_end, we);
			if (played * 2 > we - on) all_staccato = false;
		}
		// One written length per chord: the longest, staccato only if every note was played short.
		for (sz q = g0; q < g1; q++)
		{
			Src* x = &src[ix[q]];
			x.wend = chord_end;
			x.staccato = all_staccato;
		}
		g0 = g1;
	}
}

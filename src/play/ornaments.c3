// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 How grace notes, ornaments and fermatas are played (D162-D164).

 Listen mode (D163): trills alternate with the note above, turns and mordents are quick notes, tremolos repeat,
 arpeggios roll from the bottom (or the top), slashed grace notes come just before the beat and unslashed ones
 (appoggiaturas) on the beat, taking time from their main note. Fermatas hold about twice as long: the time
 under them is stretched, so the sheet and the metronome wait too (D164).

 Wait mode (D162): grace notes, turns and mordents are steps played in order; trills and tremolos need their
 main note only; an arpeggiated chord may be rolled.
*>
module mtrain::play;
import mtrain::score;
import std::collections::list, std::math, std::sort;

const double FERMATA_HOLD = 2.0;    // D164: a fermata lasts about twice its value
const double ORN_STEP_MIN = 0.055;  // the notes of trills, turns and mordents: a 32nd at the tempo, within these
const double ORN_STEP_MAX = 0.11;
const double GRACE_LEN = 0.07;      // a slashed grace note before the beat (at most a 32nd)
const double ARPEGGIO_ROLL = 0.035; // between the notes of a rolled chord

// ---------------------------------------------------------------------------------------------
// Fermatas

<* Play-tick ranges under fermatas (notes and rests), merged. *>
fn void Timeline.fermata_ranges(&self, Score* s, List{long[2]}* out)
{
	foreach (&bar : self.bars)
	{
		Measure* m = &s.measures[bar.measure];
		foreach (&n : s.notes)
		{
			if (n.measure != bar.measure || n.grace || !(n.articulations & score::ART_FERMATA)) continue;
			long a = bar.tick + (n.tick - m.tick);
			out.push({ a, a + math::max(n.duration, 1L) });
		}
		foreach (&r : s.rests)
		{
			if (r.measure != bar.measure || !r.fermata) continue;
			long a = bar.tick + (r.tick - m.tick);
			long d = r.whole_measure || r.duration >= m.length ? m.length - (r.tick - m.tick) : r.duration;
			out.push({ a, a + math::max(d, 1L) });
		}
	}
	sort::quicksort(out.array_view(), fn int(long[2]* a, long[2]* b) => (*a)[0] < (*b)[0] ? -1 : ((*a)[0] > (*b)[0] ? 1 : 0));
	// Merge overlaps (fermatas over a chord in both hands).
	sz w = 0;
	for (sz i = 0; i < out.len(); i++)
	{
		if (w > 0 && (*out)[i][0] <= (*out)[w - 1][1])
		{
			(*out)[w - 1][1] = math::max((*out)[w - 1][1], (*out)[i][1]);
			continue;
		}
		(*out)[w++] = (*out)[i];
	}
	while (out.len() > w) out.pop()!!;
}

<* Stretches the time under each range by FERMATA_HOLD (knots inside scale, knots after move on). *>
fn void Timeline.stretch(&self, List{long[2]}* ranges)
{
	foreach (r : *ranges)
	{
		long a = r[0];
		long b = r[1];
		double sa = self.sec_at(a);
		double sb = self.sec_at(b);
		double extra = (sb - sa) * (FERMATA_HOLD - 1);
		List{Knot} k;
		k.init(mem);
		foreach (kn : self.knots)
		{
			if (kn.tick < a) k.push(kn);
		}
		k.push({ a, sa });
		foreach (kn : self.knots)
		{
			if (kn.tick > a && kn.tick < b) k.push({ kn.tick, sa + (kn.sec - sa) * FERMATA_HOLD });
		}
		k.push({ b, sb + extra });
		foreach (kn : self.knots)
		{
			if (kn.tick > b) k.push({ kn.tick, kn.sec + extra });
		}
		self.knots.free();
		self.knots = k;
	}
}

fn bool inside(List{long[2]}* ranges, long t)
{
	foreach (r : *ranges) if (t > r[0] && t < r[1]) return true;
	return false;
}

// ---------------------------------------------------------------------------------------------
// Listen mode

<* Seconds of one ornament note at a play tick: a 32nd at the tempo there, kept within limits. *>
fn double Timeline.orn_step(&self, long tick, double min = ORN_STEP_MIN, double max = ORN_STEP_MAX)
{
	double d = self.sec_at(tick + self.ppq / 8) - self.sec_at(tick);
	return math::clamp(d, min, max);
}

fn void Timeline.emit(&self, double on, double off, int midi, char velocity, Hand hand)
{
	self.notes.push({ on, math::max(off, on + 0.02), (char)math::clamp(midi, 0, 127), velocity ? velocity : (char)80, hand });
}

<* Ticks of a written note value (grace notes have no duration of their own). *>
fn long written_ticks(Note* n, int ppq)
{
	long t;
	switch (n.type)
	{
		case WHOLE: t = 4L * ppq;
		case HALF: t = 2L * ppq;
		case QUARTER: t = ppq;
		case EIGHTH: t = ppq / 2;
		case N16TH: t = ppq / 4;
		case N32ND: t = ppq / 8;
		case N64TH: t = ppq / 16;
		default: t = ppq / 2;
	}
	if (n.dots) t = t * 3 / 2;
	return t;
}

<* An appoggiatura delays the notes of its voice at its beat (seconds). *>
struct Delay
{
	long tick;
	char voice;
	char staff;
	double sec;
}

<*
 The notes of one bar as they sound (D163). sounding: the score's notes with ties merged; idx[k0..k1) the ones in
 this bar.
*>
fn void Timeline.realize_bar(&self, Score* s, Bar* bar, Note[] sounding, int[] idx)
{
	Measure* m = &s.measures[bar.measure];
	List{Delay} delays;
	delays.init(tmem);
	// Grace notes, by group (beat, voice, staff, before or after).
	for (sz i = 0; i < idx.len; i++)
	{
		Note* g = &sounding[idx[i]];
		if (!g.grace) continue;
		// The first grace note of its group handles the group.
		bool first = true;
		for (sz j = 0; j < i && first; j++)
		{
			Note* o = &sounding[idx[j]];
			if (o.grace && o.tick == g.tick && o.voice == g.voice && o.staff == g.staff && o.grace_after == g.grace_after) first = false;
		}
		if (!first) continue;
		// Group members in order (one per grace_order; chords of grace notes share it).
		int orders = 0;
		bool slashed = true;
		long written = 0;
		for (sz j = i; j < idx.len; j++)
		{
			Note* o = &sounding[idx[j]];
			if (!o.grace || o.tick != g.tick || o.voice != g.voice || o.staff != g.staff || o.grace_after != g.grace_after) continue;
			orders = math::max(orders, (int)o.grace_order);
			if (!o.grace_slash) slashed = false;
			if (o.grace_order == g.grace_order || written == 0) written += written_ticks(o, s.ppq);
		}
		orders = math::max(orders - (int)g.grace_order + 1, 1);
		long beat = bar.tick + (g.tick - m.tick);
		double at = self.sec_at(beat);
		// The main note (for appoggiaturas): the voice's note on this beat.
		Note* main = null;
		foreach (k : idx)
		{
			Note* o = &sounding[k];
			if (!o.grace && o.tick == g.tick && o.voice == g.voice && o.staff == g.staff) { main = o; break; }
		}
		double each;
		double start;
		if (slashed || g.grace_after || !main)
		{
			// Just before the beat.
			each = math::min(GRACE_LEN, self.orn_step(beat, 0.03, GRACE_LEN));
			start = at - each * orders;
		}
		else
		{
			// On the beat, taking time from the main note: its written value, at most half the main note.
			double main_len = self.sec_at(beat + math::max(main.perf_duration, 1L)) - at;
			double total = math::min(self.sec_at(beat + written * orders) - at, main_len / 2);
			each = total / orders;
			start = at;
			delays.push({ g.tick, g.voice, g.staff, total });
		}
		for (sz j = i; j < idx.len; j++)
		{
			Note* o = &sounding[idx[j]];
			if (!o.grace || o.tick != g.tick || o.voice != g.voice || o.staff != g.staff || o.grace_after != g.grace_after) continue;
			int k = (int)o.grace_order - (int)g.grace_order;
			double on = start + each * k;
			self.emit(on, on + each * 0.95, o.midi, o.velocity, o.hand);
		}
	}
	// Rolled chords: the rank of each arpeggiated note in its chord.
	foreach (k : idx)
	{
		Note* n = &sounding[k];
		if (n.grace) continue;
		long t = bar.tick + (n.perf_tick - m.tick);
		double on = self.sec_at(t);
		double off = self.sec_at(t + math::max(n.perf_duration, 1L));
		foreach (&d : delays)
		{
			if (d.tick == n.tick && d.voice == n.voice && d.staff == n.staff) on = math::min(on + d.sec, off - 0.02);
		}
		if ((n.ornaments & score::ORN_ARPEGGIO) && !(n.ornaments & score::ORN_NON_ARPEGGIO))
		{
			int rank = 0;
			int count = 0;
			foreach (q : idx)
			{
				Note* o = &sounding[q];
				if (o.grace || o.tick != n.tick || !(o.ornaments & score::ORN_ARPEGGIO)) continue;
				bool linked = n.arpeggio_number ? o.arpeggio_number == n.arpeggio_number : (o.staff == n.staff && o.voice == n.voice);
				if (!linked) continue;
				count++;
				if (o.midi < n.midi) rank++;
			}
			if (n.ornaments & score::ORN_ARPEGGIO_DOWN) rank = count - 1 - rank;
			on = math::min(on + ARPEGGIO_ROLL * rank, off - 0.02);
		}
		self.ornamented(s, n, t, on, off, sounding, idx);
	}
}

<* One note with its ornament (or plain). *>
fn void Timeline.ornamented(&self, Score* s, Note* n, long t, double on, double off, Note[] sounding, int[] idx)
{
	uint o = n.ornaments;
	char v = n.velocity;
	Hand h = n.hand;
	int main = n.midi;
	if (n.tremolo_type == 2)
	{
		// The second note of a two-note tremolo: played with the first.
		foreach (k : idx)
		{
			Note* a = &sounding[k];
			if (a.tremolo_type == 1 && a.voice == n.voice && a.staff == n.staff && a.tick + a.duration == n.tick) return;
		}
	}
	if (n.tremolo && (o & score::ORN_TREMOLO || n.tremolo_type == 1))
	{
		// Repeated notes: an 8th per stroke halving (1: 8ths, 2: 16ths, 3: 32nds).
		long unit = math::max((long)self.ppq / (1L << math::clamp((int)n.tremolo, 1, 4)), 1L);
		int other = main;
		double end = off;
		if (n.tremolo_type == 1)
		{
			foreach (k : idx)
			{
				Note* b = &sounding[k];
				if (b.tremolo_type == 2 && b.voice == n.voice && b.staff == n.staff && n.tick + n.duration == b.tick)
				{
					other = b.midi;
					end = self.sec_at(t + n.duration + math::max(b.perf_duration, 1L));
					break;
				}
			}
		}
		double step = math::max(self.sec_at(t + unit) - self.sec_at(t), 0.03);
		int i = 0;
		for (double x = on; x < end - 0.01; x += step)
		{
			self.emit(x, math::min(x + step * 0.9, end), (i % 2 == 0) ? main : other, v, h);
			i++;
		}
		return;
	}
	if (o & score::ORN_TRILL)
	{
		// From the main note, alternating with the one above, ending on the main note.
		int up = s.ornament_neighbour(n.id, true);
		double step = self.orn_step(t);
		int count = math::max((int)((off - on) / step), 2);
		if (count % 2 == 0) count--;
		step = (off - on) / count;
		for (int i = 0; i < count; i++)
		{
			double x = on + step * i;
			self.emit(x, i + 1 == count ? off : x + step * 0.95, i % 2 == 0 ? main : up, v, h);
		}
		return;
	}
	int[5] seq;
	int len = 0;
	bool at_end = false;
	if (o & score::ORN_TURN) { seq = { s.ornament_neighbour(n.id, true), main, s.ornament_neighbour(n.id, false), main, 0 }; len = 4; }
	else if (o & score::ORN_INVERTED_TURN) { seq = { s.ornament_neighbour(n.id, false), main, s.ornament_neighbour(n.id, true), main, 0 }; len = 4; }
	else if (o & score::ORN_DELAYED_TURN) { seq = { main, s.ornament_neighbour(n.id, true), main, s.ornament_neighbour(n.id, false), main }; len = 5; at_end = true; }
	else if (o & score::ORN_INVERTED_DELAYED_TURN) { seq = { main, s.ornament_neighbour(n.id, false), main, s.ornament_neighbour(n.id, true), main }; len = 5; at_end = true; }
	else if (o & score::ORN_MORDENT) { seq = { main, s.ornament_neighbour(n.id, false), main, 0, 0 }; len = 3; }
	else if (o & score::ORN_INVERTED_MORDENT) { seq = { main, s.ornament_neighbour(n.id, true), main, 0, 0 }; len = 3; }
	if (len == 0)
	{
		self.emit(on, off, main, v, h);
		return;
	}
	// Quick notes, the last one held to the end (a delayed turn: the main note first, the turn at its end).
	double step = math::min(self.orn_step(t), (off - on) / (double)(len + 1));
	double x = on;
	if (at_end)
	{
		double turn_start = math::max(on + step, off - step * (double)(len - 1));
		self.emit(on, turn_start, main, v, h);
		x = turn_start;
		for (int i = 1; i < len; i++)
		{
			self.emit(x, i + 1 == len ? off : x + step * 0.95, seq[i], v, h);
			x += step;
		}
		return;
	}
	for (int i = 0; i < len; i++)
	{
		self.emit(x, i + 1 == len ? off : x + step * 0.95, seq[i], v, h);
		x += step;
	}
}

// ---------------------------------------------------------------------------------------------
// Wait mode

<* The steps of one note's turn or mordent after its chord (D162), or 0 for none. turn_first: the turn's first
 note replaces the main note in the chord itself. *>
fn int ornament_steps(Score* s, Note* n, int[5]* seq, int* replace_first)
{
	uint o = n.ornaments;
	int main = n.midi;
	*replace_first = -1;
	if (o & score::ORN_TURN)
	{
		*replace_first = s.ornament_neighbour(n.id, true);
		*seq = { main, s.ornament_neighbour(n.id, false), main, 0, 0 };
		return 3;
	}
	if (o & score::ORN_INVERTED_TURN)
	{
		*replace_first = s.ornament_neighbour(n.id, false);
		*seq = { main, s.ornament_neighbour(n.id, true), main, 0, 0 };
		return 3;
	}
	if (o & score::ORN_DELAYED_TURN)
	{
		*seq = { s.ornament_neighbour(n.id, true), main, s.ornament_neighbour(n.id, false), main, 0 };
		return 4;
	}
	if (o & score::ORN_INVERTED_DELAYED_TURN)
	{
		*seq = { s.ornament_neighbour(n.id, false), main, s.ornament_neighbour(n.id, true), main, 0 };
		return 4;
	}
	if (o & score::ORN_MORDENT)
	{
		*seq = { s.ornament_neighbour(n.id, false), main, 0, 0, 0 };
		return 2;
	}
	if (o & score::ORN_INVERTED_MORDENT)
	{
		*seq = { s.ornament_neighbour(n.id, true), main, 0, 0, 0 };
		return 2;
	}
	return 0;
}

<* D71: a trill (the note and the one above) or tremolo (its note, or both notes of a two-note tremolo) of written
   note n starting at play tick t: presses of its notes while it lasts are part of it. *>
fn void Timeline.zone_for(&self, Score* s, Note* n, long t, int[] written)
{
	if (n.ornaments & score::ORN_TRILL)
	{
		self.zones.push({ self.sec_at(t), self.sec_at(t + n.duration), n.midi, (char)s.ornament_neighbour(n.id, true), n.hand });
		return;
	}
	if (!n.tremolo || n.tremolo_type == 2) return;
	char other = n.midi;
	long len = n.duration;
	if (n.tremolo_type == 1)
	{
		foreach (k : written)
		{
			Note* b = &s.notes[k];
			if (b.tremolo_type == 2 && b.voice == n.voice && b.staff == n.staff && n.tick + n.duration == b.tick)
			{
				other = b.midi;
				len += b.duration;
				break;
			}
		}
	}
	self.zones.push({ self.sec_at(t), self.sec_at(t + len), n.midi, other, n.hand });
}

<*
 Wait-mode steps of one bar: grace notes (in order, those after a note first), then the chord, then the steps
 of turns and mordents in it. Tied continuations are not played.
*>
fn void Timeline.wait_bar(&self, Score* s, Bar* bar, int[] written)
{
	Measure* m = &s.measures[bar.measure];
	sz i = 0;
	while (i < written.len)
	{
		Note* f = &s.notes[written[i]];
		// One step: notes with the same onset, grace kind and grace position.
		sz j = i;
		int step = -1;
		int main_step = -1;
		while (j < written.len)
		{
			Note* n = &s.notes[written[j]];
			if (n.tick != f.tick || n.grace != f.grace || n.grace_after != f.grace_after || (n.grace && n.grace_order != f.grace_order)) break;
			j++;
			if (n.tie_stop) continue;
			if (step < 0)
			{
				long t = bar.tick + (n.tick - m.tick);
				self.chords.push({ t, self.sec_at(t), (int)self.keys.len(), 0, 0, 0, false, -1, -1 });
				step = (int)self.chords.len() - 1;
			}
			WaitChord* c = &self.chords[step];
			bool dup = false;
			for (int k = c.first; k < c.first + c.count; k++) if (self.keys[k].midi == n.midi) dup = true;
			if (dup) continue;
			int replace = -1;
			int[5] seq;
			if (!n.grace) ornament_steps(s, n, &seq, &replace);
			if (!n.grace) self.zone_for(s, n, bar.tick + (n.tick - m.tick), written);
			self.keys.push({ replace >= 0 ? (char)replace : n.midi, n.hand, written[j - 1] });
			c.count++;
			if ((n.ornaments & score::ORN_ARPEGGIO) && !(n.ornaments & score::ORN_NON_ARPEGGIO)) c.rolled = true;
		}
		main_step = step;
		// Turns and mordents of the chord's notes: their notes one by one, after the chord.
		if (main_step >= 0 && !f.grace)
		{
			WaitChord base = self.chords[main_step];
			for (int k = base.first; k < base.first + base.count; k++)
			{
				ChordKey key = self.keys[k];
				Note* n = &s.notes[key.note];
				int replace;
				int[5] seq;
				int steps = ornament_steps(s, n, &seq, &replace);
				for (int q = 0; q < steps; q++)
				{
					self.chords.push({ base.tick, base.sec, (int)self.keys.len(), 1, 0, 0, false, main_step, key.note });
					self.keys.push({ (char)seq[q], key.hand, key.note });
				}
			}
		}
		i = j;
	}
}

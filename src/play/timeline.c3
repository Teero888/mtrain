// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 A piece prepared for playing: the measures in playing order (repeats written out, D39) on one timeline of
 "play ticks" (as the engraver lays them out) and "song seconds" (at 100 % tempo).

 Tempo (D26, D156): steady by default, one tempo per section of the file's tempo map (bars whose average tempo
 stays within SECTION_CHANGE of the section; a change must last two bars); rubato follows the tempo map.

 For Listen mode the timeline holds the notes as played (D151: perf timing, tied pieces merged), the pedal and
 the metronome beats; for Wait mode the chords to play: written notes struck together (D28).
*>
module mtrain::play;
import mtrain::score;
import std::collections::list, std::math, std::sort;

const double SECTION_CHANGE = 0.15;  // D156: a bar this much faster or slower than its section (two in a row) starts a new one

<* play tick -> song seconds, linear in between. *>
struct Knot
{
	long tick;
	double sec;
}

struct PlayNote
{
	double on;
	double off;
	char midi;
	char velocity;
	Hand hand;
}

struct PedalAt
{
	double sec;
	bool down;
}

<* D192: a MIDI file's volume, pan or reverb change. *>
struct ControlAt
{
	double sec;
	char controller;
	char value;
}

<* A key of a Wait-mode chord. *>
struct ChordKey
{
	char midi;
	Hand hand;
	int note;   // index into Score.notes (the written note, for highlighting)
}

struct WaitChord
{
	long tick;  // play tick
	double sec;
	int first;  // into Timeline.keys
	int count;
	int held_first; // into Timeline.held: keys the score still holds from earlier notes (D160: not wrong)
	int held_count;
	bool rolled;    // an arpeggio: its keys may be struck one after the other (D162)
	int main;       // a step of a turn or mordent: the chord it belongs to (its other keys stay held); -1 none
	int orn_note;   // ... and the ornamented note
}

<* D365: a note of a part played along (the file's channel, 0-15). *>
struct BackNote
{
	double on;
	double off;
	char channel;
	char midi;
	char velocity;
}

<* D365: a program, controller or pitch bend change of a channel played along. *>
struct BackEventAt
{
	double sec;
	char channel;
	BackingKind kind;
	char a;
	char b;
}

struct BeatAt
{
	double sec;
	bool downbeat;
}

<* One measure in playing order. *>
struct Bar
{
	int measure;  // index into Score.measures
	long tick;    // play tick of its start
	long length;
	double sec;
	int beats;
}

struct Timeline
{
	int ppq;
	bool rubato;
	List{Knot} knots;
	List{Bar} bars;
	List{PlayNote} notes;   // sorted by on
	List{int} by_off;       // note indices sorted by off
	List{PedalAt} pedals;   // sorted
	List{ControlAt} controls; // sorted (D192)
	List{WaitChord} chords; // sorted
	List{ChordKey} keys;
	List{ChordKey} held;
	List{BeatAt} beats;     // sorted
	List{Target} targets;   // the notes to play in tempo, sorted (judge.c3)
	List{Zone} zones;       // D71: trills and tremolos
	List{BackNote} back;    // D365: the parts played along, sorted by on
	List{int} back_by_off;  // ... their indices sorted by off
	List{BackEventAt} back_events; // ... their channels' changes, sorted
	double length;          // song seconds
	long end_tick;
}

fn void Timeline.init(&self)
{
	*self = {};
	self.knots.init(mem);
	self.bars.init(mem);
	self.notes.init(mem);
	self.by_off.init(mem);
	self.pedals.init(mem);
	self.controls.init(mem);
	self.chords.init(mem);
	self.keys.init(mem);
	self.held.init(mem);
	self.beats.init(mem);
	self.targets.init(mem);
	self.zones.init(mem);
	self.back.init(mem);
	self.back_by_off.init(mem);
	self.back_events.init(mem);
}

fn void Timeline.free(&self)
{
	self.knots.free();
	self.bars.free();
	self.notes.free();
	self.by_off.free();
	self.pedals.free();
	self.controls.free();
	self.chords.free();
	self.keys.free();
	self.held.free();
	self.beats.free();
	self.targets.free();
	self.zones.free();
	self.back.free();
	self.back_by_off.free();
	self.back_events.free();
}

<* Song seconds at a play tick. *>
fn double Timeline.sec_at(&self, long tick)
{
	sz n = self.knots.len();
	if (n == 0) return 0;
	sz i = knot_before(self.knots.array_view(), tick);
	Knot a = self.knots[i];
	if (i + 1 >= n) return a.sec + (double)(tick - a.tick) * self.last_rate();
	Knot b = self.knots[i + 1];
	if (b.tick == a.tick) return a.sec;
	return a.sec + (b.sec - a.sec) * (double)(tick - a.tick) / (double)(b.tick - a.tick);
}

<* Play tick at song seconds (fractional ticks are rounded). *>
fn long Timeline.tick_at(&self, double sec) => (long)math::round(self.tick_pos_at(sec));

<* Where song seconds are in play ticks, between two ticks too: for what moves with the music (the sheet). *>
fn double Timeline.tick_pos_at(&self, double sec)
{
	sz n = self.knots.len();
	if (n == 0) return 0;
	sz lo = 0;
	sz hi = n;
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (self.knots[mid].sec <= sec)
		{
			lo = mid;
		}
		else
		{
			hi = mid;
		}
	}
	Knot a = self.knots[lo];
	if (lo + 1 >= n || sec <= a.sec) return (double)a.tick + (sec - a.sec) / self.last_rate();
	Knot b = self.knots[lo + 1];
	if (b.sec == a.sec) return (double)a.tick;
	return (double)a.tick + (double)(b.tick - a.tick) * (sec - a.sec) / (b.sec - a.sec);
}

fn double Timeline.last_rate(&self)
{
	sz n = self.knots.len();
	if (n < 2) return 0.5 / self.ppq;
	Knot a = self.knots[n - 2];
	Knot b = self.knots[n - 1];
	return b.tick > a.tick ? (b.sec - a.sec) / (double)(b.tick - a.tick) : 0.5 / self.ppq;
}

fn sz knot_before(Knot[] k, long tick)
{
	sz lo = 0;
	sz hi = k.len;
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (k[mid].tick <= tick)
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

<* Song seconds (100 % tempo) of bars from..to (playing order; from -1: the whole piece), or -1 if there are none. *>
fn double Timeline.bars_seconds(&self, int from, int to)
{
	if (from < 0) return self.length;
	int n = (int)self.bars.len();
	if (to < from || to >= n) return -1;
	double end = to + 1 < n ? self.bars[(sz)(to + 1)].sec : self.length;
	return end - self.bars[from].sec;
}

<* D265: the tempo achieved, in % of the original, for music `original` seconds long played in `taken`; -1 unknown. *>
fn double achieved_tempo(double original, double taken) => original > 0 && taken > 0 ? original / taken * 100 : -1;

<* Index of the bar containing a play tick. *>
fn sz Timeline.bar_at(&self, long tick)
{
	sz lo = 0;
	sz hi = self.bars.len();
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (self.bars[mid].tick <= tick)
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

<* The file's tempo map with the seconds at every change, for fast lookups. *>
struct TempoMap
{
	Score* s;
	double[] sec; // seconds at s.tempos[i].tick
}

fn void TempoMap.init(&self, Score* s)
{
	self.s = s;
	self.sec = mem::new_array(double, math::max(s.tempos.len(), (sz)1));
	double t = 0;
	long last = 0;
	double us = 500_000;
	foreach (i, &tc : s.tempos)
	{
		t += (double)(tc.tick - last) * us / s.ppq / 1e6;
		self.sec[i] = t;
		last = tc.tick;
		us = tc.us_per_quarter;
	}
}

fn void TempoMap.free(&self) => free(self.sec);

fn double TempoMap.at(&self, long tick)
{
	Score* s = self.s;
	if (s.tempos.len() == 0) return (double)tick * 0.5 / s.ppq;
	sz lo = 0;
	sz hi = s.tempos.len();
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (s.tempos[mid].tick <= tick)
		{
			lo = mid;
		}
		else
		{
			hi = mid;
		}
	}
	if (s.tempos[lo].tick > tick) return (double)tick * 0.5 / s.ppq; // before the first change: 120 bpm
	return self.sec[lo] + (double)(tick - s.tempos[lo].tick) * s.tempos[lo].us_per_quarter / s.ppq / 1e6;
}

<* D156: one steady tempo (seconds per quarter) per section of measures. *>
fn double[] steady_tempo(Score* s, TempoMap* tm)
{
	sz n = s.measures.len();
	double[] bar = mem::new_array(double, n);   // seconds per quarter, per measure
	double[] out = mem::new_array(double, n);
	defer free(bar);
	foreach (i, &m : s.measures)
	{
		double secs = tm.at(m.tick + m.length) - tm.at(m.tick);
		bar[i] = m.length > 0 && secs > 0 ? secs * s.ppq / (double)m.length : 0.5;
	}
	sz start = 0;
	for (sz i = 1; i <= n; i++)
	{
		bool cut = i == n;
		if (!cut)
		{
			double cur = median(bar[start:i - start]);
			bool off = math::abs(bar[i] / cur - 1) > SECTION_CHANGE;
			bool lasts = i + 1 < n && math::abs(bar[i + 1] / cur - 1) > SECTION_CHANGE
			             && math::abs(bar[i + 1] / bar[i] - 1) <= SECTION_CHANGE;
			cut = off && lasts;
		}
		if (!cut) continue;
		double t = median(bar[start:i - start]);
		for (sz k = start; k < i; k++) out[k] = t;
		start = i;
	}
	return out;
}

fn double median(double[] v)
{
	double[] c = mem::new_array(double, v.len);
	defer free(c);
	c[..] = v[..];
	sort::quicksort(c);
	return v.len % 2 ? c[v.len / 2] : (c[v.len / 2 - 1] + c[v.len / 2]) / 2;
}

<* Beat length in ticks (dotted in compound meters) and beats per bar. *>
fn long beat_ticks(TimeSig t, int ppq, int* beats)
{
	long unit = (long)ppq * 4 / math::max((long)t.beat_type, 1L);
	bool compound = t.beat_type >= 8 && t.beats % 3 == 0 && t.beats > 3;
	*beats = compound ? t.beats / 3 : math::max((int)t.beats, 1);
	return compound ? unit * 3 : unit;
}

fn void Timeline.build(&self, Score* s, bool rubato)
{
	self.init();
	self.ppq = s.ppq;
	self.rubato = rubato;
	TempoMap tm;
	tm.init(s);
	defer tm.free();
	double[] steady = steady_tempo(s, &tm);
	defer free(steady);
	List{int} order = s.play_order(mem);
	defer order.free();

	// Bars and the tick -> seconds knots.
	long tick = 0;
	double sec = 0;
	foreach (mi : order)
	{
		Measure* m = &s.measures[mi];
		int beats;
		long bt = beat_ticks(m.time, s.ppq, &beats);
		double rate = steady[mi] / s.ppq; // seconds per tick (steady)
		Bar bar = { .measure = mi, .tick = tick, .length = m.length, .sec = sec, .beats = beats };
		self.knots.push({ tick, sec });
		double bar_secs;
		if (rubato)
		{
			double base = tm.at(m.tick);
			foreach (&tc : s.tempos)
			{
				if (tc.tick <= m.tick) continue;
				if (tc.tick >= m.tick + m.length) break;
				self.knots.push({ tick + (tc.tick - m.tick), sec + tm.at(tc.tick) - base });
			}
			bar_secs = tm.at(m.tick + m.length) - base;
		}
		else
		{
			bar_secs = (double)m.length * rate;
		}
		self.bars.push(bar);
		for (long b = 0; b < m.length; b += bt) self.beats.push({ sec, b == 0 });
		tick += m.length;
		sec += bar_secs;
	}
	self.knots.push({ tick, sec });
	self.end_tick = tick;
	// D164: fermatas hold longer; the sheet and the metronome wait for them.
	List{long[2]} fermatas;
	fermatas.init(mem);
	defer fermatas.free();
	self.fermata_ranges(s, &fermatas);
	self.stretch(&fermatas);
	foreach (&bar : self.bars) bar.sec = self.sec_at(bar.tick);
	self.length = self.sec_at(tick);
	// Metronome beats at their real positions (none under a fermata).
	self.beats.clear();
	foreach (&bar : self.bars)
	{
		int beats;
		long bt = beat_ticks(s.measures[bar.measure].time, s.ppq, &beats);
		for (long b = 0; b < bar.length; b += bt)
		{
			if (!inside(&fermatas, bar.tick + b)) self.beats.push({ self.sec_at(bar.tick + b), b == 0 });
		}
	}

	// Notes by measure, so each bar in playing order finds its own.
	List{Note} sounding = s.sounding_notes(mem);
	defer sounding.free();
	sz nm = s.measures.len();
	int[] first = mem::new_array(int, nm + 1);
	defer free(first);
	foreach (&n : sounding) first[math::clamp(n.measure, 0, (int)nm - 1) + 1]++;
	for (sz i = 1; i <= nm; i++) first[i] += first[i - 1];
	int[] idx = mem::new_array(int, sounding.len());
	defer free(idx);
	int[] fill = mem::new_array(int, nm);
	defer free(fill);
	foreach (i, &n : sounding)
	{
		int m = math::clamp(n.measure, 0, (int)nm - 1);
		idx[first[m] + fill[m]++] = (int)i;
	}
	foreach (&bar : self.bars)
	{
		self.realize_bar(s, bar, sounding.array_view(), idx[first[bar.measure]:first[bar.measure + 1] - first[bar.measure]]);
	}
	sort::quicksort(self.notes.array_view(), fn int(PlayNote* a, PlayNote* b) => a.on < b.on ? -1 : (a.on > b.on ? 1 : 0));
	self.one_voice_per_key();
	for (int i = 0; i < (int)self.notes.len(); i++) self.by_off.push(i);
	PlayNote* pn = self.notes.array_view().ptr;
	// Insertion sort: offs are nearly in order already.
	int[] bo = self.by_off.array_view();
	for (int a = 1; a < (int)bo.len; a++)
	{
		int v = bo[a];
		int b = a;
		while (b > 0 && pn[bo[b - 1]].off > pn[v].off)
		{
			bo[b] = bo[b - 1];
			b--;
		}
		bo[b] = v;
	}

	// Pedal. What comes after the last bar (a recording lets the pedal up after its final chord) stays, at the
	// last bar's tempo.
	foreach (i, &bar : self.bars)
	{
		Measure* m = &s.measures[bar.measure];
		bool last = i + 1 == self.bars.len();
		foreach (&p : s.pedals)
		{
			if (p.tick < m.tick || (p.tick >= m.tick + m.length && !last)) continue;
			self.pedals.push({ self.sec_at(bar.tick + (p.tick - m.tick)), p.down });
		}
		// D192: the file's volume, pan and reverb, placed the same way (the first bar also takes what comes before it).
		foreach (&c : s.controls)
		{
			if ((c.tick < m.tick && i > 0) || (c.tick >= m.tick + m.length && !last)) continue;
			self.controls.push({ self.sec_at(bar.tick + math::max(c.tick - m.tick, 0L)), c.controller, c.value });
		}
	}

	self.realize_backing(s);

	// Wait-mode steps (D28, D162): written notes struck together, grace notes and the notes of turns and mordents
	// one after the other (tied continuations don't count; a key struck twice at once counts once).
	int[] wfirst = mem::new_array(int, nm + 1);
	defer free(wfirst);
	foreach (&n : s.notes) wfirst[math::clamp(n.measure, 0, (int)nm - 1) + 1]++;
	for (sz i = 1; i <= nm; i++) wfirst[i] += wfirst[i - 1];
	int[] widx = mem::new_array(int, s.notes.len());
	defer free(widx);
	int[] wfill = mem::new_array(int, nm);
	defer free(wfill);
	foreach (i, &n : s.notes)
	{
		int m = math::clamp(n.measure, 0, (int)nm - 1);
		widx[wfirst[m] + wfill[m]++] = (int)i;
	}
	foreach (&bar : self.bars)
	{
		self.wait_bar(s, bar, widx[wfirst[bar.measure]:wfirst[bar.measure + 1] - wfirst[bar.measure]]);
	}
	self.build_targets(s);

	// Keys still held by the score at each chord: written notes (ties merged) that started before and end after.
	List{Held} spans;
	spans.init(mem);
	defer spans.free();
	foreach (&bar : self.bars)
	{
		Measure* m = &s.measures[bar.measure];
		for (int k = first[bar.measure]; k < first[bar.measure + 1]; k++)
		{
			Note* n = &sounding[idx[k]];
			if (n.grace) continue;
			long st = bar.tick + (n.tick - m.tick);
			spans.push({ st, st + n.duration, n.midi, n.hand });
		}
	}
	sort::quicksort(spans.array_view(), fn int(Held* a, Held* b) => a.start < b.start ? -1 : (a.start > b.start ? 1 : 0));
	List{Held} active;
	active.init(mem);
	defer active.free();
	sz si = 0;
	foreach (&c : self.chords)
	{
		while (si < spans.len() && spans[si].start < c.tick) active.push(spans[si++]);
		for (sz a = active.len(); a > 0; a--) if (active[a - 1].end <= c.tick) active.remove_at(a - 1);
		c.held_first = (int)self.held.len();
		foreach (&h : active) self.held.push({ h.midi, h.hand, -1 });
		if (c.main >= 0)
		{
			// A step of a turn or mordent: the chord's other notes are still held.
			WaitChord* b = &self.chords[c.main];
			for (int k = b.first; k < b.first + b.count; k++)
			{
				if (self.keys[k].note != c.orn_note) self.held.push(self.keys[k]);
			}
		}
		c.held_count = (int)self.held.len() - c.held_first;
	}
}

<*
 One sounding note per key and hand, as on a real piano: a key struck again while it still sounds ends the earlier
 note there (else the earlier note's release would silence the new one), and the same key struck twice at once
 (unisons between voices) sounds once, loud and long as the louder and longer of the two. notes: sorted by on.
*>
fn void Timeline.one_voice_per_key(&self)
{
	int[128][2] last; // [hand][key]: the latest note, -1 none
	foreach (&h : last) (*h)[..] = -1;
	sz w = 0;
	for (sz i = 0; i < self.notes.len(); i++)
	{
		PlayNote n = self.notes[i];
		int* prev = &last[n.hand.ordinal][n.midi];
		if (*prev >= 0)
		{
			PlayNote* p = &self.notes[*prev];
			if (n.on - p.on < 1e-6)
			{
				p.off = math::max(p.off, n.off);
				p.velocity = math::max(p.velocity, n.velocity);
				continue;
			}
			if (n.on < p.off) p.off = n.on;
		}
		self.notes[w] = n;
		*prev = (int)w;
		w++;
	}
	while (self.notes.len() > w) (void)self.notes.pop();
}

struct Held
{
	long start;
	long end;
	char midi;
	Hand hand;
}

<*
 D365: the parts played along, bar by bar in playing order like the pedal (the first bar also takes what comes before
 it, the last what comes after it). On a channel a key struck again while it sounds ends the earlier note there.
*>
fn void Timeline.realize_backing(&self, Score* s)
{
	BackingNote[] bn = s.backing.array_view();
	BackingEvent[] be = s.backing_events.array_view();
	if (!bn.len && !be.len) return;
	foreach (i, &bar : self.bars)
	{
		Measure* m = &s.measures[bar.measure];
		long from = i == 0 ? long::min : m.tick;
		long to = i + 1 == self.bars.len() ? long::max : m.tick + m.length;
		sz lo = 0;
		sz hi = bn.len;
		while (lo < hi)
		{
			sz mid = (lo + hi) / 2;
			if (bn[mid].tick < from) { lo = mid + 1; } else { hi = mid; }
		}
		for (sz k = lo; k < bn.len && bn[k].tick < to; k++)
		{
			BackingNote* n = &bn[k];
			long at = math::max(bar.tick + (n.tick - m.tick), 0L);
			self.back.push({ self.sec_at(at), self.sec_at(at + math::max(n.duration, 1L)), n.channel, n.midi, n.velocity });
		}
		foreach (&e : be)
		{
			if (e.tick < from || e.tick >= to) continue;
			long at = math::max(bar.tick + (e.tick - m.tick), 0L);
			self.back_events.push({ self.sec_at(at), e.channel, e.kind, e.a, e.b });
		}
	}
	// Insertion sorts: bar by bar they come nearly in order already (quicksort is slow on that, with many equal times),
	// and they are stable (a pitch bend range is set by several controllers at one time, in order).
	BackNote[] notes = self.back.array_view();
	for (sz a = 1; a < notes.len; a++)
	{
		BackNote v = notes[a];
		sz b = a;
		while (b > 0 && notes[b - 1].on > v.on)
		{
			notes[b] = notes[b - 1];
			b--;
		}
		notes[b] = v;
	}
	BackEventAt[] ev = self.back_events.array_view();
	for (sz a = 1; a < ev.len; a++)
	{
		BackEventAt v = ev[a];
		sz b = a;
		while (b > 0 && ev[b - 1].sec > v.sec)
		{
			ev[b] = ev[b - 1];
			b--;
		}
		ev[b] = v;
	}
	int[128][16] last;
	foreach (&c : last) (*c)[..] = -1;
	foreach (i, &n : self.back)
	{
		int* prev = &last[n.channel & 15][n.midi & 127];
		if (*prev >= 0 && n.on < self.back[*prev].off) self.back[*prev].off = n.on;
		*prev = (int)i;
	}
	// By release: insertion sort too, the releases come nearly in the order of the notes.
	for (int i = 0; i < (int)notes.len; i++) self.back_by_off.push(i);
	int[] bo = self.back_by_off.array_view();
	for (sz a = 1; a < bo.len; a++)
	{
		int v = bo[a];
		sz b = a;
		while (b > 0 && notes[bo[b - 1]].off > notes[v].off)
		{
			bo[b] = bo[b - 1];
			b--;
		}
		bo[b] = v;
	}
}

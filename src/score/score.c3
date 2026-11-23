// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The score model shared by both importers (D04, D25: one file = one piece) and, later, both views.
 Time is measured in ticks; `ppq` ticks = one quarter note. Notes are "written" notes: tied notes stay
 separate (with tie flags) for the engraver; sounding_notes() merges them for playback and judging.
*>
module mtrain::score;
import std::collections::list, std::math, std::sort;

enum SourceFormat : char (String name)
{
	MIDI { "midi" },
	MUSICXML { "musicxml" },
}

enum Hand : char
{
	RIGHT,
	LEFT,
}

<* Written note value (MusicXML <type>); NONE for MIDI imports (not quantized yet). *>
enum NoteType : char
{
	NONE,
	MAXIMA, LONG, BREVE, WHOLE, HALF, QUARTER, EIGHTH, N16TH, N32ND, N64TH, N128TH, N256TH,
}

// Ornament / articulation bits (D33 notation v1).
const uint ORN_TRILL = 1 << 0;
const uint ORN_TURN = 1 << 1;
const uint ORN_INVERTED_TURN = 1 << 2;
const uint ORN_MORDENT = 1 << 3;
const uint ORN_INVERTED_MORDENT = 1 << 4;
const uint ORN_ARPEGGIO = 1 << 5;
const uint ORN_TREMOLO = 1 << 6;
const uint ART_STACCATO = 1 << 0;
const uint ART_STACCATISSIMO = 1 << 1;
const uint ART_ACCENT = 1 << 2;
const uint ART_TENUTO = 1 << 3;
const uint ART_MARCATO = 1 << 4;
const uint ART_FERMATA = 1 << 5;

struct Note
{
	long tick;       // onset
	long duration;   // sounding length in ticks (0 for grace notes)
	char midi;       // MIDI note number
	char step;       // 0..6 = C D E F G A B
	ichar alter;     // -2..2 (flats/sharps)
	char octave;     // scientific octave (C4 = middle C)
	char velocity;
	char staff;      // 1 = upper, 2 = lower
	char voice;
	Hand hand;
	bool grace;
	bool chord;      // MusicXML <chord/>: same onset as the previous note
	bool tie_start;
	bool tie_stop;
	NoteType type;
	char dots;
	char tuplet_actual; // e.g. 3 (in the time of)
	char tuplet_normal; // e.g. 2
	char fingering;     // 0 = none, 1-5
	uint ornaments;
	uint articulations;
	int measure;        // index into Score.measures
}

struct TimeSig
{
	char beats;
	char beat_type;
}

struct KeySig
{
	ichar fifths; // -7..7
	bool minor;
}

enum EndingType : char
{
	NONE,
	START,
	STOP,
	DISCONTINUE,
}

struct Measure
{
	long tick;
	long length;
	String number;      // as written ("1", "12a"); owned
	TimeSig time;
	KeySig key;
	bool repeat_forward;  // |:  at the start
	bool repeat_backward; // :|  at the end
	char repeat_times;    // how often the repeated section is played in total (default 2)
	String ending;        // volta numbers this measure belongs to, e.g. "1" or "1, 2" ("" = none); owned
	EndingType ending_start;
	EndingType ending_stop;
	bool segno;
	bool coda;
	bool fine;
	bool to_coda;   // "To Coda": jump to the coda when passing after a D.C./D.S.
	bool da_capo;   // D.C. at the end of this measure
	bool dal_segno; // D.S. at the end of this measure
}

struct TempoChange
{
	long tick;
	double us_per_quarter;
}

struct PedalEvent
{
	long tick;
	bool down;
}

struct Score
{
	String title;
	String composer;
	SourceFormat source;
	int ppq;
	List{Note} notes;
	List{Measure} measures;
	List{TempoChange} tempos;
	List{PedalEvent} pedals;
}

fn void Score.init(&self, SourceFormat source, int ppq)
{
	*self = { .source = source, .ppq = ppq };
	self.notes.init(mem);
	self.measures.init(mem);
	self.tempos.init(mem);
	self.pedals.init(mem);
	self.title = "".copy(mem);
	self.composer = "".copy(mem);
}

fn void Score.free(&self)
{
	foreach (&m : self.measures)
	{
		free(m.number);
		free(m.ending);
	}
	self.notes.free();
	self.measures.free();
	self.tempos.free();
	self.pedals.free();
	free(self.title);
	free(self.composer);
}

fn void Score.set_title(&self, String s)
{
	free(self.title);
	self.title = s.trim().copy(mem);
}

fn void Score.set_composer(&self, String s)
{
	free(self.composer);
	self.composer = s.trim().copy(mem);
}

fn int compare_notes(Note* a, Note* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	if (a.grace != b.grace) return a.grace ? -1 : 1;
	return (int)a.midi - (int)b.midi;
}

fn int compare_tempo(TempoChange* a, TempoChange* b) @private => a.tick < b.tick ? -1 : (a.tick > b.tick ? 1 : 0);
<* Same tick: releases before presses (a "change" is up then down). Must be a consistent ordering. *>
fn int compare_pedal(PedalEvent* a, PedalEvent* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	if (a.down == b.down) return 0;
	return a.down ? 1 : -1;
}

<* Sorts notes by onset (grace notes first, then by pitch), tempos and pedal events by tick. *>
fn void Score.sort(&self)
{
	sort::quicksort(self.notes.array_view(), &compare_notes);
	sort::quicksort(self.tempos.array_view(), &compare_tempo);
	sort::quicksort(self.pedals.array_view(), &compare_pedal);
	if (self.tempos.len() == 0 || self.tempos[0].tick > 0) self.tempos.push_front({ 0, 500_000 }); // 120 bpm
}

fn long Score.end_tick(&self)
{
	long end = 0;
	foreach (&n : self.notes) end = math::max(end, n.tick + n.duration);
	if (self.measures.len()) end = math::max(end, self.measures[^1].tick + self.measures[^1].length);
	return end;
}

<* Seconds at a tick, following the tempo map (expects sort() to have run). *>
fn double Score.tick_to_seconds(&self, long tick)
{
	double t = 0;
	long last_tick = 0;
	double us = 500_000;
	foreach (&tc : self.tempos)
	{
		if (tc.tick >= tick) break;
		t += (double)(tc.tick - last_tick) * us / self.ppq / 1e6;
		last_tick = tc.tick;
		us = tc.us_per_quarter;
	}
	return t + (double)(tick - last_tick) * us / self.ppq / 1e6;
}

fn double Score.duration_seconds(&self) => self.tick_to_seconds(self.end_tick());

<* Lowest and highest MIDI note (D18: fit the keyboard to the piece). *>
fn void Score.pitch_range(&self, int* lo, int* hi)
{
	*lo = 127;
	*hi = 0;
	foreach (&n : self.notes)
	{
		*lo = math::min(*lo, (int)n.midi);
		*hi = math::max(*hi, (int)n.midi);
	}
	if (*lo > *hi) { *lo = 60; *hi = 60; }
}

fn int Score.count_hand(&self, Hand h)
{
	int c = 0;
	foreach (&n : self.notes) if (n.hand == h) c++;
	return c;
}

<* Index of the measure containing tick (binary search; -1 if none). *>
fn int Score.measure_at(&self, long tick)
{
	sz lo = 0;
	sz hi = self.measures.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (self.measures[mid].tick <= tick) { lo = mid + 1; } else { hi = mid; }
	}
	return lo == 0 ? -1 : (int)lo - 1;
}

fn void Score.assign_measures(&self)
{
	foreach (&n : self.notes) n.measure = math::max(self.measure_at(n.tick), 0);
}

<*
 Notes as they sound: tied chains merged into one note (D27 judges sounding notes), grace notes kept.
 Returns a new list (caller frees).
*>
fn List{Note} Score.sounding_notes(&self, Allocator allocator)
{
	List{Note} out;
	out.init(allocator);
	foreach (&n : self.notes)
	{
		if (n.tie_stop)
		{
			// Extend the most recent open note of the same pitch, voice and staff that ends here.
			bool merged = false;
			for (sz i = out.len(); i > 0; i--)
			{
				Note* p = &out[i - 1];
				if (p.midi == n.midi && p.staff == n.staff && p.tick + p.duration == n.tick)
				{
					p.duration += n.duration;
					merged = true;
					break;
				}
				if (p.tick + p.duration < n.tick - (long)self.ppq * 16) break;
			}
			if (merged) continue;
		}
		out.push(*n);
	}
	return out;
}

<* Spells a MIDI note for a key signature: sharps for sharp keys and C, flats for flat keys. *>
fn void spell(Note* n, KeySig key)
{
	const char[12] SHARP_STEP = { 0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6 };
	const ichar[12] SHARP_ALTER = { 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 1, 0 };
	const char[12] FLAT_STEP = { 0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6 };
	const ichar[12] FLAT_ALTER = { 0, -1, 0, -1, 0, 0, -1, 0, -1, 0, -1, 0 };
	int pc = n.midi % 12;
	bool flats = key.fifths < 0;
	n.step = flats ? FLAT_STEP[pc] : SHARP_STEP[pc];
	n.alter = flats ? FLAT_ALTER[pc] : SHARP_ALTER[pc];
	n.octave = (char)(n.midi / 12 - 1);
}

<* MIDI note number for a written pitch (C4 = 60). *>
fn int pitch_to_midi(int step, int alter, int octave)
{
	const int[7] STEP_SEMI = { 0, 2, 4, 5, 7, 9, 11 };
	return (octave + 1) * 12 + STEP_SEMI[step] + alter;
}

// ---------------------------------------------------------------------------------------------
// Playing order through repeats, voltas and jumps (D39).

fn bool ending_has(String ending, int pass) @private
{
	foreach (part : ending.tsplit(","))
	{
		if (try n = part.trim().to_int())
		{
			if (n == pass) return true;
		}
	}
	return false;
}

<*
 Measure indices in playing order. Follows |: :| repeats (with "times"), 1st/2nd endings, D.C. / D.S.,
 Fine, To Coda and Coda. After a D.C./D.S. jump repeats are not taken again (the usual convention).
 A safety limit stops malformed files from looping forever.
*>
fn List{int} Score.play_order(&self, Allocator allocator)
{
	List{int} order;
	order.init(allocator);
	int n = (int)self.measures.len();
	if (n == 0) return order;
	int[] passes = mem::new_array(int, n); // completed passes through each backward repeat
	defer free(passes);
	int start = 0;         // where the current repeated section starts
	int pass = 1;          // pass number inside the current repeated section
	bool jumped = false;   // after a D.C. / D.S.
	bool skipping_to_coda = false;
	int i = 0;
	int guard = n * 64 + 64;
	while (i < n && guard-- > 0)
	{
		Measure* m = &self.measures[i];
		if (skipping_to_coda)
		{
			if (!m.coda) { i++; continue; }
			skipping_to_coda = false;
		}
		if (m.repeat_forward && !jumped && i != start)
		{
			start = i;
			pass = 1;
		}
		// Volta brackets: skip endings that don't belong to this pass.
		if (m.ending.len && !ending_has(m.ending, jumped ? 99 : pass) && !(jumped && m.ending_stop == DISCONTINUE))
		{
			bool belongs_to_last = jumped && !ending_has(m.ending, 1);
			if (!belongs_to_last)
			{
				i++;
				continue;
			}
		}
		order.push(i);
		if (jumped && m.fine) break;
		if (jumped && m.to_coda)
		{
			skipping_to_coda = true;
			i++;
			continue;
		}
		if (m.repeat_backward && !jumped)
		{
			int times = m.repeat_times > 1 ? m.repeat_times : 2;
			if (passes[i] < times - 1)
			{
				passes[i]++;
				pass++;
				i = start;
				continue;
			}
			passes[i] = 0;
			pass = 1;
			start = i + 1;
		}
		if ((m.da_capo || m.dal_segno) && !jumped)
		{
			jumped = true;
			if (m.da_capo)
			{
				i = 0;
			}
			else
			{
				i = 0;
				for (int k = 0; k < n; k++)
				{
					if (self.measures[k].segno) { i = k; break; }
				}
			}
			continue;
		}
		i++;
	}
	return order;
}

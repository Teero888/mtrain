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

<* Accidental as printed (MusicXML <accidental>); NONE = none printed (or not known, e.g. MIDI). *>
enum Accidental : char
{
	NONE,
	SHARP,
	FLAT,
	NATURAL,
	DOUBLE_SHARP,
	DOUBLE_FLAT,
	NATURAL_SHARP,
	NATURAL_FLAT,
}

<* Stem direction from the file (D128 hints); AUTO = the engraver decides. *>
enum StemDir : char
{
	AUTO,
	UP,
	DOWN,
	NONE, // no stem drawn
}

<* One beam level of a note (MusicXML <beam number="n">). *>
enum BeamState : char
{
	NONE,
	BEGIN,
	CONTINUE,
	END,
	FORWARD_HOOK,
	BACKWARD_HOOK,
}

const int MAX_BEAMS = 6;

enum ClefSign : char
{
	G,
	F,
	C,
	PERCUSSION,
}

<* A clef from tick on (the clef at tick 0 is the initial clef). *>
struct ClefChange
{
	long tick;
	char staff;          // 1-based
	ClefSign sign;
	char line;           // staff line from the bottom (G clef: 2, F clef: 4, C clef: 3)
	ichar octave_change; // -1 = 8vb, 1 = 8va
}

<* Barline at the end of a measure. *>
enum BarStyle : char
{
	REGULAR,
	DOUBLE,      // light-light
	FINAL,       // light-heavy
	HEAVY_LIGHT,
	HEAVY,
	DASHED,
	NONE,
}

// Ornament / articulation bits (D33 notation v1).
const uint ORN_TRILL = 1 << 0;
const uint ORN_TURN = 1 << 1;
const uint ORN_INVERTED_TURN = 1 << 2;
const uint ORN_MORDENT = 1 << 3;
const uint ORN_INVERTED_MORDENT = 1 << 4;
const uint ORN_ARPEGGIO = 1 << 5;
const uint ORN_TREMOLO = 1 << 6;
const uint ORN_DELAYED_TURN = 1 << 7;          // a turn after the note (between it and the next)
const uint ORN_INVERTED_DELAYED_TURN = 1 << 8;
const uint ORN_ARPEGGIO_DOWN = 1 << 9;         // with ORN_ARPEGGIO: rolled from the top (arrow down)
const uint ORN_ARPEGGIO_UP = 1 << 10;          // with ORN_ARPEGGIO: an arrow up is printed
const uint ORN_NON_ARPEGGIO = 1 << 11;         // a bracket: struck together, not rolled
const uint ART_STACCATO = 1 << 0;
const uint ART_STACCATISSIMO = 1 << 1;
const uint ART_ACCENT = 1 << 2;
const uint ART_TENUTO = 1 << 3;
const uint ART_MARCATO = 1 << 4;
const uint ART_FERMATA = 1 << 5;
const uint ART_STRESS = 1 << 6;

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
	bool grace_slash;   // acciaccatura (slashed): played just before the beat (D163)
	bool grace_after;   // after its main note (at the end of a measure or voice), not before the next one
	char grace_order;   // position in its group of grace notes (notes of a grace chord share it)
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
	char tremolo;            // tremolo strokes (1-4), 0 = none
	char tremolo_type;       // 0 = on one note, 1 = first / 2 = second note of a two-note tremolo
	Accidental orn_acc_above; // accidental printed with an ornament for its upper note (trill, turn, mordent)
	Accidental orn_acc_below; // ... for its lower note
	char arpeggio_number;     // MusicXML arpeggiate number: notes of one arpeggio across staves share it
	int id;                   // index in Score.notes (kept up to date by sort(), so slurs can refer to notes)
	int measure;        // index into Score.measures
	// Notation hints from the file (D128); zero for MIDI imports.
	Accidental accidental;   // printed accidental
	bool accidental_cautionary;
	StemDir stem;
	BeamState[MAX_BEAMS] beams; // level 1..MAX_BEAMS
	bool tuplet_start;
	bool tuplet_stop;
	char tuplet_bracket;     // 0 = engraver decides, 1 = bracket, 2 = no bracket
	// D151: when and how long the note is played in the file. MusicXML: the written tick/duration. Converted
	// MIDI: the original timing on the first piece of a tied chain, perf_duration 0 on the continuations.
	long perf_tick;
	long perf_duration;
}

struct Rest
{
	long tick;
	long duration;
	char staff;
	char voice;
	NoteType type;
	char dots;
	bool whole_measure;      // MusicXML <rest measure="yes"/>
	bool has_position;       // display-step/octave given (where voices put their rests)
	char display_step;       // 0..6
	char display_octave;
	char tuplet_actual;
	char tuplet_normal;
	bool tuplet_start;
	bool tuplet_stop;
	bool fermata;
	int measure;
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
	bool new_key;         // the file sets a key in this measure (printed even if unchanged)
	bool new_time;
	char time_symbol;     // 0 = numbers, 'c' = common time, '|' = cut time
	BarStyle bar_style;   // barline at the end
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

<* D192: a controller a MIDI file sets for its sound: volume (7, 11), pan (10), reverb (91). *>
struct ControlChange
{
	long tick;
	char controller;
	char value;
	int seq; // order in the file, for changes at the same tick
}

const char[4] FILE_CONTROLLERS = { 7, 10, 11, 91 };
const char[4] CONTROLLER_DEFAULTS = { 100, 64, 127, 0 }; // FluidSynth's own: volume 100, centre, full expression, no reverb

<* Whether a MIDI file's controller is one mtrain plays (D192). *>
fn bool is_file_controller(int c) => c == 7 || c == 10 || c == 11 || c == 91;

<* A slur between two notes (indices into Score.notes). *>
struct Slur
{
	int from;
	int to;
	char placement; // 0 = the engraver decides, 1 = above, 2 = below (file hint, D128)
}

enum DirKind : char
{
	DYNAMIC,   // text = letters as printed ("pp", "sfz", "fp")
	WORDS,     // expression / tempo text
	METRONOME, // beat_unit (+ dots) = per_minute
}

<* Text style of words, as the file asks (D150: Edwin roman / italic / bold). *>
const char WORDS_ITALIC = 1;
const char WORDS_BOLD = 2;

<* Something written at a point of a staff: dynamics, words, metronome marks. *>
struct Direction
{
	long tick;
	int measure;
	char staff;
	char placement;  // 0 = default, 1 = above, 2 = below
	DirKind kind;
	String text;     // owned
	char style;      // WORDS_ITALIC | WORDS_BOLD
	bool tempo;      // words that set the tempo (they come with a tempo sound or metronome mark)
	NoteType beat_unit;
	char beat_dots;
	float per_minute;
	int velocity;    // DYNAMIC: the file's own playback level (<sound dynamics>), -1 = from the letters
}

enum SpanKind : char
{
	CRESCENDO,
	DIMINUENDO,
	OTTAVA,     // shift: notes are printed `shift` octaves lower (8va = 1, 15ma = 2) or higher (8vb = -1)
	TRILL_LINE, // wavy line after a trill sign
}

<* A line over a stretch of time on a staff. *>
struct Span
{
	SpanKind kind;
	long tick;
	long end;       // exclusive
	char staff;
	char placement; // 0 = default, 1 = above, 2 = below
	ichar shift;
	char number;    // MusicXML number (how the file matched start and stop)
}

enum PedalMarkKind : char
{
	START,
	STOP,
	CHANGE,
}

<* A printed pedal mark (D166); the sound comes from Score.pedals. *>
struct PedalMark
{
	long tick;
	int measure;  // the measure it is written in (a release at a measure's end shows before its barline)
	char staff;
	PedalMarkKind kind;
	bool line;   // drawn as a line (with hooks / notches)
	bool sign;   // drawn as Ped. / ✱
}

<* How a part (an instrument of a MIDI file) is used: played by you on the sheet, played along, or left out. *>
enum PartMode : char (String key)
{
	PLAY { "play" },
	LISTEN { "listen" },
	MUTED { "muted" },
}

<* One instrument of a MIDI file: the notes of one track on one channel. *>
struct Part
{
	int track;
	char channel;   // 0-15 (9: drums)
	char program;   // General MIDI program at its first note
	int notes;
	char lo;
	char hi;
	String name;    // the track's name (owned; often not an instrument's)
	PartMode mode;
}

fn bool Part.drums(&self) => self.channel == 9;

<* A note of a part played along (PartMode.LISTEN): it sounds, but is not on the sheet. *>
struct BackingNote
{
	long tick;
	long duration;
	char midi;
	char velocity;
	char channel;   // the file's (0-15)
}

enum BackingKind : char
{
	PROGRAM, // a = program
	CONTROL, // a = controller, b = value
	BEND,    // a = low 7 bits, b = high 7 bits
}

<* A program, controller or pitch bend change of a channel played along. *>
struct BackingEvent
{
	long tick;
	char channel;
	BackingKind kind;
	char a;
	char b;
	int seq; // order in the file, for changes at the same tick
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
	List{ControlChange} controls; // D192: from MIDI files
	List{Rest} rests;
	List{ClefChange} clefs;
	List{Slur} slurs;
	List{Direction} directions;
	List{Span} spans;
	List{PedalMark} pedal_marks;
	char staves;          // 2 for piano
	bool has_accidentals; // the file prints its own accidentals (MusicXML); else the engraver computes them
	bool has_beams;       // the file gives beam groups
	bool has_stems;       // the file gives stem directions
	float loose_beats;    // converted MIDI: share of beats needing very fine grids or fitting none (D155)
	// MIDI files with more than one instrument: their parts, and what the parts played along sound.
	List{Part} parts;
	List{BackingNote} backing;        // sorted by tick
	List{BackingEvent} backing_events; // sorted by tick, then seq
}

<* D365: what each part does, for a piece's setup: "play,listen,muted" ("" when the piece has one part or none). *>
fn String Score.parts_setup(&self, Allocator allocator)
{
	if (self.parts.len() < 2) return "".copy(allocator);
	DString out;
	out.init(allocator);
	foreach (i, &p : self.parts)
	{
		if (i) out.append(",");
		out.append(p.mode.key);
	}
	return out.str_view();
}

<*
 D365: a MIDI file of more than one instrument: parts other than piano-family ones (drums too). A piano piece
 written on several tracks has nothing to choose: its parts are all played, as before.
*>
fn bool Score.has_instruments(&self)
{
	if (self.parts.len() < 2) return false;
	foreach (&p : self.parts) if (p.drums() || !gm_keyboard(p.program)) return true;
	return false;
}

<* D365: the parts played along, as the backing has them. *>
fn bool Score.has_backing(&self) => self.backing.len() > 0;

<* D155: a free performance (no beat grid in the file): the converted notation is only approximate. *>
const float LOOSE_PERFORMANCE = 0.4f;

fn bool Score.approximate_notation(&self) => self.source == MIDI && self.loose_beats >= LOOSE_PERFORMANCE;

fn void Score.init(&self, SourceFormat source, int ppq)
{
	*self = { .source = source, .ppq = ppq };
	self.notes.init(mem);
	self.measures.init(mem);
	self.tempos.init(mem);
	self.pedals.init(mem);
	self.controls.init(mem);
	self.rests.init(mem);
	self.clefs.init(mem);
	self.slurs.init(mem);
	self.directions.init(mem);
	self.spans.init(mem);
	self.pedal_marks.init(mem);
	self.parts.init(mem);
	self.backing.init(mem);
	self.backing_events.init(mem);
	self.staves = 2;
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
	self.controls.free();
	self.rests.free();
	self.clefs.free();
	self.slurs.free();
	foreach (&d : self.directions) free(d.text);
	self.directions.free();
	self.spans.free();
	self.pedal_marks.free();
	foreach (&pt : self.parts) free(pt.name);
	self.parts.free();
	self.backing.free();
	self.backing_events.free();
	free(self.title);
	free(self.composer);
}

<* The title as UTF-8 (text in an older encoding is converted, see text.c3). *>
fn void Score.set_title(&self, String s)
{
	free(self.title);
	self.title = text_to_utf8(s.trim(), mem);
}

fn void Score.set_composer(&self, String s)
{
	free(self.composer);
	self.composer = text_to_utf8(s.trim(), mem);
}

<*
 By onset; at one onset grace notes first (in their written order), then by pitch. Grace notes after their main
 note carry the onset where the next note starts, but come before what starts there.
*>
fn int compare_notes(Note* a, Note* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	if (a.grace_after != b.grace_after) return a.grace_after ? -1 : 1;
	if (a.grace != b.grace) return a.grace ? -1 : 1;
	if (a.grace && a.grace_order != b.grace_order) return (int)a.grace_order - (int)b.grace_order;
	if (a.grace && a.voice != b.voice) return (int)a.voice - (int)b.voice;
	if (a.midi != b.midi) return (int)a.midi - (int)b.midi;
	return a.id - b.id; // keeps the order stable for notes on one key (two voices)
}

fn int compare_tempo(TempoChange* a, TempoChange* b) @private => a.tick < b.tick ? -1 : (a.tick > b.tick ? 1 : 0);
fn int compare_direction(Direction* a, Direction* b) @private => a.tick < b.tick ? -1 : (a.tick > b.tick ? 1 : (int)a.staff - (int)b.staff);
fn int compare_span(Span* a, Span* b) @private => a.tick < b.tick ? -1 : (a.tick > b.tick ? 1 : (int)a.kind - (int)b.kind);
<* At one tick a release comes before a press (the previous run ends, a new one starts). *>
fn int compare_pedal_mark(PedalMark* a, PedalMark* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	const int[3] ORDER = { 2, 0, 1 }; // START, STOP, CHANGE
	return ORDER[a.kind.ordinal] - ORDER[b.kind.ordinal];
}
fn int compare_rest(Rest* a, Rest* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	if (a.staff != b.staff) return (int)a.staff - (int)b.staff;
	return (int)a.voice - (int)b.voice;
}
fn int compare_clef(ClefChange* a, ClefChange* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	return (int)a.staff - (int)b.staff;
}
<* Same tick: releases before presses (a "change" is up then down). Must be a consistent ordering. *>
fn int compare_pedal(PedalEvent* a, PedalEvent* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	if (a.down == b.down) return 0;
	return a.down ? 1 : -1;
}

<*
 Sorts notes by onset (grace notes first, then by pitch), tempos, pedal events and the other lists by tick.
 Slurs follow their notes: Note.id is the note's index before sorting (importers set it) and after.
*>
fn void Score.sort(&self)
{
	sz n = self.notes.len();
	foreach (i, &note : self.notes) note.id = (int)i;
	sort::quicksort(self.notes.array_view(), &compare_notes);
	if (self.slurs.len())
	{
		int[] at = mem::new_array(int, n);
		defer free(at);
		foreach (i, &note : self.notes) at[note.id] = (int)i;
		foreach (&sl : self.slurs)
		{
			if (sl.from >= 0 && sl.from < n) sl.from = at[sl.from];
			if (sl.to >= 0 && sl.to < n) sl.to = at[sl.to];
		}
	}
	foreach (i, &note : self.notes) note.id = (int)i;
	sort::quicksort(self.directions.array_view(), &compare_direction);
	sort::quicksort(self.spans.array_view(), &compare_span);
	sort::quicksort(self.pedal_marks.array_view(), &compare_pedal_mark);
	sort::quicksort(self.tempos.array_view(), &compare_tempo);
	sort::quicksort(self.pedals.array_view(), &compare_pedal);
	sort::quicksort(self.controls.array_view(), fn int(ControlChange* a, ControlChange* b) => a.tick != b.tick ? (a.tick < b.tick ? -1 : 1) : (a.seq < b.seq ? -1 : (a.seq > b.seq ? 1 : 0)));
	sort::quicksort(self.rests.array_view(), &compare_rest);
	sort::quicksort(self.clefs.array_view(), &compare_clef);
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

<* Notes played by a hand (continuations of tied notes don't count). *>
fn int Score.count_hand(&self, Hand h)
{
	int c = 0;
	foreach (&n : self.notes) if (n.hand == h && !n.tie_stop) c++;
	return c;
}

<* A converted continuation piece of a tied note: its sound belongs to the chain's first piece (D151). *>
fn bool Note.is_continuation(&self) => self.tie_stop && self.perf_duration == 0;

<* Notes played (continuations of tied notes don't count). *>
fn int Score.played_count(&self)
{
	int c = 0;
	foreach (&n : self.notes) if (!n.tie_stop) c++;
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
	// Grace notes after a measure's last note belong to it, although they sit where the next one starts.
	foreach (&n : self.notes) n.measure = math::max(self.measure_at(n.grace_after ? n.tick - 1 : n.tick), 0);
	foreach (&r : self.rests) r.measure = math::max(self.measure_at(r.tick), 0);
	foreach (&d : self.directions) d.measure = math::max(self.measure_at(d.tick), 0);
}

<* The clef of a staff at a tick (the last change at or before it); G clef / F clef by default. *>
fn ClefChange Score.clef_at(&self, int staff, long tick)
{
	ClefChange c = staff <= 1 ? { .staff = 1, .sign = G, .line = 2 } : { .staff = (char)staff, .sign = F, .line = 4 };
	foreach (&cc : self.clefs)
	{
		if (cc.tick > tick) break;
		if (cc.staff == staff) c = *cc;
	}
	return c;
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
					p.perf_duration += n.perf_duration;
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

const String[12] PITCH_NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

<* "C4" for 60 (middle C), sharps for the black keys. *>
fn String note_name(int midi, Allocator allocator) => string::format(allocator, "%s%d", PITCH_NAMES[(midi % 12 + 12) % 12], midi / 12 - 1);

faultdef BAD_NOTE_NAME;

<* The MIDI note of a name like "C4", "f#2", "Bb0" or "C-1" (middle C = C4). *>
fn int? parse_note_name(String s)
{
	s = s.trim();
	if (s.len < 2) return BAD_NOTE_NAME~;
	const int[7] LETTER_SEMI = { 9, 11, 0, 2, 4, 5, 7 }; // A B C D E F G
	char c = s[0] | 0x20;
	if (c < 'a' || c > 'g') return BAD_NOTE_NAME~;
	int pc = LETTER_SEMI[c - 'a'];
	sz i = 1;
	while (i < s.len && (s[i] == '#' || s[i] == 'b'))
	{
		pc += s[i] == '#' ? 1 : -1;
		i++;
	}
	int octave = s[i..].to_int()!;
	int midi = (octave + 1) * 12 + pc;
	if (midi < 0 || midi > 127) return BAD_NOTE_NAME~;
	return midi;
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

// ---------------------------------------------------------------------------------------------
// Ornament pitches (D162, D163)

fn int alter_of(Accidental a)
{
	switch (a)
	{
		case SHARP: case NATURAL_SHARP: return 1;
		case FLAT: case NATURAL_FLAT: return -1;
		case DOUBLE_SHARP: return 2;
		case DOUBLE_FLAT: return -2;
		default: return 0;
	}
}

<* How a key signature alters a diatonic step (0..6 = C..B). *>
fn int key_alter(KeySig key, int step)
{
	const int[7] SHARP_ORDER = { 3, 0, 4, 1, 5, 2, 6 }; // F C G D A E B
	int f = key.fifths;
	for (int i = 0; i < math::abs(f) && i < 7; i++)
	{
		int s = f > 0 ? SHARP_ORDER[i] : SHARP_ORDER[6 - i];
		if (s == step) return f > 0 ? 1 : -1;
	}
	return 0;
}

<*
 MIDI note of the step above (upper) or below a written note, for trills, turns and mordents: with the accidental
 printed with the ornament, else as an earlier note on that step in the measure (same staff) has it, else as the
 key signature has it.
*>
fn int Score.ornament_neighbour(&self, int ni, bool upper)
{
	Note* n = &self.notes[ni];
	int d = (int)n.octave * 7 + n.step + (upper ? 1 : -1);
	int step = (d % 7 + 7) % 7;
	int octave = (d - step) / 7;
	Accidental a = upper ? n.orn_acc_above : n.orn_acc_below;
	int alter;
	if (a != NONE)
	{
		alter = alter_of(a);
	}
	else
	{
		Measure* m = n.measure >= 0 && n.measure < self.measures.len() ? &self.measures[n.measure] : null;
		alter = m ? key_alter(m.key, step) : 0;
		if (m)
		{
			foreach (&o : self.notes)
			{
				if (o.tick >= n.tick) break;
				if (o.tick < m.tick || o.staff != n.staff || o.step != step || o.octave != octave) continue;
				alter = o.alter;
			}
		}
	}
	return math::clamp(pitch_to_midi(step, alter, octave), 0, 127);
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Own engraver (D09) for the horizontal scroll view (D125): one long system in playing order with repeats
 written out (D39). Uses the file's notation hints (beams, stem directions, printed accidentals, voices) and
 computes all positions itself (D128). Units are staff spaces, y down, staff 1 top line at y = 0.

 Per measure (in playing order): notes are grouped into chords (same tick, staff and voice), chords and
 rests into columns (same tick). Each column gets its width from its duration (square-root spacing) and
 from what sticks out left (accidentals, shifted noteheads) and right (noteheads, dots, flags). Then noteheads,
 ledger lines, accidentals, dots, stems, flags, beams, rests, ties, tuplets, barlines, signatures and voltas
 are emitted.
*>
module mtrain::engrave;
import mtrain::score;
import std::math, std::collections::list, std::sort;

// Layout values follow MuseScore's defaults (D143), measured from its SVG/MusicXML output of the same piece.
const float STAFF_GAP = 6.5;       // between the bottom line of a staff and the top line of the next (minimum)
const float STAFF_CLEARANCE = 0.5; // autoplace: what hangs below a staff keeps this far from what rises above the next
const float SPACE_QUARTER = 4.75;  // ideal space after a quarter note ...
const float SPACE_EXPONENT = 0.6;  // ... times (length in quarters)^0.6 (x1.5 per doubling)
const float MIN_SPACE = 2.2;       // shortest notes still get this much
const float COLUMN_PAD = 0.5;      // minimum gap between the right extent of a column and the next one's left
const float MEASURE_PAD = 1.3;     // barline to the first note
const float BAR_PAD = 1.5;         // last note's right extent to the barline
const float HEADER_PAD = 1.75;     // opening signatures to the first note
const float STEM_LENGTH = 3.5;
const float BEAM_MIN_STEM = 2.6;   // shortest stem under a single beam
const float BEAM_MAX_RISE = 1.0;   // steepest a beam may rise over its whole length
const float HOOK_LENGTH = 1.1;
const float ACC_GAP = 0.25;        // accidental to notehead
const float ACC_ACC_GAP = 0.22;    // between accidental columns
const float DOT_GAP = 0.5;         // notehead to the first dot
const float DOT_DOT = 0.65;        // dot to dot
// Text (D150, Edwin; sizes are em in staff spaces, MuseScore's 10/11 pt at its 1.75 mm staff space).
const float NUMBER_SIZE = 2.0;     // bar numbers (italic), baseline 1.9 above the top staff
const float TUPLET_SIZE = 2.0;     // tuplet numbers (italic)
const float TEXT_SIZE = 2.2;       // volta numbers (roman), D.C. / D.S. / Fine / To Coda (italic)
const float VOLTA_Y = -6.2;        // volta line, above the bar numbers
const float VOLTA_HOOK = 1.9;
const float REST_CLEAR = 0.3;      // a rest keeps this far from the symbols of other voices (MuseScore-like)
const float GRACE_SCALE = 0.7;     // grace notes are drawn at 70 % (MuseScore)
const float GRACE_GAP = 0.3;       // between grace notes
const float GRACE_MAIN_GAP = 0.45; // last grace note to its main note (or what sticks out left of it)
const float ARPEGGIO_W = 1.1;      // room an arpeggio takes left of its chord

struct EngraveOptions
{
	bool measure_numbers;
	bool hide_fingering;  // D168: Settings "Show fingering" off
	bool no_time;         // no time signature at the start (sight-reading prompts, D303)
	float staff_distance; // top line to top line; 0 = automatic (STAFF_GAP, widened so nothing collides)
}

struct Chord
{
	int start;      // into Engraver.cn (notes sorted top to bottom)
	int count;
	long tick;
	int col;
	char staff;     // 1-based
	char voice;
	NoteType type;
	char dots;
	int flags;      // number of beams/flags by note value
	bool stemless;
	bool up;
	float x;
	float head_w;
	float stem_x;
	float stem_base;
	float stem_tip;
	int group;      // beam group, -1 none
	BeamState[score::MAX_BEAMS] beams;
	bool tup_start;
	bool tup_stop;
	char tup_actual;
	char tup_bracket;
	int first_note; // a note index (for tuplet/tie bookkeeping)
	bool grace;
	bool grace_after;
	char grace_order;
	bool slash;     // acciaccatura
	float scale;    // 1, GRACE_SCALE for grace notes
	bool cross;     // drawn on the staff of the other hand (D165): its beams may cross the staves
	uint arpeggio;  // ORN_ARPEGGIO / ORN_NON_ARPEGGIO bits of its notes
	char arp_number;
	int anchor;     // grace notes after a note: the chord they follow
	bool cross_beam; // its beam runs between the staves (stem and beam belong to the whole system)
	float gw;       // grace chords: width (accidentals, notehead, flag)
	float gl;       // grace chords: what sticks out left of x (accidentals)
}

struct RestItem
{
	int rest;
	int col;
	Sym sym;
	float y;
	char staff;
	char voice;
	bool whole_measure;
	char dots;
	bool tup_start;
	bool tup_stop;
	char tup_actual;
}

struct Col
{
	long tick;
	float x;
	float left;   // extent to the left of x
	float right;  // extent to the right of x
	float pre;    // extra space before (mid-measure clef changes)
	float grace;  // room for grace notes before it
	float after;  // room taken on the right by grace notes after its notes
}

struct NoteInfo
{
	float y;
	ichar disp;     // -1 left of the stem side, 0 normal, 1 right
	float acc_x;    // accidental origin relative to the chord x (if acc)
	bool has_acc;
	Sym acc;
	bool cautionary;
}

struct TieOcc
{
	int note;
	float x;
	float y;
	float head_w;
	bool up_stem;
	bool upper_half; // in the upper half of its chord
	int chord_size;
	char staff;
}

struct Engraver
{
	Score* s;
	Engraving* out;
	EngraveOptions opt;
	ClefChange[4] clef;
	KeySig key;
	TimeSig time;
	char time_symbol;
	// Scratch for one measure
	List{int} cn;          // chord note indices
	List{NoteInfo} ni;     // parallel to cn
	List{Chord} chords;
	List{RestItem} rests;
	List{Col} cols;
	ichar[128][4] alter;   // computed accidentals: [staff][diatonic step] (C3 reads array types left to right)
	bool[4] multi;         // staves with several voices in the current measure
	List{TieOcc} ties;     // tie starts waiting for their end
	int volta_start;       // measure box index where the current volta bracket started (-1 none)
	int cur_measure;       // D186: the measure (index into Score.measures) whose signatures and barline are drawn
	// Kept for the marks drawn after all measures (lines.c3)
	List{NotePos} occ;     // every drawn note, in drawing order
	List{sz} box_items;    // first item index of each measure box
	List{TrillOcc} trills; // trill signs, for their wavy lines
	List{OuterMark} outer; // accents, ornaments and fermatas, placed after the slurs (lines.c3)
	Skyline[4] sky;        // lines.c3
	int sky_bins;
}

fn void Engraver.init(&self, Score* s, Engraving* out, EngraveOptions opt)
{
	*self = { .s = s, .out = out, .opt = opt, .volta_start = -1 };
	self.cn.init(mem);
	self.ni.init(mem);
	self.chords.init(mem);
	self.rests.init(mem);
	self.cols.init(mem);
	self.ties.init(mem);
	self.occ.init(mem);
	self.box_items.init(mem);
	self.trills.init(mem);
	self.outer.init(mem);
}

fn void Engraver.free(&self)
{
	self.cn.free();
	self.ni.free();
	self.chords.free();
	self.rests.free();
	self.cols.free();
	self.ties.free();
	self.occ.free();
	self.box_items.free();
	self.trills.free();
	self.outer.free();
}

<*
 Engraves the whole score into out (which is initialised here; free it with out.free()). With an automatic staff
 distance the score is engraved twice: the first pass measures how far the staves must be apart (like
 MuseScore's autoplace, one distance for the whole system).
*>
fn void engrave(Engraving* out, Score* s, EngraveOptions opt = {})
{
	if (opt.staff_distance <= 0 && s.staves > 1)
	{
		EngraveOptions first = opt;
		first.staff_distance = 4 + STAFF_GAP;
		engrave(out, s, first);
		float need = out.needed_staff_distance(STAFF_CLEARANCE);
		out.free();
		opt.staff_distance = math::max(4 + STAFF_GAP, need);
	}
	if (opt.staff_distance <= 0) opt.staff_distance = 4 + STAFF_GAP;
	out.init();
	out.staves = math::clamp((int)s.staves, 1, 4);
	for (int i = 0; i < 4; i++) out.staff_y[i] = (float)i * opt.staff_distance;
	if (s.measures.len() == 0)
	{
		out.finish();
		return;
	}
	Engraver e;
	e.init(s, out, opt);
	defer e.free();
	e.run();
	out.finish();
}

fn float Engraver.staff_top(&self, int staff) => self.out.staff_y[math::clamp(staff, 1, self.out.staves) - 1];
fn float Engraver.system_bottom(&self) => self.out.staff_y[self.out.staves - 1] + 4;

fn void Engraver.run(&self)
{
	Score* s = self.s;
	Engraving* out = self.out;
	for (int i = 0; i < out.staves; i++) self.clef[i] = s.clef_at(i + 1, 0);
	self.key = s.measures[0].key;
	self.time = s.measures[0].time;
	self.time_symbol = s.measures[0].time_symbol;
	self.cur_measure = 0;
	float x = self.line_start();
	List{int} order = s.play_order(mem);
	defer order.free();
	long play_tick = 0;
	foreach (k, mi : order)
	{
		Measure* m = &s.measures[mi];
		self.cur_measure = mi;
		if (k > 0)
		{
			// Signature changes (also when a repeat jumps back to a different key/time).
			KeySig old_key = self.key;
			if (m.key.fifths != self.key.fifths || (m.new_key && mi > 0 && order[k - 1] != mi - 1))
			{
				self.key = m.key;
				x = self.key_signature(x + 0.4f, old_key, self.key) + 0.4f;
			}
			if (m.time.beats != self.time.beats || m.time.beat_type != self.time.beat_type || m.time_symbol != self.time_symbol)
			{
				self.time = m.time;
				self.time_symbol = m.time_symbol;
				x = self.time_signature(x + 0.4f, self.time, self.time_symbol) + 0.4f;
			}
			// Clefs: changes at the start of this measure, or a jump back to a different clef.
			int changed = 0; // bit per staff
			for (int st = 1; st <= out.staves; st++)
			{
				ClefChange c = s.clef_at(st, m.tick);
				if (!same_clef(c, self.clef[st - 1]))
				{
					self.clef[st - 1] = c;
					changed |= 1 << (st - 1);
				}
			}
			if (changed) x = self.clefs(x + 0.4f, true, changed) + 0.4f;
		}
		bool next_repeat_forward = k + 1 < order.len() && s.measures[order[k + 1]].repeat_forward;
		long next_tick = k + 1 < order.len() ? s.measures[order[k + 1]].tick : -1;
		x = self.measure(mi, play_tick, x, k == 0, k + 1 == order.len(), next_repeat_forward, next_tick);
		play_tick += m.length;
	}
	self.close_volta(x);
	// Ties still open at the end of the piece get a short stub.
	foreach (t : self.ties) self.draw_tie(t, t.x + t.head_w + 2.0f, t.y);
	out.width = x + 1;
	out.columns.push({ play_tick, x });
	// Slurs, lines and text placed around what is drawn (lines.c3).
	self.late_marks();
}

<* The start of a line: brace and system line, then the current clefs, key and time signature. Returns where the
   first bar starts (its left barline). *>
fn float Engraver.line_start(&self)
{
	Engraving* out = self.out;
	float bottom = self.system_bottom();
	out.cur_staff = 0;
	out.cur_voice = 0;
	out.tag(BRACE);
	if (out.staves > 1) out.glyph(BRACE, -1.0f, bottom, -1, bottom / 4);
	out.tag(SYSTEM_LINE);
	out.bar(0, 0, 0, bottom, THIN_BARLINE_THICKNESS);
	float x = 0.8f;
	x = self.clefs(x, false) + 1.0f;
	x = self.key_signature(x, {}, self.key) + 1.0f;
	if (self.opt.no_time) return x + HEADER_PAD - MEASURE_PAD;
	return self.time_signature(x, self.time, self.time_symbol) + HEADER_PAD - MEASURE_PAD;
}

<*
 D246: a line starting at measure `mi` (a segment played from the middle of a piece): the brace, the clefs, key
 signature and time signature in force there (no time signature with opt.no_time), in `out` (initialised here; free
 it with out.free()), on the staves of `like`. Its width is where the line's first bar starts: draw it that far left
 of the bar's left barline. Also the clef and key kept at the left of sight-reading's scrolling row (D374).
*>
fn void engrave_line_start(Engraving* out, Score* s, Engraving* like, int mi, EngraveOptions opt = {})
{
	out.init();
	out.staves = like.staves;
	out.staff_y = like.staff_y;
	if (mi < 0 || mi >= (int)s.measures.len())
	{
		out.finish();
		return;
	}
	Engraver e;
	e.init(s, out, opt);
	defer e.free();
	Measure* m = &s.measures[mi];
	for (int i = 0; i < out.staves; i++) e.clef[i] = s.clef_at(i + 1, m.tick);
	e.key = m.key;
	e.time = m.time;
	e.time_symbol = m.time_symbol;
	e.cur_measure = mi;
	out.width = e.line_start();
	out.finish();
}

fn bool same_clef(ClefChange a, ClefChange b) => a.sign == b.sign && a.line == b.line && a.octave_change == b.octave_change;

// ---------------------------------------------------------------------------------------------
// Pitch positions

<* Staff position (y relative to the staff's top line) of a written pitch under a clef. *>
fn float clef_y(ClefChange c, int step, int octave)
{
	int d = octave * 7 + step;
	int ref_d;
	switch (c.sign)
	{
		case G: ref_d = 4 * 7 + 4; // G4
		case F: ref_d = 3 * 7 + 3; // F3
		default: ref_d = 4 * 7 + 0; // C4 (also used for percussion)
	}
	ref_d += 7 * c.octave_change;
	float ref_y = (float)(5 - c.line);
	return ref_y - (float)(d - ref_d) * 0.5f;
}

fn float Engraver.note_y(&self, Note* n)
{
	int octave = (int)n.octave - self.ottava_shift(n.staff, n.tick);
	return self.staff_top(n.staff) + clef_y(self.clef_for(n.staff, n.tick), n.step, octave);
}

<* Octaves the notes of a staff are printed lower (8va: 1) or higher (8vb: -1) at a tick. *>
fn int Engraver.ottava_shift(&self, int staff, long tick)
{
	foreach (&sp : self.s.spans)
	{
		if (sp.tick > tick) break;
		if (sp.kind == OTTAVA && sp.staff == staff && tick < sp.end) return sp.shift;
	}
	return 0;
}

<* A grace chord or note belongs to this chord (same onset, staff and voice; grace notes by their place in the group). *>
fn bool chord_takes(Chord* c, Note* n)
{
	if (c.tick != n.tick || c.staff != math::max(n.staff, (char)1) || c.voice != n.voice || c.grace != n.grace) return false;
	return !n.grace || (c.grace_order == n.grace_order && c.grace_after == n.grace_after);
}

<* D165: a note drawn on the staff of the other hand. *>
fn bool is_cross(Note* n) => (n.staff <= 1) != (n.hand == RIGHT);

<* The clef in force for a staff at a tick inside the measure being engraved (mid-measure changes included). *>
fn ClefChange Engraver.clef_for(&self, int staff, long tick) => self.s.clef_at(staff, tick);

fn Sym clef_sym(ClefChange c, bool change)
{
	switch (c.sign)
	{
		case G:
			if (change) return G_CLEF_CHANGE;
			if (c.octave_change < 0) return G_CLEF_8VB;
			if (c.octave_change > 0) return G_CLEF_8VA;
			return G_CLEF;
		case F:
			if (change) return F_CLEF_CHANGE;
			return c.octave_change < 0 ? F_CLEF_8VB : F_CLEF;
		case C: return change ? C_CLEF_CHANGE : C_CLEF;
		default: return PERCUSSION_CLEF;
	}
}

<* Draws the current clef of the staves in mask at x (smaller when it is a change). Returns the right edge. *>
fn float Engraver.clefs(&self, float x, bool change, int mask = 0xF)
{
	float w = 0;
	for (int st = 1; st <= self.out.staves; st++)
	{
		if (!(mask & (1 << (st - 1)))) continue;
		self.out.cur_staff = st;
		self.out.cur_voice = 0;
		self.out.tag(CLEF, self.cur_measure);
		ClefChange c = self.clef[st - 1];
		Sym g = clef_sym(c, change);
		// A clef's origin is on the line it marks.
		float y = self.staff_top(st) + (float)(5 - c.line);
		if (c.sign == PERCUSSION) y = self.staff_top(st) + 2;
		self.out.glyph(g, x, y);
		w = math::max(w, g.width());
	}
	return x + w;
}

<* Staff positions (treble clef) of the sharps and flats of key signatures, in order. *>
const int[7] SHARP_D = { 38, 35, 39, 36, 33, 37, 34 }; // F5 C5 G5 D5 A4 E5 B4
const int[7] FLAT_D = { 34, 37, 33, 36, 32, 35, 31 };  // B4 E5 A4 D5 G4 C5 F4

fn float key_offset(ClefChange c)
{
	switch (c.sign)
	{
		case F: return 1.0f + (float)(4 - c.line);
		case C: return 0.5f + (float)(3 - c.line);
		default: return (float)(2 - c.line);
	}
}

<* Key signature (with naturals cancelling the old one where needed). Returns the right edge. *>
fn float Engraver.key_signature(&self, float x, KeySig old, KeySig key)
{
	float right = x;
	for (int st = 1; st <= self.out.staves; st++)
	{
		self.out.cur_staff = st;
		self.out.cur_voice = 0;
		self.out.tag(KEY_SIG, self.cur_measure);
		float top = self.staff_top(st);
		float off = key_offset(self.clef[st - 1]);
		float cx = x;
		// Naturals for accidentals of the old key that the new key drops.
		int old_n = math::abs((int)old.fifths);
		int new_n = math::abs((int)key.fifths);
		bool same_kind = (old.fifths > 0) == (key.fifths > 0);
		int keep = same_kind ? new_n : 0;
		for (int i = keep; i < old_n; i++)
		{
			int d = old.fifths > 0 ? SHARP_D[i] : FLAT_D[i];
			self.out.glyph(ACCIDENTAL_NATURAL, cx, top + 3 - (float)(d - 32) * 0.5f + off);
			cx += Sym.ACCIDENTAL_NATURAL.width() + 0.15f;
		}
		if (old_n > keep && new_n > 0) cx += 0.4f;
		for (int i = 0; i < new_n; i++)
		{
			Sym g = key.fifths > 0 ? ACCIDENTAL_SHARP : ACCIDENTAL_FLAT;
			int d = key.fifths > 0 ? SHARP_D[i] : FLAT_D[i];
			self.out.glyph(g, cx, top + 3 - (float)(d - 32) * 0.5f + off);
			cx += g.width() + 0.1f;
		}
		right = math::max(right, cx);
	}
	return right;
}

const Sym[10] TIME_DIGITS = { TIME_SIG_0, TIME_SIG_1, TIME_SIG_2, TIME_SIG_3, TIME_SIG_4, TIME_SIG_5, TIME_SIG_6,
                              TIME_SIG_7, TIME_SIG_8, TIME_SIG_9 };

fn float digits_width(int n)
{
	float w = 0;
	if (n >= 10) w += TIME_DIGITS[(n / 10) % 10].width();
	return w + TIME_DIGITS[n % 10].width();
}

fn void Engraver.digits(&self, int n, float x, float y)
{
	if (n >= 10)
	{
		Sym t = TIME_DIGITS[(n / 10) % 10];
		self.out.glyph(t, x, y);
		x += t.width();
	}
	self.out.glyph(TIME_DIGITS[n % 10], x, y);
}

fn float Engraver.time_signature(&self, float x, TimeSig t, char symbol)
{
	float w = 0;
	for (int st = 1; st <= self.out.staves; st++)
	{
		self.out.cur_staff = st;
		self.out.cur_voice = 0;
		self.out.tag(TIME_SIG, self.cur_measure);
		float top = self.staff_top(st);
		if (symbol == 'c' || symbol == '|')
		{
			Sym g = symbol == 'c' ? TIME_SIG_COMMON : TIME_SIG_CUT;
			self.out.glyph(g, x, top + 2);
			w = g.width();
			continue;
		}
		float wn = digits_width(t.beats);
		float wd = digits_width(t.beat_type);
		w = math::max(wn, wd);
		self.digits(t.beats, x + (w - wn) / 2, top + 1);
		self.digits(t.beat_type, x + (w - wd) / 2, top + 3);
	}
	return x + w;
}

// ---------------------------------------------------------------------------------------------
// Note values

fn NoteType type_from_duration(long dur, int ppq, char* dots)
{
	*dots = 0;
	if (dur <= 0) return QUARTER;
	NoteType[9] types = { BREVE, WHOLE, HALF, QUARTER, EIGHTH, N16TH, N32ND, N64TH, N128TH };
	long[9] lens = { 8L * ppq, 4L * ppq, 2L * ppq, (long)ppq, ppq / 2, ppq / 4, ppq / 8, ppq / 16, ppq / 32 };
	for (int i = 0; i < 9; i++)
	{
		if (dur >= lens[i] * 3 / 2 && i > 0 && dur < lens[i] * 2)
		{
			*dots = 1;
			return types[i];
		}
		if (dur >= lens[i]) return types[i];
	}
	return N128TH;
}

fn int flag_count(NoteType t)
{
	switch (t)
	{
		case EIGHTH: return 1;
		case N16TH: return 2;
		case N32ND: return 3;
		case N64TH: return 4;
		case N128TH: return 5;
		case N256TH: return 6;
		default: return 0;
	}
}

fn Sym notehead(NoteType t)
{
	switch (t)
	{
		case MAXIMA: case LONG: case BREVE: return NOTEHEAD_DOUBLE_WHOLE;
		case WHOLE: return NOTEHEAD_WHOLE;
		case HALF: return NOTEHEAD_HALF;
		default: return NOTEHEAD_BLACK;
	}
}

fn Sym rest_sym(NoteType t)
{
	switch (t)
	{
		case MAXIMA: case LONG: case BREVE: return REST_DOUBLE_WHOLE;
		case WHOLE: return REST_WHOLE;
		case HALF: return REST_HALF;
		case QUARTER: return REST_QUARTER;
		case EIGHTH: return REST_8TH;
		case N16TH: return REST_16TH;
		case N32ND: return REST_32ND;
		case N64TH: return REST_64TH;
		default: return REST_128TH;
	}
}

fn Sym flag_sym(int n, bool up)
{
	switch (n)
	{
		case 1: return up ? FLAG_8TH_UP : FLAG_8TH_DOWN;
		case 2: return up ? FLAG_16TH_UP : FLAG_16TH_DOWN;
		case 3: return up ? FLAG_32ND_UP : FLAG_32ND_DOWN;
		case 4: return up ? FLAG_64TH_UP : FLAG_64TH_DOWN;
		default: return up ? FLAG_128TH_UP : FLAG_128TH_DOWN;
	}
}

fn Sym accidental_sym(Accidental a)
{
	switch (a)
	{
		case SHARP: return ACCIDENTAL_SHARP;
		case FLAT: return ACCIDENTAL_FLAT;
		case DOUBLE_SHARP: return ACCIDENTAL_DOUBLE_SHARP;
		case DOUBLE_FLAT: return ACCIDENTAL_DOUBLE_FLAT;
		case NATURAL_SHARP: return ACCIDENTAL_NATURAL_SHARP;
		case NATURAL_FLAT: return ACCIDENTAL_NATURAL_FLAT;
		default: return ACCIDENTAL_NATURAL;
	}
}

fn Accidental accidental_for_alter(int alter)
{
	switch (alter)
	{
		case 2: return DOUBLE_SHARP;
		case 1: return SHARP;
		case -1: return FLAT;
		case -2: return DOUBLE_FLAT;
		default: return NATURAL;
	}
}

// ---------------------------------------------------------------------------------------------
// One measure

<* Index of the first element with tick >= t in a list sorted by tick. *>
macro sz lower_bound(list, long t)
{
	sz lo = 0;
	sz hi = list.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (list[mid].tick < t) { lo = mid + 1; } else { hi = mid; }
	}
	return lo;
}

fn int Engraver.col_for(&self, long tick)
{
	foreach (i, c : self.cols) if (c.tick == tick) return (int)i;
	self.cols.push({ .tick = tick });
	return (int)self.cols.len() - 1;
}

fn int compare_cols(Col* a, Col* b) @private => a.tick < b.tick ? -1 : (a.tick > b.tick ? 1 : 0);

<*
 Lays out measure mi starting at x; returns the x after its barline. next_tick is where the next measure in
 playing order starts (-1 = none): a clef change there is drawn before this barline, as MuseScore does.
*>
fn float Engraver.measure(&self, int mi, long play_tick, float x, bool first, bool last, bool next_repeat_forward,
                          long next_tick = -1)
{
	Score* s = self.s;
	Engraving* out = self.out;
	Measure* m = &s.measures[mi];
	long end = m.tick + m.length;
	self.box_items.push(out.items.len());
	self.cn.clear();
	self.ni.clear();
	self.chords.clear();
	self.rests.clear();
	self.cols.clear();
	float bottom = self.system_bottom();
	int box = (int)out.measures.len();
	sz first_item = out.items.len();
	out.measures.push({ .measure = mi, .play_tick = play_tick, .length = m.length, .x = x });

	// Repeat start: heavy-light barline and dots at the start (unless the previous barline drew it).
	out.cur_staff = 0;
	out.cur_voice = 0;
	self.cur_measure = mi;
	if (m.repeat_forward && first)
	{
		x = self.repeat_sign(x, true) + 0.2f;
	}

	// Chords: notes of this measure grouped by tick, staff and voice; grace notes by their place in the group.
	// (Grace notes after the last note of a measure sit where the next measure starts but belong here.)
	sz n0 = lower_bound(s.notes, m.tick);
	sz n1 = lower_bound(s.notes, end + 1);
	for (sz i = n0; i < n1; i++)
	{
		Note* n = &s.notes[i];
		if (n.measure != mi) continue;
		int found = -1;
		foreach (ci, &c : self.chords)
		{
			if (chord_takes(c, n))
			{
				found = (int)ci;
				break;
			}
		}
		if (found < 0)
		{
			Chord c = { .tick = n.tick, .staff = math::max(n.staff, (char)1), .voice = n.voice, .group = -1,
			            .first_note = (int)i, .type = n.type, .dots = n.dots, .grace = n.grace,
			            .grace_after = n.grace_after, .grace_order = n.grace_order, .slash = n.grace_slash,
			            .scale = n.grace ? GRACE_SCALE : 1, .cross = is_cross(n), .anchor = -1 };
			if (c.type == NONE) c.type = n.grace ? NoteType.EIGHTH : type_from_duration(n.duration, s.ppq, &c.dots);
			c.flags = flag_count(c.type);
			self.chords.push(c);
			found = (int)self.chords.len() - 1;
		}
		Chord* c = &self.chords[found];
		c.count++;
		if (n.stem != AUTO && c.count == 1) c.stemless = n.stem == NONE;
		foreach (l, b : n.beams) if (b != NONE) c.beams[l] = b;
		if (n.tuplet_start) c.tup_start = true;
		if (n.tuplet_stop) c.tup_stop = true;
		if (n.tuplet_actual) c.tup_actual = n.tuplet_actual;
		if (n.tuplet_bracket) c.tup_bracket = n.tuplet_bracket;
		if (n.ornaments & (score::ORN_ARPEGGIO | score::ORN_NON_ARPEGGIO))
		{
			c.arpeggio |= n.ornaments & (score::ORN_ARPEGGIO | score::ORN_NON_ARPEGGIO | score::ORN_ARPEGGIO_UP | score::ORN_ARPEGGIO_DOWN);
			c.arp_number = n.arpeggio_number;
		}
	}
	// Note lists per chord, top to bottom.
	foreach (&c : self.chords)
	{
		c.start = (int)self.cn.len();
		for (sz i = n0; i < n1; i++)
		{
			Note* n = &s.notes[i];
			if (n.measure != mi || !chord_takes(c, n)) continue;
			self.cn.push((int)i);
			self.ni.push({ .y = self.note_y(n) });
		}
		// Sort the chord's notes by y (insertion sort; chords are small).
		for (int a = c.start + 1; a < c.start + c.count; a++)
		{
			for (int b = a; b > c.start && self.ni[b].y < self.ni[(sz)(b - 1)].y; b--)
			{
				int tn = self.cn[b];
				self.cn[b] = self.cn[(sz)(b - 1)];
				self.cn[(sz)(b - 1)] = tn;
				NoteInfo ti = self.ni[b];
				self.ni[b] = self.ni[(sz)(b - 1)];
				self.ni[(sz)(b - 1)] = ti;
			}
		}
		c.col = self.col_for(c.tick);
		if (c.type == WHOLE || c.type == BREVE || c.type == LONG || c.type == MAXIMA) c.stemless = true;
	}
	// Grace notes after a note follow the last chord of their voice before them.
	foreach (ci, &c : self.chords)
	{
		if (!c.grace_after) continue;
		foreach (k, &d : self.chords)
		{
			if (d.grace || d.voice != c.voice || d.staff != c.staff || d.tick >= c.tick) continue;
			if (c.anchor < 0 || d.tick > self.chords[c.anchor].tick) c.anchor = (int)k;
		}
	}
	// Voices per staff decide default stem directions and rest positions (cross-staff chords are visitors).
	char[4] lowest_voice;
	bool[4] multi;
	foreach (&c : self.chords) if (!c.cross) self.note_voice(c.staff, c.voice, &lowest_voice, &multi);
	sz r0 = lower_bound(s.rests, m.tick);
	sz r1 = lower_bound(s.rests, end);
	for (sz i = r0; i < r1; i++) self.note_voice(s.rests[i].staff, s.rests[i].voice, &lowest_voice, &multi);
	self.multi = multi;

	// Stem directions.
	foreach (&c : self.chords)
	{
		Note* n = &s.notes[self.cn[c.start]];
		if (s.has_stems && n.stem != AUTO)
		{
			c.up = n.stem == UP;
			continue;
		}
		int si = math::clamp((int)c.staff, 1, 4) - 1;
		if (c.grace)
		{
			// Grace notes: stems up, except in a lower voice.
			c.up = !multi[si] || c.voice == lowest_voice[si];
			continue;
		}
		if (c.cross)
		{
			// Cross-staff: stems point to the staff the voice comes from.
			c.up = c.staff > 1;
			continue;
		}
		if (multi[si])
		{
			c.up = c.voice == lowest_voice[si];
			continue;
		}
		float mid = self.staff_top(c.staff) + 2;
		float top = self.ni[c.start].y;
		float bot = self.ni[(sz)(c.start + c.count - 1)].y;
		c.up = (bot - mid) > (mid - top);
	}
	if (!s.has_beams) self.compute_beams(m);
	self.unify_beam_directions();

	// Rests.
	for (sz i = r0; i < r1; i++)
	{
		Rest* r = &s.rests[i];
		char dots = r.dots;
		NoteType t = r.type;
		if (t == NONE) t = type_from_duration(r.duration, s.ppq, &dots);
		bool whole_measure = r.whole_measure || (r.duration >= m.length && t != BREVE);
		if (whole_measure) t = WHOLE;
		int st = math::clamp((int)r.staff, 1, 4);
		float top = self.staff_top(st);
		float y;
		if (r.has_position)
		{
			y = top + clef_y(self.clef_for(st, r.tick), r.display_step, r.display_octave);
			if (t == WHOLE) y -= 1; // MusicXML positions whole rests by the line below the one they hang from
		}
		else
		{
			y = t == WHOLE ? top + 1 : top + 2;
		}
		RestItem ri = { .rest = (int)i, .sym = rest_sym(t), .y = y, .staff = (char)st, .voice = r.voice,
		                .whole_measure = whole_measure, .dots = whole_measure ? 0 : dots,
		                .tup_start = r.tuplet_start, .tup_stop = r.tuplet_stop, .tup_actual = r.tuplet_actual };
		ri.col = whole_measure ? -1 : self.col_for(r.tick);
		self.rests.push(ri);
	}

	// Accidentals, shifted noteheads and extents.
	self.reset_alters(m);
	sort::quicksort(self.cols.array_view(), &compare_cols);
	foreach (&c : self.chords) c.col = c.grace_after ? (c.anchor >= 0 ? self.col_index(self.chords[c.anchor].tick) : -1) : self.col_index(c.tick);
	foreach (&r : self.rests) if (!r.whole_measure) r.col = self.col_index(s.rests[r.rest].tick);
	foreach (ci, &col : self.cols) self.column_extents(ci, col);
	self.grace_room();
	// Mid-measure clef changes take room before their column.
	foreach (&cc : s.clefs)
	{
		if (cc.tick <= m.tick || cc.tick >= end) continue;
		int ci = self.col_index(cc.tick);
		if (ci >= 0) self.cols[ci].pre = math::max(self.cols[ci].pre, clef_sym(*cc, true).width() + 0.5f);
	}

	// Spacing.
	float cx = x + MEASURE_PAD;
	foreach (i, &col : self.cols)
	{
		cx += col.pre;
		if (i == 0)
		{
			cx += col.left + col.grace;
		}
		else
		{
			Col* prev = &self.cols[i - 1];
			float ideal = space_for(col.tick - prev.tick, s.ppq);
			cx = math::max(prev.x + ideal, prev.x + prev.right + COLUMN_PAD + col.left + col.pre + col.grace);
		}
		col.x = cx;
	}
	float content_x = self.cols.len() ? self.cols[0].x : x + MEASURE_PAD;
	float bar_x;
	if (self.cols.len())
	{
		Col* lastc = &self.cols[^1];
		bar_x = math::max(lastc.x + space_for(end - lastc.tick, s.ppq), lastc.x + lastc.right + BAR_PAD);
	}
	else
	{
		bar_x = x + MEASURE_PAD + 4.0f;
	}
	bool has_whole_rest = false;
	foreach (&r : self.rests) if (r.whole_measure) has_whole_rest = true;
	if (has_whole_rest && self.cols.len() == 0) bar_x = math::max(bar_x, x + 6.0f);
	out.measures[box].content_x = content_x;
	foreach (col : self.cols) out.columns.push({ play_tick + (col.tick - m.tick), col.x });

	// Mid-measure clefs.
	foreach (&cc : s.clefs)
	{
		if (cc.tick <= m.tick || cc.tick >= end) continue;
		int ci = self.col_index(cc.tick);
		if (ci < 0) continue;
		Col* col = &self.cols[ci];
		Sym g = clef_sym(*cc, true);
		out.cur_staff = cc.staff;
		out.cur_voice = 0;
		out.tag(CLEF, mi);
		float y = self.staff_top(cc.staff) + (float)(5 - cc.line);
		out.glyph(g, col.x - col.left - col.grace - col.pre + 0.1f, y);
		self.clef[math::clamp((int)cc.staff, 1, 4) - 1] = *cc;
	}

	// Chords.
	self.place_graces();
	foreach (&c : self.chords)
	{
		if (c.col < 0) continue;
		if (!c.grace) c.x = self.cols[c.col].x;
		self.draw_chord(c, play_tick + (c.tick - m.tick));
	}
	self.draw_beams();
	foreach (&c : self.chords) if (c.col >= 0) self.draw_stem_and_flag(c);
	foreach (&c : self.chords) if (c.col >= 0) self.note_positions(c, box);
	foreach (ci, &col : self.cols) self.column_marks((int)ci, play_tick + (col.tick - m.tick));
	foreach (&c : self.chords) if (c.col >= 0 && !c.grace) self.chord_marks(c);
	foreach (&r : self.rests)
	{
		float rx;
		if (r.whole_measure)
		{
			rx = (content_x + bar_x) / 2 - r.sym.width() / 2;
			if (self.cols.len() == 0) rx = x + (bar_x - x) / 2 - r.sym.width() / 2;
		}
		else
		{
			rx = self.cols[r.col].x;
		}
		if (!s.rests[r.rest].has_position) self.place_rest(r, rx, m, first_item);
		out.cur_staff = r.staff;
		out.cur_voice = r.voice;
		out.tag(REST, r.rest);
		out.glyph(r.sym, rx, r.y);
		if (s.rests[r.rest].fermata) self.rest_fermata(r, rx);
		out.tag(REST_DOT, r.rest);
		for (int d = 0; d < r.dots; d++)
		{
			float dy = r.y;
			if (float_is_line(r.y - self.staff_top(r.staff))) dy -= 0.5f;
			out.glyph(AUGMENTATION_DOT, rx + r.sym.width() + DOT_GAP + (float)d * DOT_DOT, dy);
		}
	}
	self.draw_tuplets();

	// Measure-level marks (above the top staff).
	out.cur_staff = 1;
	out.cur_voice = 0;
	float top = 0;
	if (self.opt.measure_numbers && m.number.len)
	{
		// Above the top staff; lifted over notes that reach higher there (MuseScore's autoplace).
		float w = text_width(m.number, ITALIC, NUMBER_SIZE);
		float ny = -1.9f; // baseline
		for (sz i = first_item; i < out.items.len(); i++)
		{
			Item* it = &out.items[i];
			if (it.staff != 1 || (it.kind == TEXT && it.voice == 0) || it.max_x < x || it.min_x > x + 0.2f + w + 1.0f) continue;
			float iy0;
			float iy1;
			it.vext(&iy0, &iy1);
			ny = math::min(ny, iy0 - 0.5f);
		}
		out.tag(BAR_NUMBER, mi);
		out.text(m.number, x + 0.2f, ny, NUMBER_SIZE, ITALIC);
	}
	out.tag(SEGNO, mi);
	if (m.segno) out.glyph(SEGNO, content_x + 1.0f, -4.2f);
	out.tag(CODA, mi);
	if (m.coda) out.glyph(CODA, content_x + 1.0f, -4.6f);
	self.volta(box, m, x, bar_x, top);
	String jump = m.da_capo ? "D.C." : (m.dal_segno ? "D.S." : (m.fine ? "Fine" : (m.to_coda ? "To Coda" : "")));
	out.tag(JUMP, mi);
	if (jump.len) out.text(jump, bar_x - text_width(jump, ITALIC, TEXT_SIZE) - 0.4f, -1.9f, TEXT_SIZE, ITALIC);

	// Clef changes at the start of the next measure go before this barline (MuseScore's convention).
	if (next_tick >= 0)
	{
		int changed = 0;
		for (int st = 1; st <= out.staves; st++)
		{
			ClefChange c = s.clef_at(st, next_tick);
			if (!same_clef(c, self.clef[st - 1]))
			{
				self.clef[st - 1] = c;
				changed |= 1 << (st - 1);
			}
		}
		if (changed) bar_x = self.clefs(bar_x - 0.5f, true, changed) + 0.5f;
	}
	// Barline.
	out.cur_staff = 0;
	out.cur_voice = 0;
	self.cur_measure = mi;
	float after = self.barline(bar_x, m, last, next_repeat_forward);
	out.measures[box].w = bar_x - x;
	return after;
}

<*
 MuseScore-style rest placement when other voices sound at the same time on the staff. A rest goes below what
 lower-numbered voices drew and above what higher-numbered voices drew: the top voice's rests start one staff
 space up and move up a whole space at a time until they keep REST_CLEAR from the other voices' symbols
 (noteheads, stems, beams, flags, accidentals, rests placed earlier); the bottom voice's likewise downwards. A
 middle voice's rest takes the nearest clear place within 4 spaces of the normal one, or stays there. Whole and
 half rests outside the staff get a ledger line.
*>
fn void Engraver.place_rest(&self, RestItem* r, float rx, Measure* m, sz first_item)
{
	Score* s = self.s;
	Rest* src = &s.rests[r.rest];
	long t0 = r.whole_measure ? m.tick : src.tick;
	long t1 = r.whole_measure ? m.tick + m.length : src.tick + math::max(src.duration, 1L);
	int others = self.other_voices(r.staff, r.voice, t0, t1);
	if (!others) return;
	if (others == ABOVE || others == BELOW)
	{
		// Bottom voice: down until clear; top voice: up until clear.
		float dir = others == ABOVE ? 1.0f : -1.0f;
		r.y += dir;
		for (int step = 0; step < 16 && self.rest_hits(r, rx, first_item); step++) r.y += dir;
	}
	else
	{
		// Middle voice: the nearest clear place within 4 spaces, first away from what it touches; else stay.
		int hit = self.rest_hits(r, rx, first_item);
		if (hit)
		{
			float base = r.y;
			float pref = hit == BELOW ? -1.0f : 1.0f;
			bool found = false;
			for (int k = 1; k <= 4 && !found; k++)
			{
				foreach (d : (float[2]){ pref, -pref })
				{
					r.y = base + d * (float)k;
					if (!self.rest_hits(r, rx, first_item))
					{
						found = true;
						break;
					}
				}
			}
			if (!found) r.y = base;
		}
	}
	float top = self.staff_top(r.staff);
	bool outside = r.y < top - 0.01f || r.y > top + 4.01f;
	if (outside && r.sym == REST_WHOLE) r.sym = REST_WHOLE_LEGER;
	if (outside && r.sym == REST_HALF) r.sym = REST_HALF_LEGER;
}

// Bits for other voices relative to a rest's voice: lower-numbered voices are drawn above it, higher below.
const int ABOVE = 1;
const int BELOW = 2;

<* Which other voices (ABOVE/BELOW bits) the rest at (rx, r.y) comes closer than REST_CLEAR to. *>
fn int Engraver.rest_hits(&self, RestItem* r, float rx, sz first_item)
{
	Engraving* out = self.out;
	float x0 = rx + r.sym.x0 - REST_CLEAR;
	float x1 = rx + r.sym.x1 + REST_CLEAR;
	float y0 = r.y - r.sym.y1 - REST_CLEAR;
	float y1 = r.y - r.sym.y0 + REST_CLEAR;
	int hit = 0;
	for (sz i = first_item; i < out.items.len(); i++)
	{
		Item* it = &out.items[i];
		if (it.staff != r.staff || it.voice == r.voice || it.voice == 0 || it.kind == TEXT) continue;
		if (it.max_x < x0 || it.min_x > x1) continue;
		float iy0;
		float iy1;
		it.vext(&iy0, &iy1);
		if (iy1 < y0 || iy0 > y1) continue;
		if (it.kind == BAR && it.x != it.x2)
		{
			// A beam (possibly sloped): only its height over the rest's x range counts.
			float lo = math::min(it.x, it.x2);
			float hi = math::max(it.x, it.x2);
			float ya = it.y + (it.y2 - it.y) * (math::clamp(x0, lo, hi) - it.x) / (it.x2 - it.x);
			float yb = it.y + (it.y2 - it.y) * (math::clamp(x1, lo, hi) - it.x) / (it.x2 - it.x);
			if (math::max(ya, yb) + it.thick / 2 < y0 || math::min(ya, yb) - it.thick / 2 > y1) continue;
		}
		hit |= it.voice < r.voice ? ABOVE : BELOW;
	}
	return hit;
}

<* Which other voices (ABOVE/BELOW bits) have a note or rest on the staff overlapping [t0, t1). *>
fn int Engraver.other_voices(&self, char staff, char voice, long t0, long t1)
{
	Score* s = self.s;
	int found = 0;
	foreach (&c : self.chords)
	{
		if (c.staff != staff || c.voice == voice) continue;
		long d = math::max(s.notes[c.first_note].duration, 1L);
		if (c.tick < t1 && c.tick + d > t0) found |= c.voice < voice ? ABOVE : BELOW;
	}
	foreach (&o : self.rests)
	{
		if (o.staff != staff || o.voice == voice) continue;
		Rest* r = &s.rests[o.rest];
		if (r.tick < t1 && r.tick + math::max(r.duration, 1L) > t0) found |= o.voice < voice ? ABOVE : BELOW;
	}
	return found;
}

fn void Engraver.note_voice(&self, char staff, char voice, char[4]* lowest, bool[4]* multi)
{
	int si = math::clamp((int)staff, 1, 4) - 1;
	if ((*lowest)[si] == 0)
	{
		(*lowest)[si] = voice;
	}
	else if ((*lowest)[si] != voice)
	{
		(*multi)[si] = true;
		if (voice < (*lowest)[si]) (*lowest)[si] = voice;
	}
}

fn int Engraver.col_index(&self, long tick)
{
	foreach (i, c : self.cols) if (c.tick == tick) return (int)i;
	return -1;
}

fn float space_for(long dur, int ppq)
{
	if (dur <= 0) return MIN_SPACE;
	return math::max(MIN_SPACE, SPACE_QUARTER * (float)math::pow((double)dur / ppq, (double)SPACE_EXPONENT));
}

fn bool float_is_line(float rel_y)
{
	float h = rel_y * 2;
	long r = (long)math::round(h);
	return r % 2 == 0;
}

// ---------------------------------------------------------------------------------------------
// Accidentals

<* Computed accidentals (files without printed ones): the key signature applies in every octave. *>
fn void Engraver.reset_alters(&self, Measure* m)
{
	for (int st = 0; st < 4; st++)
	{
		for (int d = 0; d < 128; d++)
		{
			int step = d % 7;
			ichar a = 0;
			int f = m.key.fifths;
			// Steps sharpened by a key with f sharps: F C G D A E B (step numbers 3 0 4 1 5 2 6).
			const int[7] SHARP_ORDER = { 3, 0, 4, 1, 5, 2, 6 };
			for (int i = 0; i < math::abs(f) && i < 7; i++)
			{
				int s_step = f > 0 ? SHARP_ORDER[i] : SHARP_ORDER[6 - i];
				if (s_step == step) a = f > 0 ? 1 : -1;
			}
			self.alter[st][d] = a;
		}
	}
}

<* Accidental placement and column extents for one column. *>
fn void Engraver.column_extents(&self, sz ci, Col* col)
{
	Score* s = self.s;
	float left = 0;
	float right = 0;
	for (int st = 1; st <= self.out.staves; st++)
	{
		// Noteheads of all chords of this staff in this column; seconds shift to the other side of the stem.
		float notes_left = 0;
		float notes_right = 0;
		foreach (&c : self.chords)
		{
			if (c.col != ci || c.staff != st || c.grace) continue;
			Sym head = notehead(c.type);
			c.head_w = head.width();
			for (int k = 0; k < c.count; k++) self.ni[(sz)(c.start + k)].disp = 0;
			if (c.up || c.stemless)
			{
				// Bottom to top: a note a second above a non-shifted note goes right.
				for (int k = c.count - 1; k > 0; k--)
				{
					NoteInfo* lo = &self.ni[(sz)(c.start + k)];
					NoteInfo* hi = &self.ni[(sz)(c.start + k - 1)];
					if (lo.y - hi.y < 0.75f && lo.disp == 0) hi.disp = 1;
				}
			}
			else
			{
				for (int k = 0; k + 1 < c.count; k++)
				{
					NoteInfo* hi = &self.ni[(sz)(c.start + k)];
					NoteInfo* lo = &self.ni[(sz)(c.start + k + 1)];
					if (lo.y - hi.y < 0.75f && hi.disp == 0) lo.disp = -1;
				}
			}
			float cl = 0;
			float cr = c.head_w;
			for (int k = 0; k < c.count; k++)
			{
				ichar dsp = self.ni[(sz)(c.start + k)].disp;
				if (dsp < 0) cl = math::max(cl, c.head_w - STEM_THICKNESS);
				if (dsp > 0) cr = math::max(cr, 2 * c.head_w - STEM_THICKNESS);
			}
			// Dots and up-stem flags stick out to the right.
			if (c.dots) cr += DOT_GAP + (float)c.dots * DOT_DOT;
			if (c.flags > 0 && c.group < 0 && c.up && !c.stemless) cr = math::max(cr, c.head_w + 1.0f);
			notes_left = math::max(notes_left, cl);
			notes_right = math::max(notes_right, cr);
		}
		// Accidentals of all notes in this staff column, top to bottom, in columns that don't collide.
		float[8] col_right; // right edge (relative to x, negative) of each accidental column
		float[16][8] col_ys;  // [column][entry]
		int[8] col_n;
		int ncols = 0;
		float acc_left = 0;
		foreach (&c : self.chords)
		{
			if (c.col != ci || c.staff != st || c.grace) continue;
			for (int k = 0; k < c.count; k++)
			{
				Note* n = &s.notes[self.cn[(sz)(c.start + k)]];
				NoteInfo* inf = &self.ni[(sz)(c.start + k)];
				inf.has_acc = false;
				Accidental a = NONE;
				if (s.has_accidentals)
				{
					a = n.accidental;
				}
				else
				{
					int d = math::clamp(n.octave * 7 + n.step, 0, 127);
					ichar cur = self.alter[st - 1][d];
					if (n.alter != cur && !n.tie_stop) a = accidental_for_alter(n.alter);
					self.alter[st - 1][d] = n.alter;
				}
				if (a == NONE) continue;
				inf.has_acc = true;
				inf.acc = accidental_sym(a);
				inf.cautionary = n.accidental_cautionary;
			}
		}
		// Place them (all chords of the staff share the columns).
		for (int pass = 0; pass < 1; pass++)
		{
			foreach (&c : self.chords)
			{
				if (c.col != ci || c.staff != st || c.grace) continue;
				for (int k = 0; k < c.count; k++)
				{
					NoteInfo* inf = &self.ni[(sz)(c.start + k)];
					if (!inf.has_acc) continue;
					float w = inf.acc.width() + (inf.cautionary ? 0.8f : 0);
					int target = 0;
					while (target < ncols && target < 8)
					{
						bool clash = false;
						for (int q = 0; q < col_n[target]; q++)
						{
							if (math::abs(col_ys[target][q] - inf.y) < 3.0f) clash = true;
						}
						if (!clash) break;
						target++;
					}
					if (target >= 8) target = 7;
					if (target == ncols)
					{
						float prev = target == 0 ? -(notes_left + ACC_GAP) : col_right[target - 1] - acc_left_w(col_ys, target - 1);
						col_right[target] = prev;
						ncols++;
					}
					if (col_n[target] < 16) col_ys[target][col_n[target]++] = inf.y;
					inf.acc_x = col_right[target] - w + (inf.cautionary ? 0.4f : 0);
					acc_left = math::max(acc_left, -inf.acc_x + (inf.cautionary ? 0.4f : 0));
				}
			}
		}
		left = math::max(left, math::max(notes_left, acc_left));
		right = math::max(right, notes_right);
	}
	foreach (&r : self.rests)
	{
		if (r.whole_measure || r.col != ci) continue;
		right = math::max(right, r.sym.width() + (r.dots ? DOT_GAP + (float)r.dots * DOT_DOT : 0));
	}
	// An arpeggio stands left of everything else of its chord.
	foreach (&c : self.chords)
	{
		if (c.col == ci && !c.grace && c.arpeggio)
		{
			left += ARPEGGIO_W;
			break;
		}
	}
	col.left = left;
	col.right = right;
}

<* Width taken by an accidental column (the widest accidental, about one sharp). *>
fn float acc_left_w(float[16][8] ys, int c) => Sym.ACCIDENTAL_SHARP.width() + ACC_ACC_GAP;

// ---------------------------------------------------------------------------------------------
// Drawing chords

fn void Engraver.draw_chord(&self, Chord* c, long play_tick)
{
	Score* s = self.s;
	Engraving* out = self.out;
	Sym head = notehead(c.type);
	float sc = c.scale;
	if (c.grace) c.head_w = head.width() * sc;
	out.cur_staff = c.staff;
	out.cur_voice = c.voice;
	float top_staff = self.staff_top(c.staff);
	float min_y = 1e9;
	float max_y = -1e9;
	float left_x = c.x;
	float right_x = c.x + c.head_w;
	for (int k = 0; k < c.count; k++)
	{
		int ni = self.cn[(sz)(c.start + k)];
		NoteInfo* inf = &self.ni[(sz)(c.start + k)];
		float hx = c.x + (inf.disp > 0 ? c.head_w - STEM_THICKNESS : (inf.disp < 0 ? -(c.head_w - STEM_THICKNESS) : 0));
		out.tag(NOTEHEAD, ni);
		out.glyph(head, hx, inf.y, ni, sc);
		out.heads.push({ ni, play_tick, hx, inf.y, head, sc });
		left_x = math::min(left_x, hx);
		right_x = math::max(right_x, hx + c.head_w);
		min_y = math::min(min_y, inf.y);
		max_y = math::max(max_y, inf.y);
		out.tag(ACCIDENTAL, ni);
		if (inf.has_acc)
		{
			if (inf.cautionary)
			{
				out.glyph(ACCIDENTAL_PARENS_LEFT, c.x + inf.acc_x - 0.4f * sc, inf.y, ni, sc);
				out.glyph(inf.acc, c.x + inf.acc_x, inf.y, ni, sc);
				out.glyph(ACCIDENTAL_PARENS_RIGHT, c.x + inf.acc_x + inf.acc.width() * sc, inf.y, ni, sc);
			}
			else
			{
				out.glyph(inf.acc, c.x + inf.acc_x, inf.y, ni, sc);
			}
		}
		// Dots: in the space, moved up from a line (down for a lower voice with stems down).
		out.tag(DOT, ni);
		for (int d = 0; d < c.dots; d++)
		{
			float dy = inf.y;
			if (float_is_line(inf.y - top_staff)) dy += (!c.up && !c.stemless && c.voice != 1) ? 0.5f : -0.5f;
			out.glyph(AUGMENTATION_DOT, c.x + c.head_w + (c.up ? c.head_w - STEM_THICKNESS : 0) * (has_right_disp(self, c) ? 1 : 0) + DOT_GAP + (float)d * DOT_DOT, dy, ni);
		}
		// Ties start here or end here.
		Note* n = &s.notes[ni];
		if (n.tie_stop) self.end_tie(ni, hx, inf.y);
		if (n.tie_start)
		{
			self.ties.push({ .note = ni, .x = hx, .y = inf.y, .head_w = c.head_w, .up_stem = c.up && !c.stemless,
			                 .upper_half = k * 2 < c.count - 1 || (c.count == 1 && inf.y < top_staff + 2),
			                 .chord_size = c.count, .staff = c.staff });
		}
	}
	// Ledger lines above and below the staff.
	out.tag(LEDGER_LINE, self.cn[c.start]);
	float ext = LEGER_LINE_EXTENSION * sc;
	for (float ly = top_staff - 1; ly >= min_y - 0.01f; ly -= 1)
	{
		out.bar(left_x - ext, ly, right_x + ext, ly, LEGER_LINE_THICKNESS);
	}
	for (float ly = top_staff + 5; ly <= max_y + 0.01f; ly += 1)
	{
		out.bar(left_x - ext, ly, right_x + ext, ly, LEGER_LINE_THICKNESS);
	}
	// Stem geometry (drawn after beams have set the tips).
	if (c.stemless) return;
	float mid = top_staff + 2;
	float len = (STEM_LENGTH + (float)math::max(0, c.flags - 2) * 0.5f) * sc;
	if (c.up)
	{
		c.stem_x = c.x + head.up_x * sc - STEM_THICKNESS / 2;
		c.stem_base = max_y - head.up_y * sc;
		float tip = min_y - len;
		if (tip > mid && !c.grace) tip = mid; // notes far below the staff: stems reach the middle line
		c.stem_tip = tip;
	}
	else
	{
		c.stem_x = c.x + head.down_x * sc + STEM_THICKNESS / 2;
		c.stem_base = min_y - head.down_y * sc;
		float tip = max_y + len;
		if (tip < mid && !c.grace) tip = mid;
		c.stem_tip = tip;
	}
}

fn bool has_right_disp(Engraver* e, Chord* c)
{
	for (int k = 0; k < c.count; k++) if (e.ni[(sz)(c.start + k)].disp > 0) return true;
	return false;
}

fn void Engraver.draw_stem_and_flag(&self, Chord* c)
{
	if (c.stemless) return;
	Engraving* out = self.out;
	out.cur_staff = c.cross_beam ? 0 : c.staff;
	out.cur_voice = c.voice;
	int note = self.cn[c.start];
	float sc = c.scale;
	out.tag(STEM, note);
	out.bar(c.stem_x, c.stem_base, c.stem_x, c.stem_tip, STEM_THICKNESS, note);
	out.cur_staff = c.staff;
	out.tag(GRACE_SLASH, note);
	if (c.slash)
	{
		// Acciaccatura: a stroke through the stem (and flag) near its end.
		float d = c.up ? 1 : -1;
		float yb = c.stem_tip + d * 1.55f * sc;
		float yt = c.stem_tip + d * 0.35f * sc;
		out.bar(c.stem_x - 0.55f * sc, yb, c.stem_x + 0.95f * sc, yt, STEM_THICKNESS * 1.2f, note);
	}
	if (c.group >= 0 || c.flags == 0) return;
	out.tag(FLAG, note);
	Sym f = flag_sym(c.flags, c.up);
	float attach_x = c.stem_x - STEM_THICKNESS / 2;
	if (c.up)
	{
		out.glyph(f, attach_x - f.up_x * sc, c.stem_tip + f.up_y * sc, note, sc);
	}
	else
	{
		out.glyph(f, attach_x - f.down_x * sc, c.stem_tip + f.down_y * sc, note, sc);
	}
}

// ---------------------------------------------------------------------------------------------
// Beams

<* Beam groups for files without beam information: beamable notes of a voice within one beat. *>
fn void Engraver.compute_beams(&self, Measure* m)
{
	Score* s = self.s;
	long beat = (long)s.ppq * 4 / math::max(1, (int)m.time.beat_type);
	if (m.time.beat_type >= 8 && m.time.beats % 3 == 0) beat *= 3; // compound meters: dotted beats
	// Chords are in note order (by tick); walk each staff/voice.
	foreach (ci, &c : self.chords)
	{
		if (c.flags == 0 || c.stemless || c.grace) continue;
		if (c.beams[0] != NONE) continue; // already in a group
		// Collect the run of beamable chords of this voice in the same beat (or the same tuplet, when a tuplet
		// spans several beats, e.g. 9 sixteenths over a 2/4 bar).
		long beat_start = m.tick + (c.tick - m.tick) / beat * beat;
		long group_end = beat_start + beat;
		if (c.tup_actual)
		{
			for (sz j = ci; j < self.chords.len(); j++)
			{
				Chord* d = &self.chords[j];
				if (d.staff != c.staff || d.voice != c.voice || d.grace) continue;
				if (d.tup_stop)
				{
					group_end = math::max(group_end, d.tick + 1);
					break;
				}
			}
		}
		int[64] run;
		int len = 0;
		run[len++] = (int)ci;
		for (sz j = ci + 1; j < self.chords.len() && len < 64; j++)
		{
			Chord* d = &self.chords[j];
			if (d.staff != c.staff || d.voice != c.voice || d.grace) continue;
			if (d.tick >= group_end) break;
			if (d.flags == 0 || d.stemless) break;
			if (self.rest_between(c.staff, c.voice, self.chords[run[len - 1]].tick, d.tick)) break;
			run[len++] = (int)j;
		}
		if (len < 2) continue;
		int maxl = 0;
		for (int k = 0; k < len; k++) maxl = math::max(maxl, self.chords[run[k]].flags);
		for (int level = 1; level <= maxl && level <= score::MAX_BEAMS; level++)
		{
			for (int k = 0; k < len; k++)
			{
				Chord* d = &self.chords[run[k]];
				if (d.flags < level) continue;
				bool prev = k > 0 && self.chords[run[k - 1]].flags >= level;
				bool next = k + 1 < len && self.chords[run[k + 1]].flags >= level;
				BeamState st;
				if (level == 1)
				{
					st = k == 0 ? BEGIN : (k + 1 == len ? END : CONTINUE);
				}
				else if (prev && next) { st = CONTINUE; }
				else if (prev) { st = END; }
				else if (next) { st = BEGIN; }
				else { st = k == 0 ? FORWARD_HOOK : BACKWARD_HOOK; }
				d.beams[level - 1] = st;
			}
		}
	}
}

fn bool Engraver.rest_between(&self, char staff, char voice, long a, long b)
{
	foreach (&r : self.rests)
	{
		Rest* rr = &self.s.rests[r.rest];
		if (rr.staff == staff && rr.voice == voice && rr.tick > a && rr.tick < b) return true;
	}
	return false;
}

<* Assigns group ids from the level-1 beam states and gives each group one stem direction. *>
fn void Engraver.unify_beam_directions(&self)
{
	int next_group = 0;
	foreach (ci, &c : self.chords)
	{
		if (c.beams[0] != BEGIN || c.group >= 0) continue;
		int g = next_group++;
		int ups = 0;
		int downs = 0;
		int[128] members;
		int count = 0;
		bool crossing = false;
		for (sz j = ci; j < self.chords.len() && count < 128; j++)
		{
			Chord* d = &self.chords[j];
			if (d.voice != c.voice || d.grace != c.grace) continue;
			if (d.staff != c.staff)
			{
				// Cross-staff (D165): a chord of this voice on the other staff that continues the beam.
				bool continues = d.beams[0] == CONTINUE || d.beams[0] == END;
				if (!continues || !(d.cross || c.cross)) continue;
				crossing = true;
			}
			else
			{
				if (j != ci && d.beams[0] == NONE) break;
				if (j != ci && d.beams[0] == BEGIN) break;
			}
			members[count++] = (int)j;
			if (d.up) { ups++; } else { downs++; }
			if (d.beams[0] == END) break;
		}
		if (count < 2)
		{
			// A lone "begin" without an end: no beam, flags instead.
			c.beams = {};
			continue;
		}
		if (crossing)
		{
			// The stems keep their own directions (towards the beam between the staves); without hints the
			// upper staff's stems point down and the lower staff's up.
			int top_staff = 4;
			for (int k = 0; k < count; k++) top_staff = math::min(top_staff, (int)self.chords[members[k]].staff);
			for (int k = 0; k < count; k++)
			{
				Chord* d = &self.chords[members[k]];
				d.group = g;
				if (!self.s.has_stems) d.up = d.staff > top_staff;
			}
			continue;
		}
		bool up = ups >= downs;
		if (!self.s.has_stems && !self.multi[math::clamp((int)c.staff, 1, 4) - 1])
		{
			// (With several voices the voice decides, as for single chords.)
			// Direction from the extremes of the whole group, like a single chord.
			float mid = self.staff_top(c.staff) + 2;
			float top = 1e9;
			float bot = -1e9;
			for (int k = 0; k < count; k++)
			{
				Chord* d = &self.chords[members[k]];
				top = math::min(top, self.ni[d.start].y);
				bot = math::max(bot, self.ni[(sz)(d.start + d.count - 1)].y);
			}
			up = (bot - mid) > (mid - top);
		}
		for (int k = 0; k < count; k++)
		{
			Chord* d = &self.chords[members[k]];
			d.group = g;
			d.up = up;
		}
	}
}

fn void Engraver.draw_beams(&self)
{
	Engraving* out = self.out;
	int groups = 0;
	foreach (&c : self.chords) groups = math::max(groups, c.group + 1);
	for (int g = 0; g < groups; g++)
	{
		int[128] mem_idx;
		int count = 0;
		bool drawn = true;
		bool crossing = false;
		foreach (ci, &c : self.chords)
		{
			if (c.group != g || count >= 128) continue;
			mem_idx[count++] = (int)ci;
			if (c.col < 0 || c.stemless) drawn = false;
		}
		if (count < 2 || !drawn) continue;
		Chord* first = &self.chords[mem_idx[0]];
		Chord* last = &self.chords[mem_idx[count - 1]];
		for (int k = 1; k < count; k++) if (self.chords[mem_idx[k]].staff != first.staff) crossing = true;
		if (crossing)
		{
			self.draw_cross_beam(mem_idx[:count]);
			continue;
		}
		out.cur_staff = first.staff;
		out.cur_voice = first.voice;
		float sc = first.scale;
		float thick = BEAM_THICKNESS * sc;
		float step = (BEAM_THICKNESS + BEAM_SPACING) * sc;
		bool up = first.up;
		float dir = up ? -1 : 1; // stems go up = towards smaller y
		float x0 = first.stem_x;
		float x1 = last.stem_x;
		// Ideal beam ends from the first and last chord's stem tips, slope limited.
		float y0 = first.stem_tip;
		float y1 = last.stem_tip;
		float rise = y1 - y0;
		float max_rise = BEAM_MAX_RISE * sc;
		if (math::abs(rise) > max_rise) rise = rise > 0 ? max_rise : -max_rise;
		float slope = x1 > x0 ? rise / (x1 - x0) : 0;
		// Every stem must keep its minimum length: move the beam away from the notes as needed.
		float shift = 0;
		for (int k = 0; k < count; k++)
		{
			Chord* c = &self.chords[mem_idx[k]];
			int levels = 0;
			foreach (b : c.beams) if (b != NONE) levels++;
			float near = up ? self.ni[c.start].y : self.ni[(sz)(c.start + c.count - 1)].y;
			float need = BEAM_MIN_STEM * sc + (float)(math::max(levels, 1) - 1) * step;
			float by = y0 + slope * (c.stem_x - x0);
			float len = (near - by) * -dir; // positive = beam beyond the note on the stem side
			if (len < need) shift = math::max(shift, need - len);
		}
		y0 += dir * shift;
		// Stems end at the beam.
		for (int k = 0; k < count; k++)
		{
			Chord* c = &self.chords[mem_idx[k]];
			c.stem_tip = y0 + slope * (c.stem_x - x0);
		}
		// Beam segments per level.
		float half = STEM_THICKNESS / 2;
		float hook = HOOK_LENGTH * sc;
		for (int level = 1; level <= score::MAX_BEAMS; level++)
		{
			float off = (float)(level - 1) * step * -dir;
			int seg_start = -1;
			for (int k = 0; k < count; k++)
			{
				Chord* c = &self.chords[mem_idx[k]];
				BeamState st = c.beams[level - 1];
				switch (st)
				{
					case BEGIN:
						seg_start = k;
					case END:
						if (seg_start >= 0)
						{
							Chord* a = &self.chords[mem_idx[seg_start]];
							self.beam_segment(a.stem_x - half, c.stem_x + half, x0, y0 + off, slope, dir, self.cn[a.start], thick);
						}
						seg_start = -1;
					case FORWARD_HOOK:
						self.beam_segment(c.stem_x - half, c.stem_x + hook, x0, y0 + off, slope, dir, self.cn[c.start], thick);
					case BACKWARD_HOOK:
						self.beam_segment(c.stem_x - hook, c.stem_x + half, x0, y0 + off, slope, dir, self.cn[c.start], thick);
					default:
						break;
				}
			}
		}
	}
}

<*
 A beam whose chords stand on both staves (cross-staff, D165): it runs level between them; stems from the upper
 notes come down to its lower edge, stems from the lower notes up to its upper edge. Further beams stack towards
 the notes of the segment's first chord.
*>
fn void Engraver.draw_cross_beam(&self, int[] members)
{
	Engraving* out = self.out;
	int count = (int)members.len;
	float lo = -1e9; // the beam must lie at least this low (below the notes whose stems come down) ...
	float hi = 1e9;  // ... and at least this high (above the notes whose stems go up)
	foreach (mi : members)
	{
		Chord* c = &self.chords[mi];
		if (c.up)
		{
			hi = math::min(hi, self.ni[c.start].y - BEAM_MIN_STEM);
		}
		else
		{
			lo = math::max(lo, self.ni[(sz)(c.start + c.count - 1)].y + BEAM_MIN_STEM);
		}
	}
	float y = lo <= -1e8 ? hi : (hi >= 1e8 ? lo : (lo + hi) / 2);
	out.cur_staff = 0;
	out.cur_voice = self.chords[members[0]].voice;
	float half = STEM_THICKNESS / 2;
	float step = BEAM_THICKNESS + BEAM_SPACING;
	float[128] reach; // how far each stem has to go: the far edge of the beams it carries
	foreach (k, mi : members)
	{
		Chord* c = &self.chords[mi];
		reach[k] = c.up ? y - BEAM_THICKNESS / 2 : y + BEAM_THICKNESS / 2;
	}
	for (int level = 1; level <= score::MAX_BEAMS; level++)
	{
		int seg_start = -1;
		for (int k = 0; k < count; k++)
		{
			Chord* c = &self.chords[members[k]];
			int a = -1;
			int b = -1;
			float xa;
			float xb;
			switch (c.beams[level - 1])
			{
				case BEGIN:
					seg_start = k;
					continue;
				case CONTINUE:
					continue;
				case END:
					if (seg_start < 0) continue;
					a = seg_start;
					b = k;
					xa = self.chords[members[a]].stem_x - half;
					xb = c.stem_x + half;
					seg_start = -1;
				case FORWARD_HOOK:
					a = b = k;
					xa = c.stem_x - half;
					xb = c.stem_x + HOOK_LENGTH;
				case BACKWARD_HOOK:
					a = b = k;
					xa = c.stem_x - HOOK_LENGTH;
					xb = c.stem_x + half;
				default:
					continue;
			}
			// Level 1 on the line; further levels towards the first chord's notes.
			float side = self.chords[members[a]].up ? 1 : -1;
			float by = y + (float)(level - 1) * step * side;
			out.tag(BEAM, self.cn[self.chords[members[a]].start]);
			out.bar(xa, by, xb, by, BEAM_THICKNESS, self.cn[self.chords[members[a]].start]);
			for (int q = a; q <= b; q++)
			{
				Chord* d = &self.chords[members[q]];
				if (d.up)
				{
					reach[q] = math::min(reach[q], by - BEAM_THICKNESS / 2);
				}
				else
				{
					reach[q] = math::max(reach[q], by + BEAM_THICKNESS / 2);
				}
			}
		}
	}
	foreach (k, mi : members)
	{
		Chord* c = &self.chords[mi];
		c.stem_tip = reach[k];
		c.cross_beam = true;
	}
}

<* One beam bar between xa and xb on the line through (x0, y0) with the given slope; its outer edge is on the line. *>
fn void Engraver.beam_segment(&self, float xa, float xb, float x0, float y0, float slope, float dir, int note, float thick = BEAM_THICKNESS)
{
	float ya = y0 + slope * (xa - x0) - dir * thick / 2;
	float yb = y0 + slope * (xb - x0) - dir * thick / 2;
	self.out.tag(BEAM, note);
	self.out.bar(xa, ya, xb, yb, thick, note);
}

// ---------------------------------------------------------------------------------------------
// Ties

fn void Engraver.end_tie(&self, int note, float x, float y)
{
	Note* n = &self.s.notes[note];
	foreach (i, t : self.ties)
	{
		Note* sn = &self.s.notes[t.note];
		if (sn.midi != n.midi || sn.staff != n.staff) continue;
		if (x > t.x)
		{
			self.draw_tie(t, x, y);
		}
		else
		{
			self.draw_tie(t, t.x + t.head_w + 2.0f, t.y); // the tie continues after a jump: a stub
		}
		self.ties.remove_at(i);
		return;
	}
}

fn void Engraver.draw_tie(&self, TieOcc t, float x2, float y2)
{
	// Ties bend away from the stem; in chords the upper half bends up, the lower half down.
	bool bend_up = t.chord_size > 1 ? t.upper_half : !t.up_stem;
	float dir = bend_up ? -1 : 1;
	float xa = t.x + t.head_w + 0.1f;
	float xb = x2 - 0.1f;
	if (xb < xa + 0.5f) xb = xa + 0.5f;
	float len = xb - xa;
	float h = math::min(1.0f, 0.35f + 0.08f * len);
	self.out.cur_staff = t.staff;
	self.out.tag(TIE, t.note);
	self.out.tie(xa, t.y + dir * 0.35f, xb, y2 + dir * 0.35f, dir * h);
}

// ---------------------------------------------------------------------------------------------
// Tuplets

fn void Engraver.draw_tuplets(&self)
{
	Engraving* out = self.out;
	foreach (ci, &c : self.chords)
	{
		if (!c.tup_start) continue;
		// Find the end in the same staff and voice.
		int last = (int)ci;
		bool all_beamed = c.group >= 0;
		int group = c.group;
		float min_y = self.ni[c.start].y;
		float max_y = self.ni[(sz)(c.start + c.count - 1)].y;
		for (sz j = ci; j < self.chords.len(); j++)
		{
			Chord* d = &self.chords[j];
			if (d.staff != c.staff || d.voice != c.voice) continue;
			last = (int)j;
			if (d.group != group || d.group < 0) all_beamed = all_beamed && d.group == group && d.group >= 0;
			min_y = math::min(min_y, math::min(self.ni[d.start].y, d.stemless ? 1e9f : math::min(d.stem_tip, d.stem_base)));
			max_y = math::max(max_y, math::max(self.ni[(sz)(d.start + d.count - 1)].y, d.stemless ? -1e9f : math::max(d.stem_tip, d.stem_base)));
			if (d.tup_stop) break;
		}
		Chord* e = &self.chords[last];
		out.cur_staff = c.staff;
		out.cur_voice = c.voice;
		out.tag(TUPLET, self.cn[c.start]);
		int number = c.tup_actual ? c.tup_actual : 3;
		bool above = c.up || c.stemless;
		// MuseScore: the number (Edwin italic) keeps 0.5 from the notes or beam; a bracket runs through its middle.
		String num = string::tformat("%d", number);
		float tw = text_width(num, ITALIC, TUPLET_SIZE);
		float th = TEXT_CAP_HEIGHT[TextStyle.ITALIC] * TUPLET_SIZE;
		float y = above ? min_y - 0.5f - th / 2 : max_y + 0.4f + th / 2; // middle of the number
		float xa = c.x;
		float xb = e.x + e.head_w;
		float mx = (xa + xb) / 2;
		bool bracket = c.tup_bracket == 1 || (c.tup_bracket == 0 && !all_beamed);
		out.text(num, mx - tw / 2, y + th / 2, TUPLET_SIZE, ITALIC);
		if (bracket)
		{
			float gap = tw / 2 + 0.3f;
			float hook = above ? 0.6f : -0.6f;
			out.bar(xa, y, mx - gap, y, TUPLET_BRACKET_THICKNESS);
			out.bar(mx + gap, y, xb, y, TUPLET_BRACKET_THICKNESS);
			out.bar(xa, y, xa, y + hook, TUPLET_BRACKET_THICKNESS);
			out.bar(xb, y, xb, y + hook, TUPLET_BRACKET_THICKNESS);
		}
	}
}

// ---------------------------------------------------------------------------------------------
// Barlines, repeats, voltas

<* Draws the barline ending a measure at x; returns where the next measure starts. *>
fn float Engraver.barline(&self, float x, Measure* m, bool last, bool next_repeat_forward)
{
	Engraving* out = self.out;
	float b = self.system_bottom();
	out.tag(BARLINE, self.cur_measure);
	if (m.repeat_backward)
	{
		// Dots, thin, thick.
		out.tag(REPEAT_END, self.cur_measure);
		self.repeat_dots(x - 0.6f);
		float tx = x;
		out.bar(tx, 0, tx, b, THIN_BARLINE_THICKNESS);
		float kx = tx + THIN_THICK_BARLINE_SEPARATION + THICK_BARLINE_THICKNESS / 2;
		out.bar(kx, 0, kx, b, THICK_BARLINE_THICKNESS);
		x = kx + THICK_BARLINE_THICKNESS / 2;
		if (next_repeat_forward)
		{
			// :||: shares the thick line.
			out.tag(REPEAT_START, self.cur_measure);
			float tx2 = x + THIN_THICK_BARLINE_SEPARATION;
			out.bar(tx2, 0, tx2, b, THIN_BARLINE_THICKNESS);
			self.repeat_dots(tx2 + 0.3f);
			return tx2 + 0.8f;
		}
		return x;
	}
	if (next_repeat_forward) return self.repeat_sign(x, false);
	BarStyle style = m.bar_style;
	if (last && style == REGULAR) style = FINAL;
	switch (style)
	{
		case DOUBLE:
			out.bar(x, 0, x, b, THIN_BARLINE_THICKNESS);
			out.bar(x + BARLINE_SEPARATION, 0, x + BARLINE_SEPARATION, b, THIN_BARLINE_THICKNESS);
			return x + BARLINE_SEPARATION;
		case FINAL:
			out.bar(x, 0, x, b, THIN_BARLINE_THICKNESS);
			float kx = x + THIN_THICK_BARLINE_SEPARATION + THICK_BARLINE_THICKNESS / 2;
			out.bar(kx, 0, kx, b, THICK_BARLINE_THICKNESS);
			return kx + THICK_BARLINE_THICKNESS / 2;
		case HEAVY:
			out.bar(x, 0, x, b, THICK_BARLINE_THICKNESS);
			return x + THICK_BARLINE_THICKNESS / 2;
		case HEAVY_LIGHT:
			out.bar(x, 0, x, b, THICK_BARLINE_THICKNESS);
			float tx = x + THICK_BARLINE_THICKNESS / 2 + THIN_THICK_BARLINE_SEPARATION;
			out.bar(tx, 0, tx, b, THIN_BARLINE_THICKNESS);
			return tx;
		case NONE:
			return x;
		default:
			out.bar(x, 0, x, b, THIN_BARLINE_THICKNESS);
			return x;
	}
}

<* Heavy-light barline with dots (repeat start) at x. Returns the x after it. *>
fn float Engraver.repeat_sign(&self, float x, bool at_start)
{
	Engraving* out = self.out;
	float b = self.system_bottom();
	out.tag(REPEAT_START, self.cur_measure);
	float kx = x + THICK_BARLINE_THICKNESS / 2;
	out.bar(kx, 0, kx, b, THICK_BARLINE_THICKNESS);
	float tx = kx + THICK_BARLINE_THICKNESS / 2 + THIN_THICK_BARLINE_SEPARATION;
	out.bar(tx, 0, tx, b, THIN_BARLINE_THICKNESS);
	self.repeat_dots(tx + 0.3f);
	return tx + 0.8f;
}

fn void Engraver.repeat_dots(&self, float x)
{
	for (int st = 1; st <= self.out.staves; st++)
	{
		float top = self.staff_top(st);
		self.out.cur_staff = 0;
		self.out.cur_voice = 0;
		self.out.glyph(REPEAT_DOT, x, top + 1.5f);
		self.out.glyph(REPEAT_DOT, x, top + 2.5f);
	}
}

<* Volta brackets over measures with endings ("1.", "2."). *>
fn void Engraver.volta(&self, int box, Measure* m, float x, float bar_x, float top)
{
	Engraving* out = self.out;
	float y = VOLTA_Y;
	if (m.ending_start == START || (m.ending.len && self.volta_start < 0))
	{
		self.close_volta(x);
		self.volta_start = box;
		out.tag(VOLTA, out.measures[box].measure);
		out.bar(x + 0.2f, y, x + 0.2f, y + VOLTA_HOOK, REPEAT_ENDING_LINE_THICKNESS);
		out.text(string::tformat("%s.", m.ending), x + 0.6f, y + 0.4f + TEXT_CAP_HEIGHT[TextStyle.ROMAN] * TEXT_SIZE, TEXT_SIZE, ROMAN);
	}
	if (self.volta_start >= 0) out.tag(VOLTA, out.measures[self.volta_start].measure);
	if (self.volta_start >= 0 && m.ending.len)
	{
		out.bar(x, y, bar_x, y, REPEAT_ENDING_LINE_THICKNESS);
	}
	if (m.ending_stop != NONE && self.volta_start >= 0)
	{
		if (m.ending_stop == STOP) out.bar(bar_x - 0.2f, y, bar_x - 0.2f, y + VOLTA_HOOK, REPEAT_ENDING_LINE_THICKNESS);
		self.volta_start = -1;
	}
}

fn void Engraver.close_volta(&self, float x)
{
	self.volta_start = -1;
}

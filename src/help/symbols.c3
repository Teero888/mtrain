// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Symbol info (D178-D186): what a symbol in the sheet is called, what it does and how to play it (D181), plus what
 it says at this place in the piece. The texts live in the i18n files (D185): sym.<topic>.name and .text, the
 formats of the facts in sym.fact.*, and the glossary of performance words (D182) in term.<words> (lower case,
 words joined by "_", a trailing full stop dropped: "poco rit." looks up term.poco_rit, then term.poco and term.rit).
*>
module mtrain::help;
import mtrain::engrave, mtrain::score, mtrain::i18n;
import std::collections::list, std::math;

struct SymbolInfo
{
	String topic;       // sym.<topic>.name / .text
	String name;
	String text;
	List{String} facts; // about this place in the piece
	bool ready;
}

fn void SymbolInfo.free(&self)
{
	if (!self.ready) return;
	free(self.topic);
	free(self.name);
	free(self.text);
	foreach (f : self.facts) free(f);
	self.facts.free();
	*self = {};
}

fn void SymbolInfo.set_topic(&self, String topic)
{
	free(self.topic);
	free(self.name);
	free(self.text);
	self.topic = topic.copy(mem);
	self.name = i18n::tr(string::tformat("sym.%s.name", topic)).copy(mem);
	self.text = i18n::tr(string::tformat("sym.%s.text", topic)).copy(mem);
}

fn void SymbolInfo.fact(&self, String f) => self.facts.push(f.copy(mem));

<* Every topic the explanations use (the tests check each has a name and a text). *>
const String[*] TOPICS = {
	"brace", "system_line",
	"clef_g", "clef_g_8va", "clef_g_8vb", "clef_f", "clef_f_8vb", "clef_c", "clef_percussion",
	"key_sig", "key_sig_cancel", "time_sig", "time_common", "time_cut",
	"barline", "barline_double", "barline_final", "barline_heavy", "barline_heavy_light", "barline_dashed",
	"repeat_start", "repeat_end", "volta", "segno", "coda", "da_capo", "dal_segno", "fine", "to_coda", "bar_number",
	"note_breve", "note_whole", "note_half", "note_quarter", "note_eighth", "note_16th", "note_32nd", "note_64th",
	"note_128th", "appoggiatura", "acciaccatura",
	"accidental_sharp", "accidental_flat", "accidental_natural", "accidental_double_sharp", "accidental_double_flat",
	"dot", "double_dot", "stem", "flag", "beam", "ledger_line", "tie", "tuplet", "triplet",
	"staccato", "staccatissimo", "tenuto", "accent", "marcato", "stress", "fermata",
	"trill", "turn", "turn_inverted", "turn_delayed", "turn_inverted_delayed", "mordent", "mordent_upper",
	"ornament_accidental", "arpeggio", "arpeggio_down", "non_arpeggio", "tremolo", "tremolo_two", "fingering",
	"rest_breve", "rest_whole", "rest_half", "rest_quarter", "rest_eighth", "rest_16th", "rest_32nd", "rest_64th",
	"rest_128th", "rest_measure", "slur",
	"dyn_ppp", "dyn_pp", "dyn_p", "dyn_mp", "dyn_mf", "dyn_f", "dyn_ff", "dyn_fff", "dyn_fp", "dyn_sf", "dyn_sfz",
	"dyn_sffz", "dyn_sfp", "dyn_fz", "dyn_rf", "dyn_rfz", "dyn_other",
	"words", "tempo_words", "metronome", "cresc_hairpin", "dim_hairpin",
	"ottava_alta", "ottava_bassa", "quindicesima_alta", "quindicesima_bassa", "trill_line",
	"pedal", "pedal_line", "pedal_change", "pedal_release", "unknown",
};

const String[*] DYNAMIC_TOPICS = { "ppp", "pp", "p", "mp", "mf", "f", "ff", "fff", "fp", "sf", "sfz", "sffz", "sfp", "fz",
                                   "rf", "rfz" };

<* Text for i18n key `key` used as a format (the facts' wording is translated with the rest). *>
fn String tf(String key, args...) => string::tformat(i18n::tr(key), ...args);

// ---------------------------------------------------------------------------------------------
// Pitches, lengths, places

const int[7] STEP_SEMI = { 0, 2, 4, 5, 7, 9, 11 };

<* "C♯4" / "Cis4" (D282); middle C says so. *>
fn String pitch_text(int step, int alter, int octave)
{
	String p = string::tformat("%s%d", i18n::note_name(math::clamp(step, 0, 6), alter), octave);
	if (step == 0 && alter == 0 && octave == 4) return tf("sym.fact.middle_c", p);
	return p;
}

fn String note_pitch(Note* n) => pitch_text(n.step, n.alter, n.octave);

<* A MIDI pitch written on the letter `d` (octave * 7 + step): the neighbour notes of ornaments. *>
fn String midi_on_step(int midi, int d)
{
	int step = (d % 7 + 7) % 7;
	int octave = (d - step) / 7;
	int natural = (octave + 1) * 12 + STEP_SEMI[step];
	return pitch_text(step, math::clamp(midi - natural, -2, 2), octave);
}

fn long gcd(long a, long b)
{
	while (b != 0)
	{
		long t = a % b;
		a = b;
		b = t;
	}
	return a < 0 ? -a : a;
}

<* "3", "1/2", "1 1/2". *>
fn String fraction(long num, long den)
{
	if (den <= 0) return "?";
	long g = gcd(num, den);
	if (g > 0)
	{
		num /= g;
		den /= g;
	}
	long whole = num / den;
	long rem = num % den;
	if (rem == 0) return string::tformat("%d", whole);
	if (whole == 0) return string::tformat("%d/%d", rem, den);
	return string::tformat("%d %d/%d", whole, rem, den);
}

<* Ticks of one beat in a measure: the time signature's bottom number says which note is a beat. *>
fn long beat_ticks(Score* s, Measure* m) => (long)s.ppq * 4 / math::max((long)m.time.beat_type, 1L);

fn String beats_text(long ticks, long beat) => tf(ticks > beat ? "sym.fact.beats" : "sym.fact.beat", fraction(ticks, beat));

<* Key part of a note value: "quarter", "16th", ... *>
fn String type_key(NoteType t)
{
	switch (t)
	{
		case MAXIMA: case LONG: case BREVE: return "breve";
		case WHOLE: return "whole";
		case HALF: return "half";
		case EIGHTH: return "eighth";
		case N16TH: return "16th";
		case N32ND: return "32nd";
		case N64TH: return "64th";
		case N128TH: case N256TH: return "128th";
		default: return "quarter";
	}
}

<* "quarter note" (sym.unit.<type>). *>
fn String unit_name(NoteType t) => i18n::tr(string::tformat("sym.unit.%s", type_key(t)));

fn NoteType beat_type_unit(int beat_type)
{
	switch (beat_type)
	{
		case 1: return WHOLE;
		case 2: return HALF;
		case 8: return EIGHTH;
		case 16: return N16TH;
		case 32: return N32ND;
		default: return QUARTER;
	}
}

<* Length of a note value without dots or tuplets. *>
fn long type_ticks(NoteType t, int ppq)
{
	long whole = (long)ppq * 4;
	switch (t)
	{
		case MAXIMA: case LONG: case BREVE: return whole * 2;
		case WHOLE: return whole;
		case HALF: return whole / 2;
		case EIGHTH: return whole / 8;
		case N16TH: return whole / 16;
		case N32ND: return whole / 32;
		case N64TH: return whole / 64;
		case N128TH: return whole / 128;
		case N256TH: return whole / 256;
		default: return whole / 4;
	}
}

<* The value a note is written as (MIDI imports have none: it comes from the length, as the engraver does). *>
fn NoteType written_type(Score* s, Note* n, char* dots)
{
	*dots = n.dots;
	if (n.type != NONE) return n.type;
	if (n.grace) return EIGHTH;
	return engrave::type_from_duration(n.duration, s.ppq, dots);
}

fn Measure* measure_of(Score* s, int mi) => &s.measures[math::clamp(mi, 0, (int)s.measures.len() - 1)];

<* "Bar 12, beat 3" for a tick in measure mi. *>
fn String position_text(Score* s, int mi, long tick)
{
	Measure* m = measure_of(s, mi);
	long beat = beat_ticks(s, m);
	if (tick >= m.tick + m.length) return tf("sym.fact.bar_end", m.number); // a mark written at the barline
	return tf("sym.fact.position", m.number, fraction(math::max(tick - m.tick, 0L) + beat, beat));
}

<* "In bar 4" or "Bars 4-7" for a tick range. *>
fn String bars_text(Score* s, long from, long to)
{
	int a = math::max(s.measure_at(from), 0);
	int b = math::max(s.measure_at(math::max(to - 1, from)), a);
	if (a == b) return tf("sym.fact.in_bar", measure_of(s, a).number);
	return tf("sym.fact.bars", measure_of(s, a).number, measure_of(s, b).number);
}

fn String hand_text(Hand h) => i18n::tr(h == RIGHT ? "sym.fact.right_hand" : "sym.fact.left_hand");
fn String staff_text(int staff) => i18n::tr(staff <= 1 ? "sym.fact.staff_upper" : "sym.fact.staff_lower");

<* Octaves the notes of a staff are written lower (8va: 1) or higher (8vb: -1) at a tick. *>
fn int ottava_shift(Score* s, int staff, long tick)
{
	foreach (&sp : s.spans)
	{
		if (sp.tick > tick) break;
		if (sp.kind == OTTAVA && sp.staff == staff && tick < sp.end) return sp.shift;
	}
	return 0;
}

<* The notes of n's chord (same onset, staff, voice), top to bottom, as "E5, C5, G4". *>
fn String chord_pitches(Score* s, Note* n, int* count)
{
	List{Note*} ns;
	ns.init(tmem);
	foreach (&o : s.notes)
	{
		if (o.tick == n.tick && o.staff == n.staff && o.voice == n.voice && o.grace == n.grace) ns.push(o);
	}
	// Highest first.
	for (sz a = 1; a < ns.len(); a++)
	{
		for (sz b = a; b > 0 && ns[b].midi > ns[b - 1].midi; b--)
		{
			Note* t = ns[b];
			ns[b] = ns[b - 1];
			ns[b - 1] = t;
		}
	}
	DString d;
	d.init(tmem);
	foreach (i, o : ns)
	{
		if (i) d.append(", ");
		d.append(note_pitch(o));
	}
	*count = (int)ns.len();
	return d.str_view();
}

// ---------------------------------------------------------------------------------------------
// Describing an item

<* Fills info for item `item` of e (engraved from s). tempo_pct: the player's tempo setting (metronome marks). *>
fn void describe(SymbolInfo* info, Score* s, Engraving* e, int item, float tempo_pct = 100)
{
	info.free();
	info.facts.init(mem);
	info.ready = true;
	info.set_topic("unknown");
	if (item < 0 || item >= e.items.len()) return;
	Item* it = &e.items[item];
	int ref = it.ref;
	switch (it.what)
	{
		case BRACE: info.set_topic("brace");
		case SYSTEM_LINE: info.set_topic("system_line");
		case CLEF: case KEY_SIG: case TIME_SIG: case BARLINE: case REPEAT_START: case REPEAT_END: case VOLTA: case SEGNO:
		case CODA: case JUMP: case BAR_NUMBER:
			if (ref < 0 || ref >= s.measures.len()) return;
			describe_measure_mark(info, s, it, ref);
		case NOTEHEAD: case ACCIDENTAL: case DOT: case STEM: case FLAG: case BEAM: case LEDGER_LINE: case TIE: case TUPLET:
		case GRACE_SLASH: case ARTICULATION: case ORNAMENT: case ORNAMENT_ACCIDENTAL: case ARPEGGIO: case TREMOLO:
		case FINGERING:
			if (ref < 0 || ref >= s.notes.len()) return;
			describe_note_mark(info, s, it, ref);
		case REST: case REST_DOT: case REST_FERMATA:
			if (ref < 0 || ref >= s.rests.len()) return;
			describe_rest(info, s, it, ref);
		case SLUR:
			if (ref < 0 || ref >= s.slurs.len()) return;
			info.set_topic("slur");
			Slur* sl = &s.slurs[ref];
			if (sl.from < 0 || sl.to < 0 || sl.from >= s.notes.len() || sl.to >= s.notes.len()) return;
			Note* a = &s.notes[sl.from];
			Note* b = &s.notes[sl.to];
			info.fact(tf("sym.fact.slur_range", note_pitch(a), measure_of(s, a.measure).number, note_pitch(b),
			             measure_of(s, b.measure).number));
		case DYNAMIC: case WORDS: case METRONOME:
			if (ref < 0 || ref >= s.directions.len()) return;
			describe_direction(info, s, it, ref, tempo_pct);
		case HAIRPIN: case OTTAVA: case TRILL_LINE:
			if (ref < 0 || ref >= s.spans.len()) return;
			describe_span(info, s, it, ref);
		case PEDAL: case PEDAL_CHANGE: case PEDAL_RELEASE:
			if (ref < 0 || ref >= s.pedal_marks.len()) return;
			describe_pedal(info, s, it, ref);
		case NONE:
			return;
	}
}

fn String clef_topic(Sym g)
{
	switch (g)
	{
		case G_CLEF: case G_CLEF_CHANGE: return "clef_g";
		case G_CLEF_8VA: return "clef_g_8va";
		case G_CLEF_8VB: return "clef_g_8vb";
		case F_CLEF: case F_CLEF_CHANGE: return "clef_f";
		case F_CLEF_8VB: return "clef_f_8vb";
		case C_CLEF: case C_CLEF_CHANGE: return "clef_c";
		default: return "clef_percussion";
	}
}

// The keys by their signature, -7..7 fifths: the tonic's step (0..6 = C..B) and alteration.
const int[15] MAJOR_STEP = { 0, 4, 1, 5, 2, 6, 3, 0, 4, 1, 5, 2, 6, 3, 0 };
const int[15] MAJOR_ALTER = { -1, -1, -1, -1, -1, -1, 0, 0, 0, 0, 0, 0, 0, 1, 1 };
const int[15] MINOR_STEP = { 5, 2, 6, 3, 0, 4, 1, 5, 2, 6, 3, 0, 4, 1, 5 };
const int[15] MINOR_ALTER = { -1, -1, -1, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1 };
const int[7] SHARP_ORDER = { 3, 0, 4, 1, 5, 2, 6 }; // F C G D A E B
const int[7] FLAT_ORDER = { 6, 2, 5, 1, 4, 0, 3 };  // B E A D G C F

fn void describe_measure_mark(SymbolInfo* info, Score* s, Item* it, int mi)
{
	Measure* m = &s.measures[mi];
	switch (it.what)
	{
		case CLEF:
			info.set_topic(it.kind == GLYPH ? clef_topic(it.sym) : "clef_g");
			info.fact(staff_text(it.staff));
			if (it.kind == GLYPH && (it.sym == G_CLEF_CHANGE || it.sym == F_CLEF_CHANGE || it.sym == C_CLEF_CHANGE))
			{
				info.fact(i18n::tr("sym.fact.clef_change"));
			}
		case KEY_SIG:
			int fifths = math::clamp((int)m.key.fifths, -7, 7);
			int n = math::abs(fifths);
			info.set_topic(n == 0 ? "key_sig_cancel" : "key_sig");
			if (n > 0)
			{
				DString notes;
				notes.init(tmem);
				for (int i = 0; i < n; i++)
				{
					if (i) notes.append(", ");
					notes.append(i18n::note_name(fifths > 0 ? SHARP_ORDER[i] : FLAT_ORDER[i], fifths > 0 ? 1 : -1));
				}
				info.fact(tf(fifths > 0 ? (n == 1 ? "sym.fact.key_sharp" : "sym.fact.key_sharps") : (n == 1 ? "sym.fact.key_flat" : "sym.fact.key_flats"), n,
				             notes.str_view()));
			}
			String major = i18n::key_name(MAJOR_STEP[fifths + 7], MAJOR_ALTER[fifths + 7], false);
			String minor = i18n::key_name(MINOR_STEP[fifths + 7], MINOR_ALTER[fifths + 7], true);
			info.fact(m.key.minor ? tf("sym.fact.key_minor", minor, major) : tf("sym.fact.key_major", major, minor));
		case TIME_SIG:
			info.set_topic(m.time_symbol == 'c' ? "time_common" : (m.time_symbol == '|' ? "time_cut" : "time_sig"));
			info.fact(tf("sym.fact.time_beats", m.time.beats, unit_name(beat_type_unit(m.time.beat_type))));
			if (m.time.beat_type >= 8 && m.time.beats % 3 == 0 && m.time.beats > 3)
			{
				info.fact(tf("sym.fact.time_compound", m.time.beats / 3));
			}
		case BARLINE:
			BarStyle st = m.bar_style;
			if (st == REGULAR && mi == s.measures.len() - 1) st = FINAL;
			switch (st)
			{
				case DOUBLE: info.set_topic("barline_double");
				case FINAL: info.set_topic("barline_final");
				case HEAVY: info.set_topic("barline_heavy");
				case HEAVY_LIGHT: info.set_topic("barline_heavy_light");
				case DASHED: info.set_topic("barline_dashed");
				default: info.set_topic("barline");
			}
			info.fact(tf("sym.fact.bar_end", m.number));
		case REPEAT_START:
			info.set_topic("repeat_start");
			info.fact(tf("sym.fact.bar", m.number));
		case REPEAT_END:
			info.set_topic("repeat_end");
			info.fact(tf("sym.fact.repeat_times", m.repeat_times > 1 ? (int)m.repeat_times : 2));
		case VOLTA:
			info.set_topic("volta");
			if (m.ending.len) info.fact(tf("sym.fact.volta", m.ending));
		case SEGNO:
			info.set_topic("segno");
			info.fact(tf("sym.fact.bar", m.number));
		case CODA:
			info.set_topic("coda");
			info.fact(tf("sym.fact.bar", m.number));
		case JUMP:
			info.set_topic(m.da_capo ? "da_capo" : (m.dal_segno ? "dal_segno" : (m.fine ? "fine" : "to_coda")));
			info.fact(tf("sym.fact.bar", m.number));
		case BAR_NUMBER:
			info.set_topic("bar_number");
			info.fact(tf("sym.fact.bar", m.number));
		default:
			break;
	}
}

fn String articulation_topic(Sym g)
{
	switch (g)
	{
		case STACCATO_ABOVE: case STACCATO_BELOW: return "staccato";
		case STACCATISSIMO_ABOVE: case STACCATISSIMO_BELOW: return "staccatissimo";
		case TENUTO_ABOVE: case TENUTO_BELOW: return "tenuto";
		case ACCENT_ABOVE: case ACCENT_BELOW: return "accent";
		case MARCATO_ABOVE: case MARCATO_BELOW: return "marcato";
		case STRESS_ABOVE: case STRESS_BELOW: return "stress";
		default: return "fermata";
	}
}

fn String ornament_topic(Note* n)
{
	uint o = n.ornaments;
	if (o & score::ORN_TRILL) return "trill";
	if (o & score::ORN_DELAYED_TURN) return "turn_delayed";
	if (o & score::ORN_INVERTED_DELAYED_TURN) return "turn_inverted_delayed";
	if (o & score::ORN_TURN) return "turn";
	if (o & score::ORN_INVERTED_TURN) return "turn_inverted";
	if (o & score::ORN_INVERTED_MORDENT) return "mordent_upper";
	return "mordent";
}

fn String accidental_topic(Sym g, int alter)
{
	switch (g)
	{
		case ACCIDENTAL_SHARP: case ACCIDENTAL_NATURAL_SHARP: return "accidental_sharp";
		case ACCIDENTAL_FLAT: case ACCIDENTAL_NATURAL_FLAT: return "accidental_flat";
		case ACCIDENTAL_NATURAL: return "accidental_natural";
		case ACCIDENTAL_DOUBLE_SHARP: return "accidental_double_sharp";
		case ACCIDENTAL_DOUBLE_FLAT: return "accidental_double_flat";
		default:
			switch (alter)
			{
				case 2: return "accidental_double_sharp";
				case 1: return "accidental_sharp";
				case -1: return "accidental_flat";
				case -2: return "accidental_double_flat";
				default: return "accidental_natural";
			}
	}
}

struct MarkBit
{
	uint bit;
	String topic;
}

<* The marks on a note, by name ("staccato, accent"), or "". *>
fn String marks_text(Note* n)
{
	DString d;
	d.init(tmem);
	MarkBit[*] arts = { { score::ART_STACCATO, "staccato" }, { score::ART_STACCATISSIMO, "staccatissimo" },
	                { score::ART_TENUTO, "tenuto" }, { score::ART_ACCENT, "accent" }, { score::ART_MARCATO, "marcato" },
	                { score::ART_STRESS, "stress" }, { score::ART_FERMATA, "fermata" } };
	foreach (b : arts)
	{
		if (!(n.articulations & b.bit)) continue;
		if (d.len()) d.append(", ");
		d.append(i18n::tr(string::tformat("sym.%s.name", b.topic)));
	}
	uint orn_bits = score::ORN_TRILL | score::ORN_TURN | score::ORN_INVERTED_TURN | score::ORN_MORDENT
	              | score::ORN_INVERTED_MORDENT | score::ORN_DELAYED_TURN | score::ORN_INVERTED_DELAYED_TURN;
	if (n.ornaments & orn_bits)
	{
		if (d.len()) d.append(", ");
		d.append(i18n::tr(string::tformat("sym.%s.name", ornament_topic(n))));
	}
	return d.str_view();
}

<* How a turn or mordent is played (D163), as "D5 - C5 - B4 - C5"; "" for other notes. *>
fn String ornament_sequence(Score* s, Note* n)
{
	int d = (int)n.octave * 7 + n.step;
	String main = note_pitch(n);
	String up = midi_on_step(s.ornament_neighbour(n.id, true), d + 1);
	String down = midi_on_step(s.ornament_neighbour(n.id, false), d - 1);
	uint o = n.ornaments;
	if (o & score::ORN_TURN) return string::tformat("%s - %s - %s - %s", up, main, down, main);
	if (o & score::ORN_INVERTED_TURN) return string::tformat("%s - %s - %s - %s", down, main, up, main);
	if (o & score::ORN_DELAYED_TURN) return string::tformat("%s - %s - %s - %s - %s", main, up, main, down, main);
	if (o & score::ORN_INVERTED_DELAYED_TURN) return string::tformat("%s - %s - %s - %s - %s", main, down, main, up, main);
	if (o & score::ORN_MORDENT) return string::tformat("%s - %s - %s", main, down, main);
	if (o & score::ORN_INVERTED_MORDENT) return string::tformat("%s - %s - %s", main, up, main);
	return "";
}

fn String finger_name(int f) => i18n::tr(string::tformat("sym.finger.%d", math::clamp(f, 1, 5)));

<* The facts every note gets: pitch, length, place, hand, finger, chord, ties, marks. *>
fn void note_facts(SymbolInfo* info, Score* s, Note* n)
{
	Measure* m = measure_of(s, n.measure);
	long beat = beat_ticks(s, m);
	info.fact(tf("sym.fact.pitch", note_pitch(n)));
	int shift = ottava_shift(s, n.staff, n.tick);
	if (shift != 0) info.fact(tf("sym.fact.written_ottava", pitch_text(n.step, n.alter, n.octave - shift)));
	if (!n.grace && n.duration > 0)
	{
		info.fact(tf("sym.fact.length", beats_text(n.duration, beat), unit_name(beat_type_unit(m.time.beat_type)),
		             m.time.beats, m.time.beat_type));
	}
	if (n.tuplet_actual) info.fact(tf("sym.fact.tuplet", n.tuplet_actual, n.tuplet_normal ? n.tuplet_normal : 2));
	info.fact(position_text(s, n.measure, n.tick));
	info.fact(tf("sym.fact.hand", hand_text(n.hand)));
	if (n.fingering) info.fact(tf("sym.fact.finger", n.fingering, finger_name(n.fingering)));
	int count;
	String pitches = chord_pitches(s, n, &count);
	if (count > 1) info.fact(tf("sym.fact.chord", count, pitches));
	if (n.tie_start) info.fact(i18n::tr("sym.fact.tie_start"));
	if (n.tie_stop) info.fact(i18n::tr("sym.fact.tie_stop"));
	String marks = marks_text(n);
	if (marks.len) info.fact(tf("sym.fact.marked", marks));
}

fn void describe_note_mark(SymbolInfo* info, Score* s, Item* it, int ni)
{
	Note* n = &s.notes[ni];
	char dots;
	NoteType t = written_type(s, n, &dots);
	Measure* m = measure_of(s, n.measure);
	long beat = beat_ticks(s, m);
	switch (it.what)
	{
		case NOTEHEAD:
			info.set_topic(n.grace ? (n.grace_slash ? "acciaccatura" : "appoggiatura") : string::tformat("note_%s", type_key(t)));
			if (dots && !n.grace) info.fact(tf(dots > 1 ? "sym.fact.double_dotted" : "sym.fact.dotted", unit_name(t)));
			note_facts(info, s, n);
		case ACCIDENTAL:
			info.set_topic(accidental_topic(it.kind == GLYPH ? it.sym : ACCIDENTAL_PARENS_LEFT, n.alter));
			info.fact(tf("sym.fact.pitch", note_pitch(n)));
			info.fact(tf("sym.fact.accidental_bar", m.number));
			if (n.accidental_cautionary) info.fact(i18n::tr("sym.fact.cautionary"));
		case DOT:
			info.set_topic(dots > 1 ? "double_dot" : "dot");
			long base = type_ticks(t, s.ppq);
			long dotted = base;
			long add = base;
			for (int i = 0; i < dots; i++)
			{
				add /= 2;
				dotted += add;
			}
			info.fact(tf("sym.fact.dot_value", unit_name(t), beats_text(dotted, beat), beats_text(base, beat)));
		case STEM:
			info.set_topic("stem");
			info.fact(tf("sym.fact.stem_of", unit_name(t)));
		case FLAG:
			info.set_topic("flag");
			info.fact(tf("sym.fact.flag_of", unit_name(t)));
		case BEAM:
			info.set_topic("beam");
			info.fact(tf("sym.fact.beam_note", unit_name(t)));
		case LEDGER_LINE:
			info.set_topic("ledger_line");
			int count;
			info.fact(tf("sym.fact.notes_here", chord_pitches(s, n, &count)));
		case TIE:
			info.set_topic("tie");
			info.fact(tf("sym.fact.tie_hold", note_pitch(n)));
			info.fact(position_text(s, n.measure, n.tick));
		case TUPLET:
			int a = n.tuplet_actual ? n.tuplet_actual : 3;
			int b = n.tuplet_normal ? n.tuplet_normal : 2;
			info.set_topic(a == 3 && b == 2 ? "triplet" : "tuplet");
			info.fact(tf("sym.fact.tuplet", a, b));
			info.fact(position_text(s, n.measure, n.tick));
		case GRACE_SLASH:
			info.set_topic("acciaccatura");
			info.fact(tf("sym.fact.pitch", note_pitch(n)));
		case ARTICULATION:
			info.set_topic(it.kind == GLYPH ? articulation_topic(it.sym) : "accent");
			info.fact(tf("sym.fact.on_note", note_pitch(n), m.number));
		case ORNAMENT:
			info.set_topic(ornament_topic(n));
			info.fact(tf("sym.fact.on_note", note_pitch(n), m.number));
			if (n.ornaments & score::ORN_TRILL)
			{
				int d = (int)n.octave * 7 + n.step;
				info.fact(tf("sym.fact.trill_notes", note_pitch(n), midi_on_step(s.ornament_neighbour(n.id, true), d + 1)));
			}
			else
			{
				String seq = ornament_sequence(s, n);
				if (seq.len) info.fact(tf("sym.fact.played_as", seq));
			}
		case ORNAMENT_ACCIDENTAL:
			info.set_topic("ornament_accidental");
			int d = (int)n.octave * 7 + n.step;
			if (n.orn_acc_above != NONE) info.fact(tf("sym.fact.orn_upper", midi_on_step(s.ornament_neighbour(n.id, true), d + 1)));
			if (n.orn_acc_below != NONE) info.fact(tf("sym.fact.orn_lower", midi_on_step(s.ornament_neighbour(n.id, false), d - 1)));
		case ARPEGGIO:
			uint o = n.ornaments;
			info.set_topic((o & score::ORN_NON_ARPEGGIO) && !(o & score::ORN_ARPEGGIO) ? "non_arpeggio"
			               : ((o & score::ORN_ARPEGGIO_DOWN) ? "arpeggio_down" : "arpeggio"));
			int count;
			info.fact(tf("sym.fact.notes_here", chord_pitches(s, n, &count)));
			info.fact(position_text(s, n.measure, n.tick));
		case TREMOLO:
			info.set_topic(n.tremolo_type == 0 ? "tremolo" : "tremolo_two");
			int strokes = math::clamp((int)n.tremolo, 1, 4);
			NoteType[4] units = { EIGHTH, N16TH, N32ND, N64TH };
			info.fact(tf(strokes == 1 ? "sym.fact.tremolo_stroke" : "sym.fact.tremolo_strokes", strokes, unit_name(units[strokes - 1])));
			info.fact(tf("sym.fact.on_note", note_pitch(n), m.number));
		case FINGERING:
			info.set_topic("fingering");
			info.fact(tf("sym.fact.finger_hand", n.fingering, finger_name(n.fingering), hand_text(n.hand)));
			info.fact(tf("sym.fact.on_note", note_pitch(n), m.number));
		default:
			break;
	}
}

fn void describe_rest(SymbolInfo* info, Score* s, Item* it, int ri)
{
	Rest* r = &s.rests[ri];
	Measure* m = measure_of(s, r.measure);
	long beat = beat_ticks(s, m);
	char dots = r.dots;
	NoteType t = r.type;
	if (t == NONE) t = engrave::type_from_duration(r.duration, s.ppq, &dots);
	bool whole_measure = r.whole_measure || (r.duration >= m.length && t != BREVE);
	switch (it.what)
	{
		case REST_FERMATA:
			info.set_topic("fermata");
			info.fact(tf("sym.fact.on_rest", m.number));
			return;
		case REST_DOT:
			info.set_topic(dots > 1 ? "double_dot" : "dot");
		default:
			info.set_topic(whole_measure ? "rest_measure" : string::tformat("rest_%s", type_key(t)));
	}
	long len = whole_measure ? m.length : r.duration;
	if (len > 0)
	{
		info.fact(tf("sym.fact.silence", beats_text(len, beat), unit_name(beat_type_unit(m.time.beat_type)), m.time.beats,
		             m.time.beat_type));
	}
	info.fact(position_text(s, r.measure, r.tick));
	info.fact(staff_text(r.staff));
}

fn void describe_direction(SymbolInfo* info, Score* s, Item* it, int di, float tempo_pct)
{
	Direction* d = &s.directions[di];
	switch (d.kind)
	{
		case DYNAMIC:
			String topic = "dyn_other";
			foreach (k : DYNAMIC_TOPICS) if (k == d.text) topic = string::tformat("dyn_%s", k);
			info.set_topic(topic);
		case WORDS:
			info.set_topic(d.tempo ? "tempo_words" : "words");
			glossary(info, d.text);
		case METRONOME:
			info.set_topic("metronome");
			String unit = unit_name(d.beat_unit == NONE ? QUARTER : d.beat_unit);
			if (d.beat_dots) unit = tf("sym.fact.dotted_unit", unit);
			info.fact(tf("sym.fact.metronome", engrave::fmt_bpm(d.per_minute), unit));
			if (math::abs(tempo_pct - 100) > 0.5f)
			{
				info.fact(tf("sym.fact.metronome_now", (int)math::round(tempo_pct), engrave::fmt_bpm(d.per_minute * tempo_pct / 100)));
			}
	}
	info.fact(position_text(s, d.measure, d.tick));
	info.fact(staff_text(d.staff));
	(void)it;
}

fn void describe_span(SymbolInfo* info, Score* s, Item* it, int si)
{
	Span* sp = &s.spans[si];
	switch (sp.kind)
	{
		case CRESCENDO: info.set_topic("cresc_hairpin");
		case DIMINUENDO: info.set_topic("dim_hairpin");
		case TRILL_LINE: info.set_topic("trill_line");
		case OTTAVA:
			switch (sp.shift)
			{
				case 2: info.set_topic("quindicesima_alta");
				case -1: info.set_topic("ottava_bassa");
				case -2: info.set_topic("quindicesima_bassa");
				default: info.set_topic("ottava_alta");
			}
	}
	info.fact(bars_text(s, sp.tick, sp.end));
	info.fact(staff_text(sp.staff));
	(void)it;
}

fn int pedal_bar(Score* s, PedalMark* pm) => pm.measure >= 0 ? pm.measure : math::max(s.measure_at(pm.tick), 0);

fn void describe_pedal(SymbolInfo* info, Score* s, Item* it, int pi)
{
	PedalMark* pm = &s.pedal_marks[pi];
	switch (it.what)
	{
		case PEDAL:
			info.set_topic(it.kind == GLYPH ? "pedal" : "pedal_line");
			info.fact(tf("sym.fact.pedal_down", measure_of(s, pedal_bar(s, pm)).number));
			for (sz k = (sz)pi + 1; k < s.pedal_marks.len(); k++)
			{
				PedalMark* q = &s.pedal_marks[k];
				if (q.kind != STOP) continue;
				info.fact(tf("sym.fact.pedal_up", measure_of(s, pedal_bar(s, q)).number));
				break;
			}
		case PEDAL_CHANGE:
			info.set_topic("pedal_change");
			info.fact(position_text(s, pedal_bar(s, pm), pm.tick));
		default:
			info.set_topic("pedal_release");
			info.fact(position_text(s, pedal_bar(s, pm), pm.tick));
	}
}

// ---------------------------------------------------------------------------------------------
// Glossary (D182)

<* A word as the glossary looks it up: lower case, without surrounding punctuation or a trailing full stop. *>
fn String glossary_word(String w)
{
	String t = w.trim(" ,;:()[]\"!?«»");
	while (t.len > 0 && t[^1] == '.') t = t[:t.len - 1];
	return t.to_lower_tcopy();
}

<* One fact per known term in the text ("rit.: ritardando, gradually slower"); unknown words say so. *>
fn void glossary(SymbolInfo* info, String text)
{
	String[] words = text.tsplit(" ", skip_empty: true);
	String[] keys = mem::temp_array(String, words.len);
	foreach (i, w : words) keys[i] = glossary_word(w);
	DString unknown;
	unknown.init(tmem);
	bool found = false;
	for (sz i = 0; i < words.len;)
	{
		if (keys[i].len == 0)
		{
			i++;
			continue;
		}
		sz took = 0;
		for (sz n = math::min(words.len - i, (sz)4); n > 0 && !took; n--)
		{
			String key = string::tformat("term.%s", string::join(tmem, keys[i:n], "_"));
			String meaning = i18n::tr(key);
			if (meaning == key) continue;
			String shown = string::join(tmem, words[i:n], " ").trim(" ,;:()[]\"");
			info.fact(string::tformat("%s: %s", shown, meaning));
			took = n;
		}
		if (took)
		{
			found = true;
			i += took;
			continue;
		}
		if (unknown.len()) unknown.append(" ");
		unknown.append(words[i].trim(" ,;:()[]\""));
		i++;
	}
	if (!found)
	{
		info.fact(i18n::tr("sym.fact.words_unknown"));
	}
	else if (unknown.len())
	{
		info.fact(tf("sym.fact.words_other", unknown.str_view()));
	}
}

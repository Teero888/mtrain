// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 MusicXML importer (D04): score-partwise files (.musicxml / .xml) and compressed .mxl archives.
 The first part is imported (a piano part with two staves: upper staff = right hand, lower = left, D23; notes a
 voice draws on its other staff keep the hand of its own staff, D165).
 Divisions of all measures are unified into one tick resolution (their least common multiple).
 Besides the notes: slurs, ornaments, articulations, fingering, dynamics, hairpins, words, metronome marks,
 ottava lines and pedal marks (D33). How it sounds follows the marks (D164): dynamics and hairpins set the
 velocities, articulations the lengths and accents.
*>
module mtrain::importer;
import mtrain::score;
import std::io, std::collections::list, std::math, std::sort, std::encoding::xml, std::compression::zip;

faultdef NOT_MUSICXML, UNSUPPORTED_MUSICXML, NO_PARTS;

fn XmlNode* child(XmlNode* n, String name) @private
{
	if (!n) return null;
	foreach (c : n.children)
	{
		if (c.kind == START_ELEMENT && c.name == name) return c;
	}
	return null;
}

fn String child_text(XmlNode* n, String name, String def = "") @private
{
	XmlNode* c = child(n, name);
	if (!c) return def;
	return (c.text() ?? def).trim();
}

fn int child_int(XmlNode* n, String name, int def = 0) @private => child_text(n, name).to_int() ?? def;
fn double child_double(XmlNode* n, String name, double def = 0) @private => child_text(n, name).to_double() ?? def;
fn String attr(XmlNode* n, String name, String def = "") @private => n ? (n.attr(name) ?? def) : def;

<* Depth-first search for the first element with this name. *>
fn XmlNode* find_deep(XmlNode* n, String name) @private
{
	if (!n) return null;
	if (n.kind == START_ELEMENT && n.name == name) return n;
	foreach (c : n.children)
	{
		XmlNode* f = find_deep(c, name);
		if (f) return f;
	}
	return null;
}

<* All text below n (words split over several text nodes). *>
fn void collect_text(XmlNode* n, DString* out) @private
{
	if (!n) return;
	if (n.kind == TEXT)
	{
		out.append(n.value);
		return;
	}
	if (n.kind != START_ELEMENT) return;
	foreach (c : n.children) collect_text(c, out);
}

fn long gcd(long a, long b) @private
{
	while (b != 0)
	{
		long t = a % b;
		a = b;
		b = t;
	}
	return a;
}

const NoteType[*] TYPE_ORDER = { MAXIMA, LONG, BREVE, WHOLE, HALF, QUARTER, EIGHTH, N16TH, N32ND, N64TH, N128TH, N256TH };
const String[*] TYPE_NAMES = { "maxima", "long", "breve", "whole", "half", "quarter", "eighth", "16th", "32nd", "64th", "128th", "256th" };

fn NoteType parse_type(String s) @private
{
	foreach (i, name : TYPE_NAMES)
	{
		if (name == s) return TYPE_ORDER[i];
	}
	return NONE;
}

fn Accidental parse_accidental(String s) @private
{
	switch (s.trim())
	{
		case "sharp": return SHARP;
		case "flat": return FLAT;
		case "natural": return NATURAL;
		case "double-sharp": case "sharp-sharp": return DOUBLE_SHARP;
		case "flat-flat": case "double-flat": return DOUBLE_FLAT;
		case "natural-sharp": return NATURAL_SHARP;
		case "natural-flat": return NATURAL_FLAT;
		default: return NONE;
	}
}

fn char parse_placement(XmlNode* n) @private
{
	switch (attr(n, "placement"))
	{
		case "above": return 1;
		case "below": return 2;
		default: return 0;
	}
}

<* MIDI velocity of a dynamic level (provisional mapping, PV112); -1 for marks that are not a level. *>
fn int dynamic_velocity(String name)
{
	switch (name)
	{
		case "pppppp": return 5;
		case "ppppp": return 8;
		case "pppp": return 10;
		case "ppp": return 20;
		case "pp": return 33;
		case "p": return 49;
		case "mp": return 64;
		case "mf": return 80;
		case "f": return 96;
		case "ff": return 112;
		case "fff": return 120;
		case "ffff": case "fffff": case "ffffff": return 127;
	}
	return -1;
}

<*
 A start or stop of a slur or line. They are paired after the whole file is read, in time order: a file lists
 one voice after the other, so a stop can come before its start (a hairpin under the second voice ending on the
 first voice's last note).
*>
struct SpanEvent @private
{
	long tick;
	int seq;          // document order (for equal ticks)
	bool start;
	bool slur;
	SpanKind kind;    // lines: its kind (a hairpin stop matches either kind)
	char number;
	char staff;
	char placement;
	ichar shift;
	int note;         // slurs: the note
}

struct XmlImport @private
{
	Score* score;
	long scale;        // ticks per division
	long cursor;
	long last_onset;
	int measure;       // index of the measure being read
	char grace_order;  // position of the next grace note in its group
	List{SpanEvent} events;
}

fn void XmlImport.event(&self, SpanEvent e)
{
	e.seq = (int)self.events.len();
	self.events.push(e);
}

fn int compare_events(SpanEvent* a, SpanEvent* b) @private
{
	if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
	if (a.start != b.start) return a.start ? 1 : -1; // at one tick, stops end what was open before
	return a.seq - b.seq;
}

<* Pairs starts and stops (same kind and number) in time order into Score.slurs and Score.spans. *>
fn void XmlImport.pair_events(&self, long end_tick)
{
	Score* score = self.score;
	sort::quicksort(self.events.array_view(), &compare_events);
	List{SpanEvent} open;
	open.init(mem);
	defer open.free();
	foreach (&e : self.events)
	{
		if (e.start)
		{
			open.push(*e);
			continue;
		}
		for (sz i = open.len(); i > 0; i--)
		{
			SpanEvent* o = &open[i - 1];
			if (o.slur != e.slur || o.number != e.number) continue;
			bool hairpin = (o.kind == CRESCENDO || o.kind == DIMINUENDO) && (e.kind == CRESCENDO || e.kind == DIMINUENDO);
			if (!e.slur && o.kind != e.kind && !hairpin) continue;
			if (!e.slur && o.kind == OTTAVA && e.staff && o.staff != e.staff) continue;
			if (e.slur)
			{
				if (o.note != e.note) score.slurs.push({ o.note, e.note, o.placement });
			}
			else
			{
				score.spans.push({ .kind = o.kind, .tick = o.tick, .end = math::max(e.tick, o.tick + 1), .staff = o.staff,
				                   .placement = o.placement, .shift = o.shift, .number = o.number });
			}
			open.remove_at(i - 1);
			break;
		}
	}
	// Lines never stopped end with the piece.
	foreach (&o : open)
	{
		if (o.slur) continue;
		score.spans.push({ .kind = o.kind, .tick = o.tick, .end = math::max(end_tick, o.tick + 1), .staff = o.staff,
		                   .placement = o.placement, .shift = o.shift, .number = o.number });
	}
}

fn void? import_musicxml(Score* score, String text)
{
	XmlDocument* doc = xml::parse(mem, text)!;
	defer doc.free();
	XmlNode* root = find_deep(doc.root, "score-partwise");
	if (!root)
	{
		if (find_deep(doc.root, "score-timewise")) return UNSUPPORTED_MUSICXML~;
		return NOT_MUSICXML~;
	}
	XmlNode* part = child(root, "part");
	if (!part) return NO_PARTS~;

	// Pass 1: least common multiple of all divisions -> ticks per quarter.
	long ppq = 1;
	foreach (m : part.children)
	{
		if (m.kind != START_ELEMENT || m.name != "measure") continue;
		foreach (a : m.children)
		{
			if (a.kind != START_ELEMENT || a.name != "attributes") continue;
			long d = child_int(a, "divisions");
			if (d <= 0) continue;
			long l = ppq / gcd(ppq, d) * d;
			ppq = l <= 100_000_000 ? l : math::max(ppq, d);
		}
	}
	score.init(MUSICXML, (int)ppq);
	XmlNode* work = child(root, "work");
	String title = child_text(work, "work-title");
	if (title.len == 0) title = child_text(root, "movement-title");
	score.set_title(title);
	XmlNode* ident = child(root, "identification");
	if (ident)
	{
		foreach (c : ident.children)
		{
			if (c.kind == START_ELEMENT && c.name == "creator" && attr(c, "type") == "composer") score.set_composer(score::canonical_composer(c.text() ?? ""));
		}
	}

	XmlImport im = { .score = score, .scale = ppq };
	im.events.init(mem);
	defer im.events.free();
	long divisions = 1;
	TimeSig time = { 4, 4 };
	KeySig key = {};
	long measure_start = 0;
	foreach (m : part.children)
	{
		if (m.kind != START_ELEMENT || m.name != "measure") continue;
		im.cursor = measure_start;
		im.last_onset = measure_start;
		im.measure = (int)score.measures.len();
		im.grace_order = 0;
		sz first_note = score.notes.len();
		long max_cursor = measure_start;
		Measure meas = { .tick = measure_start, .number = attr(m, "number").copy(mem), .ending = "".copy(mem) };
		foreach (e : m.children)
		{
			if (e.kind != START_ELEMENT) continue;
			switch (e.name)
			{
				case "attributes":
					long d = child_int(e, "divisions");
					if (d > 0)
					{
						divisions = d;
						im.scale = ppq / divisions;
					}
					XmlNode* k = child(e, "key");
					if (k)
					{
						key = { (ichar)child_int(k, "fifths"), child_text(k, "mode") == "minor" };
						meas.new_key = true;
					}
					XmlNode* t = child(e, "time");
					if (t)
					{
						int beats = child_text(t, "beats").to_int() ?? 4; // "3+2" style beats fall back to 4
						int beat_type = child_int(t, "beat-type", 4);
						time = { (char)math::clamp(beats, 1, 64), (char)math::clamp(beat_type, 1, 64) };
						meas.new_time = true;
						switch (attr(t, "symbol"))
						{
							case "common": meas.time_symbol = 'c';
							case "cut": meas.time_symbol = '|';
						}
					}
					int staves = child_int(e, "staves");
					if (staves > 0) score.staves = (char)math::clamp(staves, 1, 4);
					foreach (c : e.children)
					{
						if (c.kind != START_ELEMENT || c.name != "clef") continue;
						ClefChange cc = { .tick = im.cursor, .staff = (char)math::clamp(attr(c, "number").to_int() ?? 1, 1, 4),
						                  .line = (char)child_int(c, "line", 0),
						                  .octave_change = (ichar)math::clamp(child_int(c, "clef-octave-change"), -2, 2) };
						switch (child_text(c, "sign"))
						{
							case "G": cc.sign = G;
							case "F": cc.sign = F;
							case "C": cc.sign = C;
							default: cc.sign = PERCUSSION;
						}
						if (cc.line == 0) cc.line = cc.sign == G ? 2 : (cc.sign == F ? 4 : 3);
						score.clefs.push(cc);
					}
				case "note":
					im.note(e);
				case "backup":
					im.cursor -= child_int(e, "duration") * im.scale;
					if (im.cursor < measure_start) im.cursor = measure_start;
					im.grace_order = 0;
				case "forward":
					im.cursor += child_int(e, "duration") * im.scale;
					im.grace_order = 0;
				case "direction":
					im.direction(e, &meas);
				case "sound":
					im.sound(e, &meas, im.cursor);
				case "barline":
					if (attr(e, "location", "right") == "right")
					{
						switch (child_text(e, "bar-style"))
						{
							case "light-light": meas.bar_style = DOUBLE;
							case "light-heavy": meas.bar_style = FINAL;
							case "heavy-light": meas.bar_style = HEAVY_LIGHT;
							case "heavy": case "heavy-heavy": meas.bar_style = HEAVY;
							case "dashed": case "dotted": meas.bar_style = DASHED;
							case "none": meas.bar_style = NONE;
						}
					}
					XmlNode* rep = child(e, "repeat");
					if (rep)
					{
						if (attr(rep, "direction") == "forward") meas.repeat_forward = true;
						if (attr(rep, "direction") == "backward")
						{
							meas.repeat_backward = true;
							meas.repeat_times = (char)(attr(rep, "times").to_int() ?? 2);
						}
					}
					XmlNode* end = child(e, "ending");
					if (end)
					{
						free(meas.ending);
						meas.ending = attr(end, "number").copy(mem);
						switch (attr(end, "type"))
						{
							case "start": meas.ending_start = START;
							case "stop": meas.ending_stop = STOP;
							case "discontinue": meas.ending_stop = DISCONTINUE;
						}
					}
					if (child(e, "segno")) meas.segno = true;
					if (child(e, "coda")) meas.coda = true;
			}
			max_cursor = math::max(max_cursor, im.cursor);
		}
		mark_grace_after(score, first_note);
		long nominal = (long)ppq * 4 * time.beats / time.beat_type;
		// Pickup / incomplete measures are as long as their content; empty ones use the time signature.
		long length = max_cursor > measure_start ? max_cursor - measure_start : nominal;
		if (attr(m, "implicit") != "yes" && length < nominal && max_cursor > measure_start) length = nominal;
		meas.length = length;
		meas.time = time;
		meas.key = key;
		score.measures.push(meas);
		measure_start += length;
	}
	im.pair_events(measure_start);
	// Volta measures between "start" and "stop" inherit the ending numbers of the bracket.
	String open_ending = "";
	foreach (&meas : score.measures)
	{
		if (meas.ending_start == START) open_ending = meas.ending;
		if (open_ending.len && meas.ending.len == 0)
		{
			free(meas.ending);
			meas.ending = open_ending.copy(mem);
		}
		if (meas.ending_stop != NONE) open_ending = "";
	}
	cross_staff_hands(score);
	score.sort();
	score.assign_measures();
	apply_expression(score);
}

<*
 Grace notes of a voice that no ordinary note of that voice follows in the measure belong after the note
 before them (MusicXML writes "after" grace notes after their main note).
*>
fn void mark_grace_after(Score* score, sz first) @private
{
	sz n = score.notes.len();
	for (sz i = first; i < n; i++)
	{
		Note* g = &score.notes[i];
		if (!g.grace) continue;
		bool followed = false;
		bool preceded = false;
		for (sz j = i + 1; j < n && !followed; j++) followed = !score.notes[j].grace && score.notes[j].voice == g.voice;
		for (sz j = first; j < i && !preceded; j++) preceded = !score.notes[j].grace && score.notes[j].voice == g.voice;
		if (!followed && preceded) g.grace_after = true;
	}
}

fn void XmlImport.note(&self, XmlNode* e)
{
	Score* score = self.score;
	bool is_chord = child(e, "chord") != null;
	bool is_rest = child(e, "rest") != null;
	XmlNode* grace = child(e, "grace");
	bool is_grace = grace != null;
	long dur = is_grace ? 0 : child_int(e, "duration") * self.scale;
	long onset = is_chord ? self.last_onset : self.cursor;
	XmlNode* pitch = child(e, "pitch");
	if (is_rest && !is_chord)
	{
		XmlNode* rest = child(e, "rest");
		Rest r = {
			.tick = onset,
			.duration = dur,
			.staff = (char)child_int(e, "staff", 1),
			.voice = (char)child_int(e, "voice", 1),
			.type = parse_type(child_text(e, "type")),
			.whole_measure = attr(rest, "measure") == "yes",
			.measure = self.measure,
		};
		String ds = child_text(rest, "display-step");
		if (ds.len)
		{
			r.has_position = true;
			r.display_step = (char)("CDEFGAB".index_of_char(ds[0]) ?? 0);
			r.display_octave = (char)child_int(rest, "display-octave", 4);
		}
		foreach (c : e.children)
		{
			if (c.kind != START_ELEMENT) continue;
			switch (c.name)
			{
				case "dot": r.dots++;
				case "time-modification":
					r.tuplet_actual = (char)child_int(c, "actual-notes");
					r.tuplet_normal = (char)child_int(c, "normal-notes");
				case "notations":
					foreach (t : c.children)
					{
						if (t.kind != START_ELEMENT) continue;
						if (t.name == "fermata") r.fermata = true;
						if (t.name != "tuplet") continue;
						if (attr(t, "type") == "start") r.tuplet_start = true;
						if (attr(t, "type") == "stop") r.tuplet_stop = true;
					}
			}
		}
		score.rests.push(r);
	}
	if (!is_rest && pitch)
	{
		const String STEP_NAMES = "CDEFGAB";
		String step_s = child_text(pitch, "step", "C");
		int step = (int)(STEP_NAMES.index_of_char(step_s.len ? step_s[0] : 'C') ?? 0);
		int alter = (int)math::round(child_double(pitch, "alter"));
		int octave = child_int(pitch, "octave", 4);
		int staff = child_int(e, "staff", 1);
		if (is_grace && !is_chord) self.grace_order++;
		Note n = {
			.tick = onset,
			.duration = dur,
			.midi = (char)math::clamp(score::pitch_to_midi(step, alter, octave), 0, 127),
			.step = (char)step,
			.alter = (ichar)math::clamp(alter, -2, 2),
			.octave = (char)octave,
			.velocity = 80,
			.staff = (char)staff,
			.voice = (char)child_int(e, "voice", 1),
			.hand = staff <= 1 ? Hand.RIGHT : Hand.LEFT,
			.grace = is_grace,
			.grace_slash = is_grace && attr(grace, "slash") == "yes",
			.grace_order = is_grace ? self.grace_order : 0,
			.chord = is_chord,
			.type = parse_type(child_text(e, "type")),
			.measure = self.measure,
			.id = (int)score.notes.len(),
		};
		foreach (c : e.children)
		{
			if (c.kind != START_ELEMENT) continue;
			switch (c.name)
			{
				case "dot": n.dots++;
				case "tie":
					if (attr(c, "type") == "start") n.tie_start = true;
					if (attr(c, "type") == "stop") n.tie_stop = true;
				case "time-modification":
					n.tuplet_actual = (char)child_int(c, "actual-notes");
					n.tuplet_normal = (char)child_int(c, "normal-notes");
				case "accidental":
					score.has_accidentals = true;
					n.accidental = parse_accidental(c.text() ?? "");
					n.accidental_cautionary = attr(c, "cautionary") == "yes" || attr(c, "parentheses") == "yes";
				case "stem":
					score.has_stems = true;
					switch (c.text() ?? "")
					{
						case "up": n.stem = UP;
						case "down": n.stem = DOWN;
						case "none": n.stem = NONE;
					}
				case "beam":
					score.has_beams = true;
					int level = attr(c, "number", "1").to_int() ?? 1;
					if (level < 1 || level > score::MAX_BEAMS) break;
					switch ((c.text() ?? "").trim())
					{
						case "begin": n.beams[level - 1] = BEGIN;
						case "continue": n.beams[level - 1] = CONTINUE;
						case "end": n.beams[level - 1] = END;
						case "forward hook": n.beams[level - 1] = FORWARD_HOOK;
						case "backward hook": n.beams[level - 1] = BACKWARD_HOOK;
					}
			}
		}
		n.perf_tick = n.tick; // D151: a MusicXML file is played as written (D164 adjusts lengths later)
		n.perf_duration = n.duration;
		score.notes.push(n);
		XmlNode* notations = child(e, "notations");
		if (notations) self.notations((int)score.notes.len() - 1, notations);
	}
	if (!is_grace && !is_chord) self.grace_order = 0;
	if (!is_chord)
	{
		self.last_onset = self.cursor;
		self.cursor += dur;
	}
}

fn void XmlImport.notations(&self, int ni, XmlNode* notations)
{
	Score* score = self.score;
	Note* n = &score.notes[ni];
	foreach (c : notations.children)
	{
		if (c.kind != START_ELEMENT) continue;
		switch (c.name)
		{
			case "tied":
				if (attr(c, "type") == "start") n.tie_start = true;
				if (attr(c, "type") == "stop") n.tie_stop = true;
			case "slur":
				char number = (char)(attr(c, "number", "1").to_int() ?? 1);
				switch (attr(c, "type"))
				{
					case "start":
						self.event({ .tick = n.tick, .start = true, .slur = true, .number = number, .note = ni,
						             .placement = parse_placement(c) });
					case "stop":
						self.event({ .tick = n.tick, .slur = true, .number = number, .note = ni });
				}
			case "tuplet":
				if (attr(c, "type") == "start") n.tuplet_start = true;
				if (attr(c, "type") == "stop") n.tuplet_stop = true;
				if (attr(c, "bracket") == "yes") n.tuplet_bracket = 1;
				if (attr(c, "bracket") == "no") n.tuplet_bracket = 2;
			case "arpeggiate":
				n.ornaments |= score::ORN_ARPEGGIO;
				if (attr(c, "direction") == "down") n.ornaments |= score::ORN_ARPEGGIO_DOWN;
				if (attr(c, "direction") == "up") n.ornaments |= score::ORN_ARPEGGIO_UP;
				n.arpeggio_number = (char)(attr(c, "number", "0").to_int() ?? 0);
			case "non-arpeggiate":
				n.ornaments |= score::ORN_NON_ARPEGGIO;
				n.arpeggio_number = (char)(attr(c, "number", "0").to_int() ?? 0);
			case "fermata": n.articulations |= score::ART_FERMATA;
			case "ornaments":
				foreach (o : c.children)
				{
					if (o.kind != START_ELEMENT) continue;
					switch (o.name)
					{
						case "trill-mark": n.ornaments |= score::ORN_TRILL;
						case "turn": n.ornaments |= score::ORN_TURN;
						case "inverted-turn": n.ornaments |= score::ORN_INVERTED_TURN;
						case "delayed-turn": n.ornaments |= score::ORN_DELAYED_TURN;
						case "delayed-inverted-turn": n.ornaments |= score::ORN_INVERTED_DELAYED_TURN;
						case "mordent": n.ornaments |= score::ORN_MORDENT;
						case "inverted-mordent": n.ornaments |= score::ORN_INVERTED_MORDENT;
						case "tremolo":
							int strokes = math::clamp((o.text() ?? "").trim().to_int() ?? 3, 1, 4);
							switch (attr(o, "type", "single"))
							{
								case "start":
									n.tremolo = (char)strokes;
									n.tremolo_type = 1;
								case "stop":
									n.tremolo = (char)strokes;
									n.tremolo_type = 2;
								case "single":
									n.tremolo = (char)strokes;
									n.ornaments |= score::ORN_TREMOLO;
							}
						case "accidental-mark":
							Accidental a = parse_accidental(o.text() ?? "");
							if (attr(o, "placement") == "below") { n.orn_acc_below = a; } else { n.orn_acc_above = a; }
						case "wavy-line":
							char number = (char)(attr(o, "number", "1").to_int() ?? 1);
							switch (attr(o, "type"))
							{
								case "start":
									self.event({ .tick = n.tick, .start = true, .kind = TRILL_LINE, .number = number, .staff = n.staff });
								case "stop":
									self.event({ .tick = n.tick + math::max(n.duration, 1L), .kind = TRILL_LINE, .number = number });
							}
					}
				}
			case "articulations":
				foreach (a : c.children)
				{
					if (a.kind != START_ELEMENT) continue;
					switch (a.name)
					{
						case "staccato": n.articulations |= score::ART_STACCATO;
						case "staccatissimo": case "spiccato": n.articulations |= score::ART_STACCATISSIMO;
						case "accent": n.articulations |= score::ART_ACCENT;
						case "tenuto": n.articulations |= score::ART_TENUTO;
						case "detached-legato": n.articulations |= score::ART_TENUTO | score::ART_STACCATO;
						case "strong-accent": n.articulations |= score::ART_MARCATO;
						case "stress": n.articulations |= score::ART_STRESS;
					}
				}
			case "technical":
				int f = child_int(c, "fingering");
				if (f >= 1 && f <= 5) n.fingering = (char)f;
		}
	}
}

fn void XmlImport.direction(&self, XmlNode* e, Measure* meas)
{
	Score* score = self.score;
	long tick = self.cursor;
	XmlNode* off = child(e, "offset");
	if (off) tick = math::max(tick + (long)math::round((off.text() ?? "0").trim().to_double() ?? 0) * self.scale, 0L);
	char staff = (char)math::clamp(child_int(e, "staff", 1), 1, 4);
	char placement = parse_placement(e);
	XmlNode* snd = child(e, "sound");
	bool sets_tempo = snd && attr(snd, "tempo").len;
	int sound_dynamics = -1;
	if (snd)
	{
		if (try d = attr(snd, "dynamics").to_double()) sound_dynamics = (int)math::clamp(d * 90 / 100, 1.0, 127.0);
	}
	bool has_metronome = false;
	foreach (dt : e.children) if (dt.kind == START_ELEMENT && dt.name == "direction-type" && child(dt, "metronome")) has_metronome = true;
	foreach (dt : e.children)
	{
		if (dt.kind != START_ELEMENT) continue;
		if (dt.name == "sound")
		{
			self.sound(dt, meas, tick);
			continue;
		}
		if (dt.name != "direction-type") continue;
		foreach (d : dt.children)
		{
			if (d.kind != START_ELEMENT) continue;
			switch (d.name)
			{
				case "dynamics":
					foreach (dyn : d.children)
					{
						if (dyn.kind != START_ELEMENT) continue;
						String text = dyn.name == "other-dynamics" ? (dyn.text() ?? "").trim() : dyn.name;
						if (text.len == 0) continue;
						score.directions.push({ .tick = tick, .staff = staff, .placement = placement, .kind = DYNAMIC,
						                        .text = text.copy(mem), .velocity = sound_dynamics });
					}
				case "words":
					DString w;
					w.init(tmem);
					collect_text(d, &w);
					String text = w.str_view().trim();
					if (text.len == 0) break;
					char style = 0;
					if (attr(d, "font-style") == "italic") style |= score::WORDS_ITALIC;
					if (attr(d, "font-weight") == "bold") style |= score::WORDS_BOLD;
					score.directions.push({ .tick = tick, .staff = staff, .placement = placement, .kind = WORDS,
					                        .text = score::text_to_utf8(text, mem), .style = style, .tempo = sets_tempo || has_metronome,
					                        .velocity = -1 });
				case "metronome":
					float pm = (float)(child_text(d, "per-minute").to_double() ?? 0);
					if (pm <= 0) break;
					char dots = 0;
					foreach (c : d.children) if (c.kind == START_ELEMENT && c.name == "beat-unit-dot") dots++;
					score.directions.push({ .tick = tick, .staff = staff, .placement = placement, .kind = METRONOME,
					                        .text = "".copy(mem), .beat_unit = parse_type(child_text(d, "beat-unit")),
					                        .beat_dots = dots, .per_minute = pm, .tempo = true, .velocity = -1 });
				case "wedge":
					char number = (char)(attr(d, "number", "1").to_int() ?? 1);
					switch (attr(d, "type"))
					{
						case "crescendo":
						case "diminuendo":
							self.event({ .tick = tick, .start = true, .number = number, .staff = staff, .placement = placement,
							             .kind = attr(d, "type") == "crescendo" ? SpanKind.CRESCENDO : SpanKind.DIMINUENDO });
						case "stop":
							self.event({ .tick = tick, .number = number, .kind = CRESCENDO });
					}
				case "octave-shift":
					char number = (char)(attr(d, "number", "1").to_int() ?? 1);
					int size = attr(d, "size", "8").to_int() ?? 8;
					ichar octaves = size >= 15 ? 2 : 1;
					switch (attr(d, "type"))
					{
						// "down": the notes are printed lower than they sound (8va); "up": higher (8vb).
						case "down":
						case "up":
							self.event({ .tick = tick, .start = true, .kind = OTTAVA, .number = number, .staff = staff,
							             .shift = attr(d, "type") == "down" ? octaves : -octaves });
						case "stop":
							self.event({ .tick = tick, .kind = OTTAVA, .number = number, .staff = staff });
					}
				case "pedal":
					// Without a staff the pedal goes under the lowest one (PV113).
					char pedal_staff = child(e, "staff") ? staff : (char)math::max((int)score.staves, 1);
					bool line = attr(d, "line") == "yes";
					bool sign = attr(d, "sign") == "yes" || (attr(d, "sign").len == 0 && !line);
					if (attr(d, "line").len == 0 && attr(d, "sign").len == 0)
					{
						line = false;
						sign = false; // no style given: the engraver's default (D166)
					}
					switch (attr(d, "type"))
					{
						case "start":
							score.pedals.push({ tick, true });
							score.pedal_marks.push({ tick, self.measure, pedal_staff, START, line, sign });
						case "stop":
							score.pedals.push({ tick, false });
							score.pedal_marks.push({ tick, self.measure, pedal_staff, STOP, line, sign });
						case "change":
							score.pedals.push({ tick, false });
							score.pedals.push({ tick, true });
							score.pedal_marks.push({ tick, self.measure, pedal_staff, CHANGE, line, sign });
					}
				case "segno": meas.segno = true;
				case "coda": meas.coda = true;
			}
		}
	}
}

fn void XmlImport.sound(&self, XmlNode* s, Measure* meas, long cursor)
{
	Score* score = self.score;
	if (try t = attr(s, "tempo").to_double())
	{
		if (t > 0) score.tempos.push({ cursor, 60_000_000.0 / t });
	}
	if (attr(s, "dacapo") == "yes") meas.da_capo = true;
	if (attr(s, "dalsegno").len) meas.dal_segno = true;
	if (attr(s, "segno").len) meas.segno = true;
	if (attr(s, "coda").len) meas.coda = true;
	if (attr(s, "tocoda").len) meas.to_coda = true;
	if (attr(s, "fine").len) meas.fine = true;
}

<*
 D165: notes a voice draws on its other staff (cross-staff) keep the hand of the voice's own staff (the staff with
 most of its notes). Files that use one voice number for both staves at the same time keep hands by staff there.
*>
fn void cross_staff_hands(Score* s) @private
{
	int[4][256] count; // [voice][staff - 1] (C3 reads array types left to right)
	foreach (&n : s.notes) count[n.voice][math::clamp((int)n.staff, 1, 4) - 1]++;
	foreach (&n : s.notes)
	{
		int[4]* c = &count[n.voice];
		int home = 0;
		for (int st = 1; st < 4; st++) if ((*c)[st] > (*c)[home]) home = st;
		if (home + 1 == n.staff || (*c)[home] * 3 < ((*c)[0] + (*c)[1] + (*c)[2] + (*c)[3]) * 2) continue;
		// The voice must not sound on its own staff at the same time (then it is two parts, not cross-staff).
		bool overlap = false;
		foreach (&o : s.notes)
		{
			if (o.voice != n.voice || o.staff != home + 1 || o.measure != n.measure) continue;
			long oe = o.tick + math::max(o.duration, 1L);
			long ne = n.tick + math::max(n.duration, 1L);
			if (o.tick < ne && n.tick < oe) overlap = true;
		}
		if (!overlap) n.hand = home == 0 ? Hand.RIGHT : Hand.LEFT;
	}
}

// ---------------------------------------------------------------------------------------------
// How it sounds (D164)

const int DYNAMIC_STEP = 16;      // a hairpin without a mark at its end goes one level up or down
const int ACCENT_BOOST = 16;
const int MARCATO_BOOST = 26;

<* The velocity a mark sets from here on (-1: not a level) and what the note on its beat gets (sf, fp: -1 = same). *>
fn void dynamic_levels(Direction* d, int* level, int* accent) @private
{
	*level = -1;
	*accent = -1;
	int v = dynamic_velocity(d.text);
	if (v > 0)
	{
		*level = d.velocity > 0 ? d.velocity : v;
		return;
	}
	switch (d.text)
	{
		case "sf": case "sfz": case "fz": case "rf": case "rfz": case "sfzp": *accent = 104;
		case "sffz": *accent = 116;
		case "fp":
			*accent = 96;
			*level = 49;
		case "sfp":
			*accent = 104;
			*level = 49;
		case "sfpp":
			*accent = 104;
			*level = 33;
		case "pf":
			*accent = 49;
			*level = 96;
		case "n": *level = 5;
	}
}

<*
 D164 for written files: velocities from the dynamic marks (they apply to both staves, like MuseScore's), hairpins
 changing them gradually to the next mark (or one level), sf-like marks and accents for their note only;
 staccato notes sound for half their value, staccatissimo a third, portato three quarters (PV112).
*>
fn void apply_expression(Score* s)
{
	List{Direction*} levels;
	levels.init(tmem);
	foreach (&d : s.directions) if (d.kind == DYNAMIC) levels.push(d);
	foreach (&n : s.notes)
	{
		// The level at the note: the last mark at or before it.
		int level = 80;
		long level_tick = 0;
		int accent = -1;
		foreach (d : levels)
		{
			if (d.tick > n.tick) break;
			int l;
			int a;
			dynamic_levels(d, &l, &a);
			if (l > 0)
			{
				level = l;
				level_tick = d.tick;
			}
			if (a > 0 && d.tick == n.tick) accent = a;
		}
		// A hairpin running at the note moves the level towards its target.
		foreach (&sp : s.spans)
		{
			if (sp.tick > n.tick) break;
			if ((sp.kind != CRESCENDO && sp.kind != DIMINUENDO) || n.tick >= sp.end || sp.tick < level_tick) continue;
			int target = -1;
			foreach (d : levels)
			{
				if (d.tick < sp.end) continue;
				if (d.tick > sp.end + s.ppq) break;
				int l;
				int a;
				dynamic_levels(d, &l, &a);
				target = a > 0 ? a : l;
				if (target > 0) break;
			}
			bool up = sp.kind == CRESCENDO;
			if (target < 0 || (up && target <= level) || (!up && target >= level)) target = level + (up ? DYNAMIC_STEP : -DYNAMIC_STEP);
			double f = (double)(n.tick - sp.tick) / (double)math::max(sp.end - sp.tick, 1L);
			level = (int)math::round((double)level + (double)(target - level) * f);
		}
		int v = accent > 0 ? math::max(accent, level) : level;
		if (n.articulations & score::ART_MARCATO)
		{
			v += MARCATO_BOOST;
		}
		else if (n.articulations & (score::ART_ACCENT | score::ART_STRESS))
		{
			v += ACCENT_BOOST;
		}
		n.velocity = (char)math::clamp(v, 1, 127);
		// Lengths.
		if (n.tie_start || n.tie_stop || n.grace) continue;
		double len = 1;
		if (n.articulations & score::ART_STACCATISSIMO)
		{
			len = 1.0 / 3;
		}
		else if ((n.articulations & score::ART_STACCATO) && (n.articulations & score::ART_TENUTO))
		{
			len = 0.75;
		}
		else if (n.articulations & score::ART_STACCATO)
		{
			len = 0.5;
		}
		n.perf_duration = math::max((long)(n.duration * len), 1L);
	}
}

<* Compressed MusicXML: a ZIP whose META-INF/container.xml points to the score. *>
fn void? import_mxl(Score* score, String path)
{
	ZipArchive zipf = zip::open(mem, path, "r")!;
	defer (void)zipf.close();
	String inner = "";
	if (try container = zipf.read_file_all(tmem, "META-INF/container.xml"))
	{
		if (try doc = xml::parse(mem, (String)container))
		{
			defer doc.free();
			XmlNode* rootfile = find_deep(doc.root, "rootfile");
			if (rootfile) inner = attr(rootfile, "full-path").tcopy();
		}
	}
	if (inner.len == 0)
	{
		// No container: take the first .xml/.musicxml outside META-INF.
		for (sz i = 0; i < zipf.count(); i++)
		{
			ZipEntry ent = zipf.stat_at(i)!;
			if (ent.name.starts_with("META-INF")) continue;
			if (ent.name.ends_with(".xml") || ent.name.ends_with(".musicxml"))
			{
				inner = ent.name.tcopy();
				break;
			}
		}
	}
	if (inner.len == 0) return NOT_MUSICXML~;
	char[] data = zipf.read_file_all(mem, inner)!;
	defer free(data);
	import_musicxml(score, (String)data)!;
}

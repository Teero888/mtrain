// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 MusicXML importer (D04): score-partwise files (.musicxml / .xml) and compressed .mxl archives.
 The first part is imported (a piano part with two staves: upper staff = right hand, lower = left, D23).
 Divisions of all measures are unified into one tick resolution (their least common multiple).
*>
module mtrain::importer;
import mtrain::score;
import std::io, std::collections::list, std::math, std::encoding::xml, std::compression::zip;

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

<* MIDI velocity for a dynamic marking (provisional mapping). *>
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

fn int dynamic_velocity(String name) @private
{
	switch (name)
	{
		case "pppp": return 10;
		case "ppp": return 20;
		case "pp": return 33;
		case "p": return 49;
		case "mp": return 64;
		case "mf": return 80;
		case "f": return 96;
		case "ff": return 112;
		case "fff": return 120;
		case "ffff": return 127;
		case "sf": case "sfz": case "fz": case "sffz": return 104;
	}
	return -1;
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
			if (c.kind == START_ELEMENT && c.name == "creator" && attr(c, "type") == "composer") score.set_composer(c.text() ?? "");
		}
	}

	long divisions = 1;
	long scale = ppq; // ticks per division
	TimeSig time = { 4, 4 };
	KeySig key = {};
	long measure_start = 0;
	int velocity = 80;
	foreach (m : part.children)
	{
		if (m.kind != START_ELEMENT || m.name != "measure") continue;
		long cursor = measure_start;
		long max_cursor = measure_start;
		long last_onset = measure_start;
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
						scale = ppq / divisions;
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
						ClefChange cc = { .tick = cursor, .staff = (char)math::clamp(attr(c, "number").to_int() ?? 1, 1, 4),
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
					import_note(score, e, &cursor, &last_onset, scale, velocity, (int)score.measures.len());
				case "backup":
					cursor -= child_int(e, "duration") * scale;
					if (cursor < measure_start) cursor = measure_start;
				case "forward":
					cursor += child_int(e, "duration") * scale;
				case "direction":
					import_direction(score, e, &meas, cursor, &velocity);
				case "sound":
					import_sound(score, e, &meas, cursor, &velocity);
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
			max_cursor = math::max(max_cursor, cursor);
		}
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
	score.sort();
	score.assign_measures();
}

fn void import_note(Score* score, XmlNode* e, long* cursor, long* last_onset, long scale, int velocity, int measure_index) @private
{
	bool is_chord = child(e, "chord") != null;
	bool is_rest = child(e, "rest") != null;
	bool is_grace = child(e, "grace") != null;
	long dur = is_grace ? 0 : child_int(e, "duration") * scale;
	long onset = is_chord ? *last_onset : *cursor;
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
			.measure = measure_index,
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
						if (t.kind != START_ELEMENT || t.name != "tuplet") continue;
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
		Note n = {
			.tick = onset,
			.duration = dur,
			.midi = (char)math::clamp(score::pitch_to_midi(step, alter, octave), 0, 127),
			.step = (char)step,
			.alter = (ichar)math::clamp(alter, -2, 2),
			.octave = (char)octave,
			.velocity = (char)velocity,
			.staff = (char)staff,
			.voice = (char)child_int(e, "voice", 1),
			.hand = staff <= 1 ? Hand.RIGHT : Hand.LEFT,
			.grace = is_grace,
			.chord = is_chord,
			.type = parse_type(child_text(e, "type")),
			.measure = measure_index,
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
		XmlNode* notations = child(e, "notations");
		if (notations) import_notations(&n, notations);
		n.perf_tick = n.tick; // D151: a MusicXML file is played as written
		n.perf_duration = n.duration;
		score.notes.push(n);
	}
	if (!is_chord)
	{
		*last_onset = *cursor;
		*cursor += dur;
	}
}

fn void import_notations(Note* n, XmlNode* notations) @private
{
	foreach (c : notations.children)
	{
		if (c.kind != START_ELEMENT) continue;
		switch (c.name)
		{
			case "tied":
				if (attr(c, "type") == "start") n.tie_start = true;
				if (attr(c, "type") == "stop") n.tie_stop = true;
			case "tuplet":
				if (attr(c, "type") == "start") n.tuplet_start = true;
				if (attr(c, "type") == "stop") n.tuplet_stop = true;
				if (attr(c, "bracket") == "yes") n.tuplet_bracket = 1;
				if (attr(c, "bracket") == "no") n.tuplet_bracket = 2;
			case "arpeggiate": n.ornaments |= score::ORN_ARPEGGIO;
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
						case "mordent": n.ornaments |= score::ORN_MORDENT;
						case "inverted-mordent": n.ornaments |= score::ORN_INVERTED_MORDENT;
						case "tremolo": n.ornaments |= score::ORN_TREMOLO;
					}
				}
			case "articulations":
				foreach (a : c.children)
				{
					if (a.kind != START_ELEMENT) continue;
					switch (a.name)
					{
						case "staccato": n.articulations |= score::ART_STACCATO;
						case "staccatissimo": n.articulations |= score::ART_STACCATISSIMO;
						case "accent": n.articulations |= score::ART_ACCENT;
						case "tenuto": n.articulations |= score::ART_TENUTO;
						case "strong-accent": n.articulations |= score::ART_MARCATO;
					}
				}
			case "technical":
				int f = child_int(c, "fingering");
				if (f >= 1 && f <= 5) n.fingering = (char)f;
		}
	}
}

fn void import_direction(Score* score, XmlNode* e, Measure* meas, long cursor, int* velocity) @private
{
	foreach (dt : e.children)
	{
		if (dt.kind != START_ELEMENT) continue;
		if (dt.name == "sound")
		{
			import_sound(score, dt, meas, cursor, velocity);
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
						int v = dynamic_velocity(dyn.name);
						if (v > 0) *velocity = v;
					}
				case "pedal":
					switch (attr(d, "type"))
					{
						case "start": score.pedals.push({ cursor, true });
						case "stop": score.pedals.push({ cursor, false });
						case "change":
							score.pedals.push({ cursor, false });
							score.pedals.push({ cursor, true });
					}
				case "segno": meas.segno = true;
				case "coda": meas.coda = true;
			}
		}
	}
}

fn void import_sound(Score* score, XmlNode* s, Measure* meas, long cursor, int* velocity) @private
{
	if (try t = attr(s, "tempo").to_double())
	{
		if (t > 0) score.tempos.push({ cursor, 60_000_000.0 / t });
	}
	if (try d = attr(s, "dynamics").to_double())
	{
		// MusicXML: percentage of a forte of velocity 90.
		*velocity = (int)math::clamp(d * 90 / 100, 1.0, 127.0);
	}
	if (attr(s, "dacapo") == "yes") meas.da_capo = true;
	if (attr(s, "dalsegno").len) meas.dal_segno = true;
	if (attr(s, "segno").len) meas.segno = true;
	if (attr(s, "coda").len) meas.coda = true;
	if (attr(s, "tocoda").len) meas.to_coda = true;
	if (attr(s, "fine").len) meas.fine = true;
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

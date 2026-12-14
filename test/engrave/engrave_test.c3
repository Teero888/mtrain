// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::engrave_test;
import mtrain::engrave, mtrain::score, mtrain::importer;
import std::io, std::os::env, std::math;

fn void positions_under_clefs() @test
{
	ClefChange treble = { .sign = G, .line = 2 };
	ClefChange bass = { .sign = F, .line = 4 };
	assert(engrave::clef_y(treble, 2, 4) == 4, "E4 on the bottom line of the treble staff");
	assert(engrave::clef_y(treble, 3, 5) == 0, "F5 on the top line");
	assert(engrave::clef_y(treble, 0, 4) == 5, "middle C on the first ledger line below");
	assert(engrave::clef_y(bass, 0, 4) == -1, "middle C on the first ledger line above the bass staff");
	assert(engrave::clef_y(bass, 4, 2) == 4, "G2 on the bottom line of the bass staff");
	ClefChange treble8vb = { .sign = G, .line = 2, .octave_change = -1 };
	assert(engrave::clef_y(treble8vb, 4, 3) == 3, "G3 on the G line of a tenor (8vb) clef");
}

fn Engraving engraved(String path)
{
	Score s;
	importer::import_file(&s, path)!!;
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s, { .measure_numbers = true });
	return e;
}

fn int count_glyphs(Engraving* e, Sym sym, float x0 = -1e9, float x1 = 1e9)
{
	int n = 0;
	foreach (&it : e.items) if (it.kind == GLYPH && it.sym == sym && it.x >= x0 && it.x < x1) n++;
	return n;
}

fn int count_kind(Engraving* e, ItemKind k, float thick = -1)
{
	int n = 0;
	foreach (&it : e.items) if (it.kind == k && (thick < 0 || math::abs(it.thick - thick) < 0.001f)) n++;
	return n;
}

<* Text items; with in_voice only those belonging to a voice (tuplet numbers, not bar numbers). *>
fn int count_text(Engraving* e, String text, TextStyle style, bool in_voice = false)
{
	int n = 0;
	foreach (&it : e.items)
	{
		if (it.kind == TEXT && it.style == style && e.texts[it.text] == text && (!in_voice || it.voice != 0)) n++;
	}
	return n;
}

<* Beam bars: as thick as a beam and not vertical (a final barline's thick line has the same thickness). *>
fn int count_beams(Engraving* e)
{
	int n = 0;
	foreach (&it : e.items) if (it.kind == BAR && math::abs(it.thick - engrave::BEAM_THICKNESS) < 0.001f && it.x != it.x2) n++;
	return n;
}

<* D36: compares the layout dump with test/data/engrave/<name>.txt (MTRAIN_UPDATE_SNAPSHOTS=1 rewrites it). *>
fn void check_snapshot(Engraving* e, String name)
{
	String path = string::tformat("test/data/engrave/%s.txt", name);
	String dump = e.dump(tmem);
	if (env::tget_var("MTRAIN_UPDATE_SNAPSHOTS") ?? "" != "")
	{
		File f = file::open(path, "wb")!!;
		f.write(dump)!!;
		f.close()!!;
		return;
	}
	String want = (String)file::load_temp(path)!!;
	if (want == dump) return;
	// Report the first differing line.
	String[] a = dump.tsplit("\n");
	String[] b = want.tsplit("\n");
	for (sz i = 0; i < math::min(a.len, b.len); i++)
	{
		assert(a[i] == b[i], "%s line %d:\n  got  %s\n  want %s", name, i + 1, a[i], b[i]);
	}
	assert(a.len == b.len, "%s: %d lines, snapshot has %d", name, a.len, b.len);
}

fn void computed_notation() @test
{
	Engraving e = engraved("test/data/engrave/computed.musicxml");
	defer e.free();
	assert(e.measures.len() == 4 && e.staves == 2);
	// Measure 1 in D major: only F4, C6 and the bass C3 need naturals; the C#-D-E cluster none.
	MeasureBox m1 = e.measures[0];
	assert(count_glyphs(&e, ACCIDENTAL_NATURAL, m1.content_x - 3, m1.x + m1.w) == 3, "computed accidentals");
	assert(count_glyphs(&e, ACCIDENTAL_SHARP, m1.content_x - 3, m1.x + m1.w) == 0);
	// Key change in measure 3: two naturals and three flats per staff.
	MeasureBox m3 = e.measures[2];
	assert(count_glyphs(&e, ACCIDENTAL_FLAT, m3.x - 6, m3.content_x) == 6, "3 flats on both staves");
	assert(count_glyphs(&e, ACCIDENTAL_NATURAL, m3.x - 6, m3.content_x) == 4, "naturals cancel F# and C#");
	// Beams: F-G (one level), A.-B (one level + hook), triplet, 16-16-8 (one level + one second-level piece).
	assert(count_beams(&e) == 6, "beam bars: %d", count_beams(&e));
	assert(count_kind(&e, TIE) == 1, "the G4 tie across the barline");
	assert(count_text(&e, "3", ITALIC, true) == 1, "one tuplet number (bar number 3 aside)");
	assert(count_glyphs(&e, G_CLEF_CHANGE) == 1, "mid-measure clef change in the bass staff");
	assert(count_glyphs(&e, REST_WHOLE) == 1 && count_glyphs(&e, REST_QUARTER) == 2);
	assert(count_glyphs(&e, AUGMENTATION_DOT) == 2);
	// Playback ticks map to increasing x.
	float last = -1;
	foreach (c : e.columns)
	{
		assert(c.x > last, "columns move right");
		last = c.x;
	}
	assert(e.x_at(12) > e.x_at(0) && e.x_at(18) > e.x_at(12) && e.x_at(18) < e.x_at(24), "interpolation");
	check_snapshot(&e, "computed");
}

<* D392: at a note's time the playhead goes through the middle of its notehead (a chord's: of the heads on the stem's usual side). *>
fn void playhead_through_noteheads() @test
{
	foreach (path : (String[*]){ "test/data/engrave/computed.musicxml", "test/data/engrave/notation.musicxml", "test/data/features.musicxml" })
	{
		Engraving e = engraved(path);
		defer e.free();
		int checked = 0;
		foreach (&hd : e.heads)
		{
			if (hd.scale != 1 || (hd.sym != NOTEHEAD_BLACK && hd.sym != NOTEHEAD_HALF)) continue;
			if (math::abs(hd.x - e.x_at(hd.play_tick)) > 0.01f) continue; // beside the stem, or a second voice moved aside
			float middle = hd.x + hd.sym.width() / 2;
			assert(math::abs(e.playhead_x(hd.play_tick) - middle) < 0.01f, "%s: tick %d: playhead %s, notehead %s", path,
			       hd.play_tick, e.playhead_x(hd.play_tick), middle);
			checked++;
		}
		assert(checked * 2 > (int)e.heads.len(), "%s: only %d of %d noteheads on their column", path, checked, e.heads.len());
	}
}

fn void file_hints_and_repeats() @test
{
	Engraving e = engraved("test/data/features.musicxml");
	defer e.free();
	// D39: playing order with the repeat written out.
	assert(e.measures.len() > 4, "repeated measures appear again: %d", e.measures.len());
	assert(e.measures[0].measure == 0 && e.measures[3].measure == 0, "back to measure 1 after the repeat");
	assert(count_glyphs(&e, REPEAT_DOT) >= 8, "repeat signs");
	bool volta = false;
	foreach (t : e.texts) if (t == "1.") volta = true;
	assert(volta, "first-ending bracket");
	check_snapshot(&e, "features");
}

fn void empty_score() @test
{
	Score s;
	s.init(MUSICXML, 480);
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s);
	defer e.free();
	assert(e.items.len() == 0 && e.measures.len() == 0);
}

fn bool is_rest(Sym s) => s >= Sym.REST_DOUBLE_WHOLE && s <= Sym.REST_128TH || s == REST_WHOLE_LEGER || s == REST_HALF_LEGER;

<* Rest glyphs of a voice in the given measure, in drawing order. *>
fn Item*[] rests_of(Engraving* e, int measure, char voice)
{
	MeasureBox m = e.measures[(sz)measure - 1];
	Item*[] out = mem::temp_array(Item*, 8);
	int n = 0;
	foreach (&it : e.items)
	{
		if (it.kind != GLYPH || !is_rest(it.sym) || it.voice != voice || it.x < m.x || it.x > m.x + m.w) continue;
		if (n < 8) out[n++] = it;
	}
	return out[:n];
}

fn void rests_avoid_other_voices() @test
{
	Engraving e = engraved("test/data/engrave/voices.musicxml");
	defer e.free();
	// No rest touches anything drawn for another voice (with a little air: REST_CLEAR minus rounding).
	foreach (&r : e.items)
	{
		if (r.kind != GLYPH || !is_rest(r.sym)) continue;
		float ry0;
		float ry1;
		r.vext(&ry0, &ry1);
		foreach (&o : e.items)
		{
			if (o.voice == r.voice || o.voice == 0 || o.staff != r.staff || o.kind == TEXT) continue;
			if (o.max_x < r.min_x || o.min_x > r.max_x) continue;
			float oy0;
			float oy1;
			o.vext(&oy0, &oy1);
			assert(oy1 < ry0 - 0.2f || oy0 > ry1 + 0.2f, "rest of voice %d at x %.2f y %.2f touches voice %d at y %.2f..%.2f",
			       r.voice, r.x, r.y, o.voice, oy0, oy1);
		}
	}
	// Measure 1: voice 2's rest under F4 goes below the staff; voice 1's rest over E5 goes above it; when both
	// voices rest, voice 1's is the upper one.
	Item*[] v1 = rests_of(&e, 1, 1);
	Item*[] v2 = rests_of(&e, 1, 2);
	assert(v1.len == 2 && v2.len == 2, "rests in measure 1: %d + %d", v1.len, v2.len);
	assert(v2[0].y >= 5, "voice 2 rest under F4 at y %.2f", v2[0].y);
	assert(v1[0].y < 0, "voice 1 rest over E5 at y %.2f", v1[0].y);
	assert(v1[1].y < v2[1].y, "both resting: voice 1 above voice 2");
	// Measure 2: a middle voice with room keeps its normal place (whole rest hanging from the 4th line).
	Item*[] mid = rests_of(&e, 2, 2);
	assert(mid.len == 1 && mid[0].y == 1, "middle voice whole rest at y %.2f", mid.len ? mid[0].y : -99);
	// Measure 3: the whole rest under full chords leaves the staff and takes the ledger-line glyph.
	assert(count_glyphs(&e, REST_WHOLE_LEGER) == 1, "whole rest with ledger line");
	check_snapshot(&e, "voices");
}

<* The rest of D33 (M2 step 3): grace notes, ornaments, articulations, fingering, slurs, lines and text. *>
fn void notation_marks() @test
{
	Engraving e = engraved("test/data/engrave/notation.musicxml");
	defer e.free();
	check_snapshot(&e, "notation");
	// Grace notes are small; the one slashed grace note has its stroke.
	int small = 0;
	foreach (&it : e.items) if (it.kind == GLYPH && it.sym == NOTEHEAD_BLACK && math::abs(it.scale - engrave::GRACE_SCALE) < 1e-4) small++;
	assert(small == 3, "grace noteheads %d", small);
	assert(count_kind(&e, SLUR) == 2, "slurs");
	assert(count_glyphs(&e, TRILL) == 1 && count_glyphs(&e, WIGGLE_TRILL) >= 1, "trill and its wavy line");
	assert(count_glyphs(&e, TURN) == 1 && count_glyphs(&e, MORDENT_UPPER) == 1 && count_glyphs(&e, MORDENT_LOWER) == 1);
	assert(count_glyphs(&e, STACCATO_ABOVE) + count_glyphs(&e, STACCATO_BELOW) == 1);
	assert(count_glyphs(&e, ACCENT_ABOVE) == 1 && count_glyphs(&e, TENUTO_ABOVE) == 1);
	assert(count_glyphs(&e, FERMATA_ABOVE) == 2, "over the chord and over the rest");
	assert(count_glyphs(&e, DYNAMIC_P) == 1 && count_glyphs(&e, DYNAMIC_MF) == 1 && count_glyphs(&e, DYNAMIC_SFZ) == 1);
	assert(count_glyphs(&e, OTTAVA) == 1 && count_glyphs(&e, PEDAL_PED) == 1 && count_glyphs(&e, PEDAL_UP) == 1);
	assert(count_glyphs(&e, TREMOLO_3) == 1, "single-note tremolo");
	assert(count_text(&e, "Allegro", BOLD) == 1 && count_text(&e, "dolce", ITALIC) == 1 && count_text(&e, " = 120", ROMAN) == 1);
	assert(count_text(&e, "5", ROMAN, true) == 1 && count_text(&e, "3", ROMAN, true) == 1, "fingering");
	// One arpeggio over both staves (linked by the file), drawn upright, with its arrow.
	int wiggles = 0;
	float top = 1e9;
	float bottom = -1e9;
	foreach (&it : e.items)
	{
		if (it.kind != GLYPH || !it.turned) continue;
		wiggles++;
		assert(it.staff == 0, "across the staves");
		top = math::min(top, it.y);
		bottom = math::max(it.y, bottom);
	}
	assert(wiggles > 10 && top < 4 && bottom > e.staff_y[1] + 2, "arpeggio from staff 1 into staff 2: %d %.2f..%.2f", wiggles, top, bottom);
	assert(count_glyphs(&e, WIGGLE_ARPEGGIO_UP_ARROW) == 1);
	// The cross-staff beam belongs to the whole system and runs between the staves.
	bool cross = false;
	foreach (&it : e.items)
	{
		if (it.kind == BAR && it.staff == 0 && math::abs(it.thick - engrave::BEAM_THICKNESS) < 1e-3 && it.x != it.x2)
		{
			cross = it.y > 4 && it.y < e.staff_y[1];
		}
	}
	assert(cross, "cross-staff beam between the staves");
	// Under the 8va the notes are printed an octave lower: C7 sits where C6 would.
	ClefChange treble = { .sign = G, .line = 2 };
	float c6 = engrave::clef_y(treble, 0, 6);
	bool c7 = false;
	foreach (&hd : e.heads) if (math::abs(hd.y - c6) < 1e-3 && hd.scale == 1) c7 = true;
	assert(c7, "ottava shifts the notes");

	// D168: without fingering.
	Score s;
	importer::import_file(&s, "test/data/engrave/notation.musicxml")!!;
	defer s.free();
	Engraving nf;
	engrave::engrave(&nf, &s, { .measure_numbers = true, .hide_fingering = true });
	defer nf.free();
	assert(count_text(&nf, "5", ROMAN, true) == 0 && count_text(&nf, "1", ROMAN, true) == 0, "fingering hidden");
}

<* D246: a line starting in the middle: brace and line, both staves' clefs, the key and time in force there. *>
fn void line_start_in_the_middle() @test
{
	Score s;
	importer::import_file(&s, "test/data/engrave/notation.musicxml")!!;
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s);
	defer e.free();
	Engraving head;
	engrave::engrave_line_start(&head, &s, &e, 2);
	defer head.free();
	int[What::len] count;
	foreach (&it : head.items) count[it.what.ordinal]++;
	assert(count[What.BRACE.ordinal] == 1 && count[What.SYSTEM_LINE.ordinal] == 1);
	assert(count[What.CLEF.ordinal] == 2, "clefs: %d", count[What.CLEF.ordinal]);
	assert(count[What.KEY_SIG.ordinal] == 2, "one sharp per staff: %d", count[What.KEY_SIG.ordinal]);
	assert(count[What.TIME_SIG.ordinal] == 4, "4/4 on both staves: %d", count[What.TIME_SIG.ordinal]);
	assert(count[What.NOTEHEAD.ordinal] == 0);
	assert(head.staff_y[1] == e.staff_y[1] && head.staves == e.staves, "the piece's staves");
	// As wide as the piece's own opening: its first bar starts where the line start ends.
	assert(math::abs(head.width - e.measures[0].x) < 1e-3, "%f vs %f", head.width, e.measures[0].x);
}

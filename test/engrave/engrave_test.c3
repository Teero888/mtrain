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
	assert(count_glyphs(&e, TUPLET_3) == 1);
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

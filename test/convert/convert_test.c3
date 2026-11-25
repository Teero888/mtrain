// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::convert_test;
import mtrain::score, mtrain::importer, mtrain::convert, mtrain::engrave, mtrain::engrave_test;
import std::math;

const int PPQ = 480;

<* A score as the MIDI import leaves it before converting: measures from one time signature, no notes yet. *>
fn Score midi_score(char beats, char beat_type, int measures, ichar fifths = 0, bool minor = false)
{
	Score s;
	s.init(MIDI, PPQ);
	TimeSigAt[1] ts = { { 0, { beats, beat_type } } };
	KeySigAt[1] ks = { { 0, { fifths, minor } } };
	long len = (long)PPQ * 4 * beats / beat_type;
	importer::build_measures_from_signatures(&s, &ts, &ks, len * measures);
	return s;
}

<* A played note; q = quarters, staff 1 = right hand. *>
fn void play(Score* s, double q, double len, int midi, char staff = 1, char velocity = 64)
{
	s.notes.push({ .tick = (long)math::round(q * PPQ), .duration = (long)math::round(len * PPQ), .midi = (char)midi,
	               .velocity = velocity, .staff = staff, .hand = staff == 1 ? Hand.RIGHT : Hand.LEFT, .voice = 1 });
}

fn void convert(Score* s, bool key_known = true)
{
	s.sort();
	s.assign_measures();
	convert::to_sheet(s, key_known);
}

<* The written note of a pitch starting at q quarters (null if none). *>
fn Note* at(Score* s, int midi, double q)
{
	long t = (long)math::round(q * s.ppq);
	foreach (&n : s.notes) if (n.midi == midi && n.tick == t) return n;
	return null;
}

fn int rests_of(Score* s, char staff, char voice)
{
	int n = 0;
	foreach (&r : s.rests) if (r.staff == staff && r.voice == voice) n++;
	return n;
}

fn void plain_rhythm_and_timing_kept() @test
{
	Score s = midi_score(4, 4, 1);
	defer s.free();
	// Quarter, two eighths, dotted eighth + sixteenth, quarter; played slightly early/late and detached.
	play(&s, 0.02, 0.9, 60);
	play(&s, 0.98, 0.4, 62);
	play(&s, 1.5, 0.45, 64);
	play(&s, 2.03, 0.7, 65);
	play(&s, 2.75, 0.2, 67);
	play(&s, 3.0, 0.95, 69);
	convert(&s);
	Note* a = at(&s, 60, 0);
	Note* b = at(&s, 62, 1);
	Note* c = at(&s, 64, 1.5);
	Note* d = at(&s, 65, 2);
	Note* e = at(&s, 67, 2.75);
	Note* f = at(&s, 69, 3);
	assert(a && b && c && d && e && f, "onsets on the grid");
	assert(a.type == QUARTER && b.type == EIGHTH && c.type == EIGHTH);
	assert(d.type == EIGHTH && d.dots == 1 && e.type == N16TH && f.type == QUARTER);
	assert(s.notes.len() == 6 && rests_of(&s, 1, 1) == 0, "no ties or rests in the right hand");
	assert(rests_of(&s, 2, 1) == 1, "the empty left hand gets a whole-bar rest");
	// D151: the played timing stays with the note.
	long scale = s.ppq / PPQ;
	assert(a.perf_tick == (long)math::round(0.02 * PPQ) * scale && a.perf_duration == (long)math::round(0.9 * PPQ) * scale);
	assert(d.perf_tick == (long)math::round(2.03 * PPQ) * scale);
	foreach (&n : s.notes) assert(n.voice == 1 && n.staff == 1 && n.articulations == 0);
}

fn void triplets_and_quintuplets() @test
{
	Score s = midi_score(4, 4, 1);
	defer s.free();
	for (int i = 0; i < 3; i++) play(&s, (double)i / 3, 0.3, 60 + i);       // eighth triplets on beat 1
	for (int i = 0; i < 5; i++) play(&s, 1 + (double)i / 5, 0.18, 70 + i);  // quintuplet 16ths on beat 2
	play(&s, 2, 1.5, 80);                                                    // dotted quarter ...
	for (int i = 0; i < 3; i++) play(&s, 3.5 + (double)i / 6, 0.15, 82 + i); // ... then a triplet in the last eighth
	convert(&s);
	Note* t0 = at(&s, 60, 0);
	Note* t2 = at(&s, 62, 2.0 / 3);
	assert(t0 && t2 && t0.type == EIGHTH && t0.tuplet_actual == 3 && t0.tuplet_normal == 2 && t0.tuplet_start);
	assert(t2.tuplet_stop && !t2.tuplet_start);
	Note* q0 = at(&s, 70, 1);
	Note* q4 = at(&s, 74, 1.8);
	assert(q0 && q4 && q0.type == N16TH && q0.tuplet_actual == 5 && q0.tuplet_normal == 4 && q0.tuplet_start && q4.tuplet_stop);
	Note* dq = at(&s, 80, 2);
	assert(dq && dq.type == QUARTER && dq.dots == 1 && !dq.tie_start && dq.tuplet_actual == 0, "the tuplet covers only the last eighth");
	Note* l0 = at(&s, 82, 3.5);
	assert(l0 && l0.type == N16TH && l0.tuplet_actual == 3 && l0.tuplet_start);
}

fn void fast_runs_get_finer_grids() @test
{
	Score s = midi_score(4, 4, 1);
	defer s.free();
	for (int i = 0; i < 16; i++) play(&s, (double)i / 16, 0.05, 60 + i); // 64ths in beat 1 (D153)
	play(&s, 1, 3, 48, 2);
	convert(&s);
	int n64 = 0;
	foreach (&n : s.notes) if (n.staff == 1 && n.type == N64TH) n64++;
	assert(n64 == 16, "64ths: %d", n64);
}

fn void held_notes_make_a_second_voice() @test
{
	Score s = midi_score(4, 4, 1);
	defer s.free();
	play(&s, 0, 1.95, 72);                                          // melody half note held ...
	for (int i = 0; i < 4; i++) play(&s, (double)i / 2, 0.45, 60 + i * 2); // ... over moving eighths
	play(&s, 2, 1.9, 74);
	play(&s, 2, 1.9, 67);
	convert(&s);
	Note* mel = at(&s, 72, 0);
	assert(mel && mel.voice == 1 && mel.type == HALF, "held melody in voice 1");
	foreach (&n : s.notes)
	{
		if (n.tick < 2 * (long)s.ppq && n.midi < 70) assert(n.voice == 2 && n.type == EIGHTH, "moving notes below in voice 2");
	}
	Note* c1 = at(&s, 74, 2);
	Note* c2 = at(&s, 67, 2);
	assert(c1 && c2 && c1.voice == 1 && c2.voice == 1 && c1.type == HALF, "a chord after the passage: one voice again");
	assert(rests_of(&s, 1, 2) == 1, "voice 2 rests for the second half of the bar");
}

fn void lengths_staccato_and_ties() @test
{
	Score s = midi_score(4, 4, 2);
	defer s.free();
	play(&s, 0, 0.25, 60);   // short, next note two beats later: a quarter with a staccato dot, then a rest
	play(&s, 2, 0.9, 62);    // nearly full: a quarter (small gap)
	play(&s, 3, 1.95, 64);   // over the barline: a quarter tied to a quarter
	play(&s, 5, 0.2, 65);    // last note, short: staccato quarter
	convert(&s);
	Note* a = at(&s, 60, 0);
	assert(a && a.type == QUARTER && a.articulations & score::ART_STACCATO, "short note: quarter + staccato");
	Note* b = at(&s, 62, 2);
	assert(b && b.type == QUARTER && !(b.articulations & score::ART_STACCATO));
	Note* c = at(&s, 64, 3);
	Note* c2 = at(&s, 64, 4);
	assert(c && c2 && c.tie_start && c2.tie_stop && c.type == QUARTER && c2.type == QUARTER);
	assert(c.perf_duration > 0 && c2.perf_duration == 0 && c2.is_continuation(), "the sound belongs to the first piece");
	assert(s.count_hand(RIGHT) == 4, "played notes: %d", s.count_hand(RIGHT));
	bool rest_after_a = false;
	foreach (&r : s.rests) if (r.tick == s.ppq && r.type == QUARTER) rest_after_a = true;
	assert(rest_after_a);
}

fn void empty_bars_get_whole_rests() @test
{
	Score s = midi_score(3, 4, 3);
	defer s.free();
	play(&s, 0, 3, 60);
	play(&s, 6, 3, 62);
	play(&s, 0, 9, 48, 2);
	convert(&s);
	int whole = 0;
	foreach (&r : s.rests) if (r.whole_measure && r.staff == 1 && r.measure == 1) whole++;
	assert(whole == 1, "bar 2 of the right hand is empty");
	Note* d = at(&s, 60, 0);
	assert(d && d.type == HALF && d.dots == 1, "a full 3/4 bar: dotted half");
}

fn void compound_meter() @test
{
	Score s = midi_score(6, 8, 1);
	defer s.free();
	for (int i = 0; i < 6; i++) play(&s, (double)i / 2, 0.45, 60 + i);
	convert(&s);
	foreach (&n : s.notes) assert(n.type == EIGHTH && n.tuplet_actual == 0, "6/8 eighths are not triplets");
}

fn void spelling_follows_key_and_direction() @test
{
	Score s = midi_score(4, 4, 2);
	defer s.free();
	// C major: C C# D up, then E Eb D down.
	play(&s, 0, 1, 60);
	play(&s, 1, 1, 61);
	play(&s, 2, 1, 62);
	play(&s, 4, 1, 64);
	play(&s, 5, 1, 63);
	play(&s, 6, 1, 62);
	convert(&s);
	Note* up = at(&s, 61, 1);
	Note* down = at(&s, 63, 5);
	assert(up && up.step == 0 && up.alter == 1, "C# on the way up");
	assert(down && down.step == 2 && down.alter == -1, "Eb on the way down");
	// Bb major: Bb A Ab G down (the chromatic note keeps the letter of the note before).
	Score b = midi_score(4, 4, 1, -2);
	defer b.free();
	play(&b, 0, 1, 70);
	play(&b, 1, 1, 69);
	play(&b, 2, 1, 68);
	play(&b, 3, 1, 67);
	convert(&b);
	Note* ab = at(&b, 68, 2);
	assert(ab && ab.step == 5 && ab.alter == -1, "Ab, not G#");
}

fn void key_detected_when_missing() @test
{
	Score s = midi_score(4, 4, 2);
	defer s.free();
	int[8] d_major = { 62, 64, 66, 67, 69, 71, 73, 74 };
	foreach (i, p : d_major) play(&s, (double)i, 1, p);
	convert(&s, false);
	assert(s.measures[0].key.fifths == 2 && !s.measures[0].key.minor, "D major: %d", s.measures[0].key.fifths);
	Note* fs = at(&s, 66, 2);
	assert(fs && fs.step == 3 && fs.alter == 1, "F#");
	// A minor with its raised 7th.
	Score m = midi_score(4, 4, 2);
	defer m.free();
	int[8] a_minor = { 69, 71, 72, 74, 76, 77, 80, 81 };
	foreach (i, p : a_minor) play(&m, (double)i, 1, p);
	play(&m, 0, 8, 45, 2);
	convert(&m, false);
	Note* gs = at(&m, 80, 6);
	assert(m.measures[0].key.fifths == 0, "A minor: no signature");
	assert(gs && gs.step == 4 && gs.alter == 1, "G#, not Ab");
}

fn void clefs_follow_the_left_hand() @test
{
	Score s = midi_score(4, 4, 10);
	defer s.free();
	for (int m = 0; m < 10; m++)
	{
		bool high = m >= 3 && m < 7; // bars 4-7: the left hand plays far up
		for (int b = 0; b < 4; b++) play(&s, (double)(m * 4 + b), 0.9, high ? 76 + b : 43 + b, 2);
		play(&s, (double)(m * 4), 3.9, 79);
	}
	convert(&s);
	assert(s.clefs.len() == 2, "clef changes: %d", s.clefs.len());
	assert(s.clefs[0].staff == 2 && s.clefs[0].sign == G && s.clefs[0].tick == s.measures[3].tick);
	assert(s.clefs[1].staff == 2 && s.clefs[1].sign == F && s.clefs[1].tick == s.measures[7].tick);
	assert(s.clef_at(1, 0).sign == G && s.clef_at(2, 0).sign == F, "home clefs at the start");
}

<* D36: the engraved layout of a converted score (two hands, two voices, a triplet, ties, a clef change). *>
fn void converted_layout_snapshot() @test
{
	Score s = midi_score(3, 4, 4, -2);
	defer s.free();
	play(&s, 0, 2.95, 74);
	for (int i = 0; i < 6; i++) play(&s, (double)i / 2, 0.45, 62 + (i % 3) * 2);
	for (int i = 0; i < 3; i++) play(&s, 3 + (double)i / 3, 0.3, 70 - i);
	play(&s, 4, 2.9, 65);
	play(&s, 6.5, 0.2, 63);
	play(&s, 7, 3.5, 70);
	for (int m = 0; m < 4; m++)
	{
		bool high = m == 2;
		play(&s, (double)(m * 3), 1.9, high ? 72 : 34, 2);
		play(&s, (double)(m * 3 + 2), 0.9, high ? 76 : 41, 2);
	}
	convert(&s);
	Engraving e;
	engrave::engrave(&e, &s, { .measure_numbers = true });
	defer e.free();
	engrave_test::check_snapshot(&e, "converted");
}

<* D155: a free performance (no beat grid) is flagged, sequenced music is not. *>
fn void recordings_without_a_beat_grid_are_flagged() @test
{
	Score rec = midi_score(4, 4, 8);
	defer rec.free();
	for (int i = 0; i < 110; i++) play(&rec, (double)i * 0.283, 0.25, 60 + (i * 7) % 12);
	convert(&rec);
	assert(rec.approximate_notation(), "performance: %.2f loose", rec.loose_beats);
	Score seq = midi_score(4, 4, 8);
	defer seq.free();
	for (int i = 0; i < 128; i++) play(&seq, (double)i / 4, 0.2, 60 + (i * 7) % 12);
	convert(&seq);
	assert(!seq.approximate_notation(), "sequenced 16ths: %.2f loose", seq.loose_beats);
}


<* Nine even notes across a 2/4 bar: one 9:8 tuplet of sixteenths (as MuseScore writes Liszt's bar 98). *>
fn void tuplet_over_a_whole_bar() @test
{
	Score s = midi_score(2, 4, 1);
	defer s.free();
	for (int i = 0; i < 9; i++) play(&s, 2.0 * i / 9 + (i % 2 ? 0.004 : 0), 0.2, 68 + i % 3);
	play(&s, 0, 2, 40, 2);
	convert(&s);
	int n = 0;
	foreach (&x : s.notes)
	{
		if (x.staff != 1) continue;
		n++;
		assert(x.type == N16TH && x.tuplet_actual == 9 && x.tuplet_normal == 8 && !x.tie_start && !x.tie_stop,
		       "note at %d: %s tuplet %d:%d", x.tick, x.type, x.tuplet_actual, x.tuplet_normal);
	}
	assert(n == 9);
}

<* 16th rest, 8th chord, 16th; a full 16th of silence stays a rest (MuseScore: Liszt's bar 444). *>
fn void syncopation_and_real_rests() @test
{
	Score s = midi_score(2, 4, 1);
	defer s.free();
	for (int b = 0; b < 2; b++)
	{
		play(&s, b + 0.25, 0.25, 68);
		play(&s, b + 0.25, 0.25, 73);
		play(&s, b + 0.75, 0.25, 66);
	}
	convert(&s);
	Note* c = at(&s, 68, 0.25);
	Note* o = at(&s, 66, 0.75);
	assert(c && c.type == EIGHTH && c.dots == 0 && !c.tie_start, "the chord is one eighth");
	assert(o && o.type == N16TH && !o.tie_start, "the 16th isn't tied over the beat");
	int rests = 0;
	foreach (&r : s.rests) if (r.staff == 1 && r.type == N16TH) rests++;
	assert(rests == 2, "a 16th rest on each beat: %d", rests);
}

<* G natural up to G#, not F double-sharp. *>
fn void no_needless_double_sharps() @test
{
	Score s = midi_score(4, 4, 1, 4); // E major
	defer s.free();
	play(&s, 0, 1, 80);
	play(&s, 1, 1, 79);
	play(&s, 2, 1, 80);
	convert(&s);
	Note* g = at(&s, 79, 1);
	assert(g && g.step == 4 && g.alter == 0, "G natural");
}

<* D167: the recorded pedal as marks: snapped to the notes, quick lifts become changes, blips are dropped. *>
fn void pedal_marks_cleaned_up() @test
{
	Score s = midi_score(4, 4, 2);
	defer s.free();
	for (int q = 0; q < 8; q++) play(&s, q, 1, 60 + q % 3);
	long p = PPQ;
	s.pedals.push({ 10, true });                 // down just after beat 1
	s.pedals.push({ p * 2 + 5, false });         // a quick lift at beat 3 ...
	s.pedals.push({ p * 2 + 40, true });         // ... (35 ticks): a change
	s.pedals.push({ p * 4 - 20, false });        // released before bar 2
	s.pedals.push({ p * 5 + 15, true });         // a long gap: a new start at beat 2 of bar 2
	s.pedals.push({ p * 5 + 50, false });        // a blip of 35 ticks: dropped
	s.pedals.push({ p * 6, true });
	s.pedals.push({ p * 8 - 10, false });
	convert(&s);
	long q = s.ppq;
	PedalMark[] pm = s.pedal_marks.array_view();
	assert(pm.len == 5, "marks %d", pm.len);
	assert(pm[0].kind == START && pm[0].tick == 0 && pm[0].staff == 2 && !pm[0].line && !pm[0].sign, "default style (D166)");
	assert(pm[1].kind == CHANGE && pm[1].tick == 2 * q);
	assert(pm[2].kind == STOP && pm[2].tick == 4 * q);
	assert(pm[3].kind == START && pm[3].tick == 6 * q, "the blip at beat 2 is gone: %d", pm[3].tick);
	assert(pm[4].kind == STOP && pm[4].tick == 8 * q);
	assert(s.pedals.len() == 8, "Listen still plays the pedal as recorded (D151)");
}

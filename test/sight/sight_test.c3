// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::sight_test;
import mtrain::sight, mtrain::store::paths;
import std::io, std::io::path, std::math;

fn String fresh_dir(String name)
{
	String d = string::tformat("build/test-tmp/%s", name);
	if (file::is_dir(d)) (void)path::rmtree(path::tnew(d)!!);
	paths::ensure_dir(d)!!;
	return d;
}

<* D301: key signatures sharpen and flatten in the usual order. *>
fn void key_signatures() @test
{
	assert(sight::key_alter(1, 3) == 1 && sight::key_alter(1, 0) == 0, "G major: F sharp only");
	assert(sight::key_alter(3, 4) == 1 && sight::key_alter(3, 2) == 0, "A major: F C G");
	assert(sight::key_alter(-1, 6) == -1 && sight::key_alter(-1, 2) == 0, "F major: B flat only");
	assert(sight::key_alter(-6, 0) == -1 && sight::key_alter(-6, 3) == 0, "G flat major: no F flat");
	assert(sight::key_alter(6, 2) == 1 && sight::key_alter(6, 6) == 0, "F sharp major: E sharp, no B sharp");
}

<* Which notes can appear, and how they are written. *>
fn void candidates_by_setup() @test
{
	Setup s = sight::DEFAULT_SETUP;
	s.lo = 60;
	s.hi = 71;
	s.acc = NATURALS;
	assert(sight::candidates(&s, 0).len == 7, "naturals: the white keys");
	s.acc = WRITTEN;
	Pitch[] w = sight::candidates(&s, 0);
	assert(w.len == 17, "white keys + each black key as sharp and flat: %d", w.len);
	foreach (p : w) assert(p.alter == 0 || sight::is_black(p.midi), "no E sharp or C flat: %s", p.name());
	s.acc = KEYS;
	Pitch[] d = sight::candidates(&s, 2); // D major
	assert(d.len == 7);
	foreach (p : d) assert(p.midi % 12 != 5 && p.midi % 12 != 0, "D major has F sharp and C sharp: %s", p.name());
	s.clef = GRAND;
	s.lo = 55;
	s.acc = NATURALS;
	foreach (p : sight::candidates(&s, 0)) assert(p.staff == (p.midi >= 60 ? 1 : 2), "grand staff: middle C up on top");
}

<* D297: chords stay on one staff, within the span, on different letters, lowest first. *>
fn void chords() @test
{
	Setup s = sight::DEFAULT_SETUP;
	s.clef = GRAND;
	s.lo = 36;
	s.hi = 84;
	s.acc = WRITTEN;
	s.chord = 3;
	s.span = 9;
	Stats st;
	st.init();
	defer st.free();
	Rng rng;
	rng.seed(7);
	for (int i = 0; i < 200; i++)
	{
		Prompt p = sight::next_prompt(&s, 0, &st, &rng, null);
		assert(p.count == 3, "three notes: %s", p.name());
		for (int k = 1; k < p.count; k++)
		{
			assert(p.p[k].midi > p.p[k - 1].midi, "lowest first, no doubled key: %s", p.name());
			assert(p.p[k].staff == p.p[0].staff, "one staff");
			for (int j = 0; j < k; j++) assert(p.p[k].step != p.p[j].step || p.p[k].octave != p.p[j].octave, "one letter each: %s", p.name());
		}
		assert(p.p[2].midi - p.p[0].midi <= 9, "within the span: %s", p.name());
	}
}

<*
 D299, D297: wrong keys add attempts; a chord counts when all its keys are down, struck since its time started.
 D373, D376: the row is chosen at the start; the first note is timed from appearing, the next from the hit before.
*>
fn void a_round() @test
{
	Setup s = sight::DEFAULT_SETUP;
	s.length = 2;
	s.chord = 2;
	s.span = 7;
	Stats st;
	st.init();
	defer st.free();
	Round r;
	r.start(s, &st, 42);
	defer r.free();
	assert(r.row.len() == 2 && r.at == 0, "the whole row at the start");
	assert(!r.row[1].same(&r.row[0]), "no prompt twice in a row");
	Prompt first = *r.current();
	int a = first.p[0].midi;
	int b = first.p[1].midi;
	assert(r.key_down(a, 1) == NOTHING, "nothing counts before it is shown");
	r.key_up(a);
	r.shown(1_000_000_000, 0);
	int wrong = a == 59 ? 58 : 59;
	assert(r.key_down(wrong, 1_100_000_000) == WRONG && r.attempts == 2);
	r.key_up(wrong);
	assert(r.key_down(a, 1_200_000_000) == NOTHING, "half the chord");
	assert(r.key_down(b, 1_500_000_000) == HIT);
	assert(r.hits.len() == 1 && r.hits[0].attempts == 2 && math::abs(r.hits[0].ms - 500) < 0.01, "%f ms", r.hits[0].ms);
	assert(r.at == 1 && r.current().same(&r.row[1]), "on to the next in the row");
	// It was on screen already: drawing it doesn't restart its time.
	r.shown(2_000_000_000, 10);
	Prompt next = *r.current();
	// Keys still held from the last chord don't play the next one.
	for (int i = 0; i < next.count; i++)
	{
		if (r.down[next.p[i].midi]) assert(r.key_down(next.p[i].midi, 2_100_000_000) == NOTHING || i < next.count - 1);
	}
	r.key_up(a);
	r.key_up(b);
	for (int i = 0; i < next.count; i++) r.key_down(next.p[i].midi, 2_510_000_000);
	assert(r.done && r.hits.len() == 2 && math::abs(r.hits[1].ms - 1010) < 0.01, "timed from the hit before: %f", r.hits[1].ms);
	assert(r.hits[1].attempts == 1);
	RoundRecord rec = r.record(1234);
	assert(rec.notes == 2 && rec.first_try == 1 && math::abs(rec.avg_ms - 755) < 0.01 && math::abs(rec.total_s - 1.51) < 0.001,
	       "%f %f", rec.avg_ms, rec.total_s);
	assert(st.notes.len() >= 2, "the notes' times are kept");
}

<* D300: slow and missed notes weigh more; unseen ones are favoured; the stats survive a restart. *>
fn void adaptive_and_storage() @test
{
	String dir = fresh_dir("sight");
	Stats st;
	st.init();
	defer st.free();
	st.record("G:C4", 600, false);
	st.record("G:D4", 2400, true);
	st.record("G:E4", 1200, false);
	double typical = st.typical_ms();
	assert(typical == 1200);
	assert(st.weight("G:D4", typical) > st.weight("G:E4", typical) && st.weight("G:E4", typical) > st.weight("G:C4", typical));
	assert(st.weight("G:F4", typical) == sight::UNSEEN_WEIGHT);
	st.save(dir)!!;
	Stats back;
	back.init();
	defer back.free();
	back.load(dir);
	assert(back.notes.len() == 3 && back.find("G:D4").ema_miss == 1 && back.find("G:C4").ema_ms == 600);
	RoundRecord r = { .time = 99, .setup = sight::DEFAULT_SETUP, .fifths = -2, .avg_ms = 812.5, .median_ms = 700,
	                  .first_try = 25, .total_s = 30.5, .notes = 30 };
	sight::append_round(dir, &r)!!;
	sight::append_round(dir, &r)!!;
	RoundRecord[] all = sight::load_rounds_temp(dir);
	assert(all.len == 2 && all[1].setup.same(&r.setup) && all[1].fifths == -2 && all[1].avg_ms == 812.5 && all[1].notes == 30);
}

<* D384: the reference is the key's tonic, from middle C up (from C3 up on the bass staff). *>
fn void references() @test
{
	Setup s = sight::DEFAULT_SETUP;
	assert(sight::reference(&s, 0).name() == "C4" && sight::reference(&s, 0).midi == 60);
	assert(sight::reference(&s, 6).name() == "F#4");
	assert(sight::reference(&s, -2).name() == "Bb4");
	assert(sight::reference(&s, -6).name() == "Gb4");
	assert(sight::reference(&s, 5).name() == "B4");
	assert(sight::reference(&s, -1).name() == "F4");
	s.clef = BASS;
	assert(sight::reference(&s, 0).name() == "C3" && sight::reference(&s, 3).name() == "A3");
}

<* D380, D385: listening, a prompt's time starts when it is heard, not at the hit before; its notes count apart. *>
fn void a_listening_round() @test
{
	Setup s = sight::DEFAULT_SETUP;
	s.mode = LISTEN;
	s.length = 2;
	Stats st;
	st.init();
	defer st.free();
	Round r;
	r.start(s, &st, 7);
	defer r.free();
	int a = r.current().p[0].midi;
	assert(r.key_down(a, 500_000_000) == NOTHING, "nothing counts before it is heard");
	r.key_up(a);
	r.shown(1_000_000_000, 30); // played now, heard 30 ms later (the audio offset)
	assert(r.key_down(a, 1_630_000_000) == HIT && math::abs(r.hits[0].ms - 600) < 0.01, "%f", r.hits[0].ms);
	r.key_up(a);
	int b = r.current().p[0].midi;
	assert(r.shown_ns == 0, "the next one waits to be played");
	assert(r.key_down(b, 1_700_000_000) == NOTHING, "not before it is heard");
	r.key_up(b);
	r.shown(2_200_000_000, 0);
	assert(r.key_down(b, 2_600_000_000) == HIT && r.done && math::abs(r.hits[1].ms - 400) < 0.01);
	assert(st.find(sight::stat_key(&r.row[0].p[0], &s)) != null && sight::stat_key(&r.row[0].p[0], &s).starts_with("L:"),
	       "heard notes are kept apart from read ones");
	Pitch gb = sight::make_pitch(4, -1, 4, 1); // G flat 4
	Pitch fs = sight::make_pitch(3, 1, 4, 1);  // F sharp 4
	assert(sight::stat_key(&gb, &s) == sight::stat_key(&fs, &s) && sight::stat_key(&fs, &s) == "L:F#4", "heard: the key, not the spelling");
}

<* D380: the mode is kept with a round; rounds from before it read as Read; the modes aren't compared. *>
fn void rounds_keep_the_mode() @test
{
	String dir = fresh_dir("sight-mode");
	String path = string::tformat("%s/sight.csv", dir);
	file::save(path, "time,clef,lo,hi,accidentals,chord,span,length,fifths,avg_ms,median_ms,first_try,total_s,notes\n"
	                 "5,treble,60,84,naturals,1,12,30,0,900.0,850.0,20,40.00,30\n")!!;
	RoundRecord r = { .time = 99, .setup = sight::DEFAULT_SETUP, .avg_ms = 700, .notes = 30 };
	r.setup.mode = LISTEN;
	sight::append_round(dir, &r)!!;
	RoundRecord[] all = sight::load_rounds_temp(dir);
	assert(all.len == 2, "%d", all.len);
	assert(all[0].setup.mode == READ && all[1].setup.mode == LISTEN);
	assert(!all[0].setup.same(&all[1].setup), "a mode is compared only with itself");
}

<*
 D397, D401: the hidden notes are kept with a round (rounds from before have none) and only rounds with as many are
 compared; listening, nothing is hidden; a note read from memory feeds the same statistics as one seen.
*>
fn void rounds_keep_the_hidden_notes() @test
{
	String dir = fresh_dir("sight-hidden");
	String path = string::tformat("%s/sight.csv", dir);
	file::save(path, "time,clef,lo,hi,accidentals,chord,span,length,fifths,avg_ms,median_ms,first_try,total_s,notes,mode\n"
	                 "5,treble,60,84,naturals,1,12,30,0,900.0,850.0,20,40.00,30,read\n")!!;
	RoundRecord r = { .time = 99, .setup = sight::DEFAULT_SETUP, .avg_ms = 700, .notes = 30 };
	r.setup.hidden = 2;
	sight::append_round(dir, &r)!!;
	RoundRecord[] all = sight::load_rounds_temp(dir);
	assert(all.len == 2, "%d", all.len);
	assert(all[0].setup.hidden == 0 && all[1].setup.hidden == 2);
	assert(!all[0].setup.same(&all[1].setup), "rounds with hidden notes are compared apart");
	assert(all[1].setup.same(&r.setup));
	Setup plain = sight::DEFAULT_SETUP;
	assert(sight::stat_key(&&sight::make_pitch(0, 0, 4, 1), &r.setup) == sight::stat_key(&&sight::make_pitch(0, 0, 4, 1), &plain), "one list of notes");
	Setup listen = r.setup;
	listen.mode = LISTEN;
	plain.mode = LISTEN;
	assert(listen.hidden_notes() == 0 && listen.same(&plain), "listening ignores them");
}

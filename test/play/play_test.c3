// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::play_test;
import mtrain::score, mtrain::play;
import std::math;

const int Q = 480;

<* n bars of 4/4. *>
fn Score bars(int n)
{
	Score s;
	s.init(MUSICXML, Q);
	for (int i = 0; i < n; i++)
	{
		s.measures.push({ .tick = (long)i * 4 * Q, .length = 4 * Q, .time = { 4, 4 }, .number = string::format(mem, "%d", i + 1),
		                  .ending = "".copy(mem) });
	}
	return s;
}

fn void note(Score* s, double q, double len, int midi, Hand h = RIGHT, bool tie_stop = false)
{
	long t = (long)math::round(q * Q);
	long d = (long)math::round(len * Q);
	s.notes.push({ .tick = t, .duration = d, .perf_tick = t, .perf_duration = d, .midi = (char)midi, .velocity = 70,
	               .hand = h, .staff = h == RIGHT ? 1 : 2, .voice = 1, .tie_stop = tie_stop });
}

fn void finish(Score* s)
{
	s.sort();
	s.assign_measures();
}

fn void steady_tempo_per_section() @test
{
	Score s = bars(8);
	defer s.free();
	// 60 bpm with small wobbles for four bars, then 120 bpm with one slower bar.
	double[8] bpm = { 60, 58, 62, 60, 120, 120, 100, 120 };
	foreach (i, b : bpm) s.tempos.push({ (long)i * 4 * Q, 60e6 / b });
	note(&s, 0, 1, 60);
	finish(&s);
	Timeline steady;
	steady.build(&s, false);
	defer steady.free();
	assert(math::abs(steady.bars[1].sec - 4) < 1e-9 && math::abs(steady.bars[4].sec - 16) < 1e-9, "section 1 at 60 bpm");
	assert(math::abs(steady.bars[7].sec - 22) < 1e-9 && math::abs(steady.length - 24) < 1e-9, "the one slow bar stays in tempo");
	Timeline rubato;
	rubato.build(&s, true);
	defer rubato.free();
	assert(math::abs(rubato.length - s.tick_to_seconds(8 * 4 * Q)) < 1e-9, "rubato follows the tempo map");
	assert(math::abs(rubato.sec_at(6 * 4 * Q + Q) - s.tick_to_seconds(6 * 4 * Q + Q)) < 1e-9);
	assert(rubato.tick_at(rubato.sec_at(12345)) == 12345, "tick_at inverts sec_at");
	assert(steady.beats.len() == 32 && steady.beats[0].downbeat && !steady.beats[1].downbeat);
	assert(math::abs(steady.beats[17].sec - 16.5) < 1e-9, "beat 2 of bar 5 at 120 bpm");
}

fn void achieved_tempo_of_bars() @test
{
	Score s = bars(4);
	defer s.free();
	s.tempos.push({ 0, 60e6 / 120 }); // 2 s per bar
	note(&s, 0, 1, 60);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(math::abs(t.bars_seconds(-1, -1) - 8) < 1e-9, "the whole piece");
	assert(math::abs(t.bars_seconds(1, 2) - 4) < 1e-9 && math::abs(t.bars_seconds(3, 3) - 2) < 1e-9, "ranges, the last bar");
	assert(t.bars_seconds(2, 4) < 0 && t.bars_seconds(2, 1) < 0, "no such bars");
	assert(math::abs(play::achieved_tempo(4, 8) - 50) < 1e-9, "D264: twice the time is half the tempo");
	assert(play::achieved_tempo(-1, 8) < 0 && play::achieved_tempo(4, 0) < 0, "unknown");
}

fn void repeats_and_chords() @test
{
	Score s = bars(2);
	defer s.free();
	s.measures[1].repeat_backward = true;
	note(&s, 0, 1, 60);
	note(&s, 0, 1, 64);
	note(&s, 0, 1, 64, LEFT);      // the same key in two voices: one key to press
	note(&s, 1, 3, 67);
	note(&s, 4, 4, 67, RIGHT, true); // tied continuation: not a chord of its own
	note(&s, 4, 4, 48, LEFT);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.bars.len() == 4 && t.end_tick == 16 * Q, "repeat written out");
	assert(t.chords.len() == 6, "chords: %d", t.chords.len());
	assert(t.chords[0].count == 2 && t.chords[1].count == 1 && t.chords[2].count == 1);
	assert(t.chords[3].tick == 8 * Q, "the repeat starts again at bar 1");
	PlayNote* g = null;
	foreach (&n : t.notes) if (n.midi == 67 && g == null) g = n;
	assert(g && math::abs(g.on - 0.5) < 1e-9 && math::abs(g.off - 4.0) < 1e-9, "tied G sounds as one note");
}

fn Timeline two_chords(Score* s)
{
	note(s, 0, 1, 60);
	note(s, 0, 1, 64);
	note(s, 1, 1, 67);
	note(s, 2, 1, 67);
	finish(s);
	Timeline t;
	t.build(s, false);
	return t;
}

fn void wait_mode_needs_the_whole_chord() @test
{
	Score s = bars(1);
	defer s.free();
	Timeline t = two_chords(&s);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0);
	assert(ses.state == RUNNING && ses.chord == 0);
	ses.key_down(60, 0.10);
	assert(ses.chord == 0, "one of two keys");
	ses.key_down(62, 0.12);
	assert(ses.ghosts.len() == 1 && ses.ghosts[0].midi == 62, "a wrong key leaves a ghost");
	ses.key_down(64, 0.16);
	assert(ses.chord == 0, "D160: the wrong key is still down");
	ses.key_up(62, 0.20);
	assert(ses.chord == 1, "released: C and E (struck 60 ms apart) count");
	ses.key_up(60, 0.3);
	ses.key_up(64, 0.3);
	ses.key_down(67, 0.4);
	assert(ses.chord == 2, "G");
	ses.key_up(67, 0.5);
	ses.key_down(67, 0.6);
	assert(ses.chord == 3, "repeated G struck again");
	for (double now = 0.6; now < 3; now += 0.016) ses.update(now);
	assert(ses.state == FINISHED, "runs to the end");
	assert(ses.ghosts.len() == 0, "ghosts fade");
}

fn void chord_keys_must_be_struck_together() @test
{
	Score s = bars(1);
	defer s.free();
	Timeline t = two_chords(&s);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0);
	ses.key_down(60, 0.0);
	ses.key_down(64, 0.3);
	assert(ses.chord == 0, "D160: C and E 300 ms apart are not a chord");
	ses.key_up(60, 0.4);
	ses.key_down(60, 0.45);
	assert(ses.chord == 0, "still 150 ms after E");
	ses.key_up(60, 0.5);
	ses.key_up(64, 0.5);
	ses.key_down(64, 0.6);
	ses.key_down(60, 0.65);
	assert(ses.chord == 1, "struck again together");
}

fn void held_key_blocks_until_released() @test
{
	Score s = bars(1);
	defer s.free();
	Timeline t = two_chords(&s);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0);
	ses.key_down(67, 0);    // early: wrong for the first chord ...
	ses.key_down(60, 0.5);
	ses.key_down(64, 0.5);
	assert(ses.chord == 0 && ses.ghosts.len() == 1, "... and it blocks while down");
	ses.key_up(67, 0.6);
	assert(ses.chord == 1, "released: the first chord counts");
	ses.key_down(67, 0.7);
	assert(ses.chord == 1, "C and E still down (their notes have ended): legato overlap");
	ses.key_up(60, 0.75);
	ses.key_up(64, 0.76);
	assert(ses.chord == 2, "releasing them completes the G");
}

fn void keys_the_score_still_holds_are_not_wrong() @test
{
	Score s = bars(1);
	defer s.free();
	note(&s, 0, 2, 48);   // a half note held ...
	note(&s, 0, 1, 64);
	note(&s, 1, 1, 67);   // ... while G comes
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0);
	ses.key_down(48, 0);
	ses.key_down(64, 0.02);
	assert(ses.chord == 1);
	ses.key_up(64, 0.5);
	ses.key_down(67, 0.6);  // C is still down: the score holds it
	assert(ses.chord == 2 && ses.ghosts.len() == 0);
}

fn void listen_mode_schedules_on_the_audio_clock() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 }); // 60 bpm: a quarter is a second
	note(&s, 0, 1, 60);
	note(&s, 4, 2, 72, LEFT);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, LISTEN, LISTEN, 2, true); // 200 %
	defer ses.free();
	ses.start(10);
	assert(ses.state == RUNNING, "starts at once (no count-in, D204)");
	for (double now = 10; now < 16.5; now += 0.01) ses.update(now);
	Out* first = null;
	Out* second = null;
	Out* off = null;
	Out* click = null;
	int beats = 0;
	foreach (&o : ses.out)
	{
		if (o.kind == NOTE_ON && o.a == 60) first = o;
		if (o.kind == NOTE_ON && o.a == 72) second = o;
		if (o.kind == NOTE_OFF && o.a == 60) off = o;
		if (o.kind == CLICK && !beats++) click = o;
	}
	assert(first && math::abs(first.at - 10) < 1e-9 && first.channel == play::CHANNEL_RIGHT, "C at once");
	assert(off && math::abs(off.at - 10.5) < 1e-9);
	assert(second && math::abs(second.at - 12) < 1e-9 && second.channel == play::CHANNEL_LEFT, "bar 2 two seconds later");
	assert(click && math::abs(click.at - 10) < 1e-9 && click.a == 1, "the metronome starts with the music, accented");
	assert(beats == 8, "metronome: %d", beats);
	assert(ses.state == FINISHED);
}

fn void tempo_change_reschedules_from_the_playhead() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	for (int i = 0; i < 8; i++) note(&s, i, 1, 60 + i);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, LISTEN, LISTEN, 1, false);
	defer ses.free();
	ses.start(0);
	for (double now = 0; now < 2.0; now += 0.01) ses.update(now); // two notes
	ses.out.clear();
	ses.set_tempo(0.5, 2.0);
	assert(ses.out.len() > 0 && ses.out[0].kind == CLEAR, "old schedule dropped, sounding notes go on");
	foreach (&o : ses.out) assert(o.kind != NOTE_ON || o.at >= 2.0 + 1e-9 || o.a != 62, "the sounding note is not struck again");
	for (double now = 2.0; now < 4.5; now += 0.01) ses.update(now);
	Out* next = null;
	foreach (&o : ses.out) if (o.kind == NOTE_ON && o.a == 63 && !next) next = o;
	// At 2.0 s the playhead was at 2 song seconds; the note at 3 s comes 2 s later at half speed.
	assert(next && math::abs(next.at - 4.0) < 1e-6, "next note at %f", next ? next.at : -1);
}

<* D140 + D157: the right hand waits, the left is played; the music runs in tempo and stops at each right-hand chord. *>
fn void one_hand_waits_the_other_plays() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 1, 72);           // right: beat 1
	note(&s, 2, 1, 74);           // right: beat 3
	for (int i = 0; i < 4; i++) note(&s, i, 1, 48 + i, LEFT);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, LISTEN, 1, false);
	defer ses.free();
	ses.start(0);
	assert(ses.state == RUNNING, "a played hand runs in tempo, from the start (no count-in, D204)");
	for (double now = 0; now < 6; now += 0.01) ses.update(now);
	assert(ses.state == RUNNING && math::abs(ses.pos - 0) < 1e-9, "stopped at the first right-hand chord");
	int left_ons = 0;
	foreach (&o : ses.out) if (o.kind == NOTE_ON) left_ons++;
	assert(left_ons == 0, "nothing played past the player's chord: %d", left_ons);
	ses.out.clear();
	ses.key_down(72, 6.0);
	for (double now = 6.0; now < 10; now += 0.01) ses.update(now);
	Out* l49 = null;
	Out* l50 = null;
	foreach (&o : ses.out)
	{
		assert(o.kind != NOTE_ON || o.channel == play::CHANNEL_LEFT, "only the left hand sounds");
		if (o.kind == NOTE_ON && o.a == 48) assert(math::abs(o.at - 6.0) < 1e-9, "left note with the chord");
		if (o.kind == NOTE_ON && o.a == 49) l49 = o;
		if (o.kind == NOTE_ON && o.a == 50) l50 = o;
	}
	assert(l49 && math::abs(l49.at - 7.0) < 1e-9, "one beat later in tempo");
	assert(!l50, "stopped again at the right hand's next chord (beat 3)");
	assert(math::abs(ses.pos - 2) < 1e-9);
}

fn void muted_hand_and_seek() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	for (int i = 0; i < 8; i++)
	{
		note(&s, i, 1, 60 + i);
		note(&s, i, 1, 40 + i, LEFT);
	}
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, LISTEN, MUTED, 1, false);
	defer ses.free();
	ses.start(0);
	for (double now = 0; now < 8; now += 0.01) ses.update(now);
	foreach (&o : ses.out) assert(o.kind != NOTE_ON || o.channel == play::CHANNEL_RIGHT, "the muted hand is silent");
	ses.out.clear();
	ses.seek(6, 8);
	assert(ses.out[0].kind == SILENCE && math::abs(ses.pos - 6) < 1e-9);
	for (double now = 8; now < 8.5; now += 0.01) ses.update(now);
	Out* first = null;
	foreach (&o : ses.out) if (o.kind == NOTE_ON && !first) first = o;
	assert(first && first.a == 66 && math::abs(first.at - 8) < 1e-9, "plays on from the new position at once");
	// Switch the right hand to waiting: the next right-hand chord becomes the one to play.
	ses.set_hand(RIGHT, WAIT, 8.5);
	assert(ses.current_chord() && ses.current_chord().sec >= 6.5 - 1e-9);
}


<* A note with its written pitch (ornaments need the step; C major). *>
fn Note* pitched(Score* s, double q, double len, int midi, int step, int octave, Hand h = RIGHT)
{
	note(s, q, len, midi, h);
	Note* n = &s.notes[^1];
	n.step = (char)step;
	n.octave = (char)octave;
	n.type = QUARTER;
	return n;
}

fn PlayNote*[] played(Timeline* t, double from, double to)
{
	PlayNote*[] out = mem::talloc_array(PlayNote*, t.notes.len());
	sz n = 0;
	foreach (&p : t.notes) if (p.on >= from - 1e-9 && p.on < to - 1e-9) out[n++] = p;
	return out[:n];
}

<* D163: trills, mordents and turns are played as notes. *>
fn void ornaments_are_played_out() @test
{
	Score s = bars(1); // 120 bpm: a quarter is 0.5 s, a 32nd 0.0625 s
	defer s.free();
	pitched(&s, 0, 1, 72, 0, 5).ornaments = score::ORN_TRILL;           // C5 trill
	pitched(&s, 1, 1, 76, 2, 5).ornaments = score::ORN_MORDENT;         // E5 mordent (lower)
	pitched(&s, 2, 1, 79, 4, 5).ornaments = score::ORN_TURN;            // G5 turn
	pitched(&s, 3, 1, 72, 0, 5).ornaments = score::ORN_INVERTED_MORDENT;
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	PlayNote*[] trill = played(&t, 0, 0.5);
	assert(trill.len == 7, "a 32nd trill over a quarter, ending on the note: %d", trill.len);
	foreach (i, p : trill) assert(p.midi == (i % 2 == 0 ? 72 : 74), "C D C D ...");
	assert(math::abs(trill[^1].off - 0.5) < 1e-6);
	PlayNote*[] mordent = played(&t, 0.5, 1.0);
	assert(mordent.len == 3 && mordent[0].midi == 76 && mordent[1].midi == 74 && mordent[2].midi == 76);
	assert(math::abs(mordent[2].off - 1.0) < 1e-6, "the last note is held");
	PlayNote*[] turn = played(&t, 1.0, 1.5);
	assert(turn.len == 4 && turn[0].midi == 81 && turn[1].midi == 79 && turn[2].midi == 77 && turn[3].midi == 79, "A G F G");
	PlayNote*[] upper = played(&t, 1.5, 2.0);
	assert(upper.len == 3 && upper[1].midi == 74, "inverted mordent: C D C");
}

<* D163: slashed grace notes just before the beat, unslashed ones on the beat taking time; arpeggios roll. *>
fn void grace_notes_and_arpeggios() @test
{
	Score s = bars(1);
	defer s.free();
	note(&s, 0, 1, 60);
	note(&s, 1, 0, 74);       // slashed grace before the E on beat 2
	s.notes[^1].grace = true;
	s.notes[^1].grace_slash = true;
	s.notes[^1].grace_order = 1;
	note(&s, 1, 1, 76);
	note(&s, 2, 0, 74);       // an eighth appoggiatura before the half note on beat 3
	s.notes[^1].grace = true;
	s.notes[^1].grace_order = 1;
	s.notes[^1].type = EIGHTH;
	note(&s, 2, 2, 72);
	for (int i = 0; i < 3; i++)
	{
		note(&s, 0, 1, 48 + i * 4, LEFT); // a rolled C major chord in the left hand on beat 1
		s.notes[^1].ornaments = score::ORN_ARPEGGIO;
	}
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	PlayNote* g1 = null;
	PlayNote* e = null;
	PlayNote* g2 = null;
	PlayNote* c = null;
	double[3] roll;
	foreach (&p : t.notes)
	{
		if (p.midi == 74 && p.on < 0.75) g1 = p;
		if (p.midi == 74 && p.on >= 0.75) g2 = p;
		if (p.midi == 76) e = p;
		if (p.midi == 72) c = p;
		if (p.hand == LEFT) roll[(p.midi - 48) / 4] = p.on;
	}
	assert(g1 && e && g1.on < 0.5 && g1.off <= 0.5 + 1e-9 && math::abs(e.on - 0.5) < 1e-9, "acciaccatura before the beat");
	assert(g2 && c && math::abs(g2.on - 1.0) < 1e-9 && math::abs(c.on - 1.25) < 1e-9, "appoggiatura on the beat: the C waits an eighth");
	assert(math::abs(c.off - 2.0) < 1e-9, "the main note still ends on time");
	assert(roll[0] == 0 && roll[1] > roll[0] && roll[2] > roll[1] && roll[2] < 0.1, "rolled from the bottom");
}

<* D164: a fermata holds twice as long; what follows (and the metronome) waits. *>
fn void fermata_holds() @test
{
	Score s = bars(2);
	defer s.free();
	note(&s, 0, 1, 60);
	note(&s, 3, 1, 67);
	s.notes[^1].articulations = score::ART_FERMATA;
	note(&s, 4, 1, 72);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(math::abs(t.bars[1].sec - 2.5) < 1e-9, "bar 2 starts half a second later: %f", t.bars[1].sec);
	PlayNote* g = null;
	foreach (&p : t.notes) if (p.midi == 67) g = p;
	assert(g && math::abs(g.on - 1.5) < 1e-9 && math::abs(g.off - 2.5) < 1e-9, "held twice as long");
	assert(math::abs(t.length - 4.5) < 1e-9);
	assert(t.beats.len() == 8 && math::abs(t.beats[4].sec - 2.5) < 1e-9, "the next beat waits");
}

<* D162: grace notes and the notes of a mordent are steps; the chord's other notes stay held. *>
fn void wait_steps_for_ornaments() @test
{
	Score s = bars(1);
	defer s.free();
	note(&s, 0, 0, 74);     // slashed grace D5 before C5
	s.notes[^1].grace = true;
	s.notes[^1].grace_slash = true;
	s.notes[^1].grace_order = 1;
	note(&s, 0, 1, 72);
	pitched(&s, 1, 1, 76, 2, 5).ornaments = score::ORN_MORDENT; // E5 with a mordent ...
	note(&s, 1, 1, 48, LEFT);                                   // ... over a left-hand C3
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.chords.len() == 5, "grace, C, E+C3, D, E: %d", t.chords.len());
	assert(t.keys[t.chords[0].first].midi == 74 && t.keys[t.chords[1].first].midi == 72);
	assert(t.chords[3].main == 2 && t.keys[t.chords[3].first].midi == 74 && t.keys[t.chords[4].first].midi == 76);
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0);
	ses.key_down(74, 0.1);
	assert(ses.chord == 1, "the grace note first");
	ses.key_up(74, 0.15);
	ses.key_down(72, 0.2);
	ses.key_up(72, 0.3);
	assert(ses.chord == 2);
	ses.key_down(76, 0.4);
	ses.key_down(48, 0.42);
	assert(ses.chord == 3, "the chord");
	ses.key_up(76, 0.5);
	ses.key_down(74, 0.55);
	assert(ses.chord == 4 && ses.ghosts.len() == 0, "the lower note, with the left hand's C still held");
	ses.key_up(74, 0.6);
	ses.key_down(76, 0.65);
	assert(ses.chord == 5, "back to the main note");
}

<* D162: an arpeggiated chord may be rolled (the 120 ms window doesn't apply). *>
fn void rolled_chord_in_wait_mode() @test
{
	Score s = bars(1);
	defer s.free();
	for (int i = 0; i < 3; i++)
	{
		note(&s, 0, 1, 60 + i * 4);
		s.notes[^1].ornaments = score::ORN_ARPEGGIO;
	}
	note(&s, 1, 1, 72);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.chords[0].rolled && !t.chords[1].rolled);
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0);
	ses.key_down(60, 0.0);
	ses.key_down(64, 0.3);
	ses.key_down(68, 0.6);
	assert(ses.chord == 1, "rolled over 600 ms");
}

<* D224/D226: a run of some bars plays them once: nothing after their end sounds, and what sounds stops there. *>
fn void segment_run_in_tempo() @test
{
	Score s = bars(3); // 120 bpm: a bar is 2 s
	defer s.free();
	for (int q = 0; q < 12; q++) note(&s, q, 1, 60 + q);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, LISTEN, LISTEN, 1, true);
	defer ses.free();
	ses.set_end(4); // bar 2
	ses.start(0, 2);
	assert(ses.state == RUNNING);
	int ons = 0;
	int clicks = 0;
	bool stopped = false;
	double finished_at = -1;
	for (double now = 0; now < 5; now += 0.01)
	{
		ses.update(now);
		if (ses.state == FINISHED && finished_at < 0) finished_at = now;
		foreach (&o : ses.out)
		{
			if (o.kind == NOTE_ON)
			{
				assert(o.a >= 64 && o.a <= 67, "only bar 2's notes: %d", o.a);
				ons++;
			}
			if (o.kind == CLICK)
			{
				assert(o.at < 2.0 - 1e-9, "no click at or after the end");
				clicks++;
			}
			if (o.kind == CHANNEL_OFF) stopped = true;
		}
		ses.out.clear();
	}
	assert(ons == 4, "bar 2 once: %d", ons);
	assert(clicks == 4, "its four beats: %d", clicks);
	assert(finished_at >= 2.0 - 1e-9 && finished_at < 2.05, "finished at the bar's end: %f", finished_at);
	assert(stopped, "what still sounds stops at the end");
	// Retry: the same bars again.
	ses.start(10, 2);
	assert(ses.state == RUNNING && ses.end == 4);
}

<* D224 in Wait mode: after the last chord before its end the run goes on in tempo to that end. *>
fn void segment_run_while_waiting() @test
{
	Score s = bars(2);
	defer s.free();
	note(&s, 0, 2, 60);
	note(&s, 2, 2, 62);
	note(&s, 4, 2, 64);
	note(&s, 6, 2, 65);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.set_end(2); // the first bar: C and D
	ses.start(0, 0);
	ses.key_down(60, 0.1);
	ses.key_up(60, 0.2);
	assert(ses.chord == 1);
	ses.key_down(62, 0.3);
	assert(!ses.has_chord() && !ses.current_chord(), "E is after the end");
	for (double now = 0.3; now < 1.9; now += 0.01) ses.update(now);
	assert(ses.state == RUNNING, "D274: the bar takes its two seconds");
	for (double now = 1.9; now < 3 && ses.state != FINISHED; now += 0.01) ses.update(now);
	assert(ses.state == FINISHED && math::abs(ses.pos - 2) < 1e-2, "ran to the end: %f", ses.pos);
}

<* Listen session output from start to finish at 100 Hz. *>
fn void run_listen(Session* ses, Timeline* t, double until = 1e9)
{
	ses.init(t, LISTEN, LISTEN, 1, false);
	ses.start(0, 0);
	for (double now = 0; now < until && ses.state != FINISHED; now += 0.01) ses.update(now);
}

fn void repeated_notes_sound_again() @test
{
	Score s = bars(1);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	// The same key three times, each starting where the last ends; then struck again while still sounding.
	note(&s, 0, 1, 60);
	note(&s, 1, 1, 60);
	note(&s, 2, 1, 60);
	note(&s, 3, 1, 64);
	note(&s, 3.25, 0.5, 64);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.notes.len() == 5);
	assert(math::abs(t.notes[3].off - 3.25) < 1e-9, "a key struck again ends its earlier note there");
	Session ses;
	run_listen(&ses, &t);
	defer ses.free();
	// Applied by frame (stable), a key must never be released after it was struck again at the same moment.
	double last_on = -1;
	foreach (&o : ses.out)
	{
		if (o.a != 60 || (o.kind != NOTE_ON && o.kind != NOTE_OFF)) continue;
		if (o.kind == NOTE_OFF) assert(o.at > last_on + 1e-9 || last_on < 0 || o.at < last_on - 1e-9, "release after the re-strike at %f", o.at);
		if (o.kind == NOTE_ON) last_on = o.at;
	}
	// The release at 1.0 is queued before the strike at 1.0.
	int off_at_1 = -1;
	int on_at_1 = -1;
	foreach (i, &o : ses.out)
	{
		if (o.a != 60 || math::abs(o.at - 1) > 1e-9) continue;
		if (o.kind == NOTE_OFF) off_at_1 = (int)i;
		if (o.kind == NOTE_ON) on_at_1 = (int)i;
	}
	assert(off_at_1 >= 0 && on_at_1 > off_at_1, "release first, then strike");
}

fn void unisons_sound_once() @test
{
	Score s = bars(1);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 1, 67);
	note(&s, 0, 2, 67); // a second voice on the same key
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.notes.len() == 1 && math::abs(t.notes[0].off - 2) < 1e-9, "one note, as long as the longer");
}

fn void the_end_lets_go() @test
{
	Score s = bars(1);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 4, 60);
	s.notes[0].perf_duration = 6 * Q; // a recording holds the last chord past the barline
	s.pedals.push({ 0, true });
	s.pedals.push({ 6 * Q, false }); // and lets the pedal up after the end
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.pedals.len() == 2 && math::abs(t.pedals[1].sec - 6) < 1e-9, "the pedal up after the last bar stays");
	Session ses;
	run_listen(&ses, &t);
	defer ses.free();
	assert(ses.state == FINISHED);
	bool off = false;
	int ups = 0;
	foreach (&o : ses.out)
	{
		if (o.kind == NOTE_OFF && o.a == 60 && math::abs(o.at - 6) < 1e-9) off = true;
		if (o.kind == PEDAL && o.a == 0 && math::abs(o.at - 6) < 1e-9) ups++;
	}
	assert(off, "the release after the end is still sent");
	assert(ups == 2, "the pedal goes up on both hands' channels: %d", ups);
}

fn void resuming_in_a_pedalled_passage() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 8, 60);
	s.pedals.push({ Q, true });
	s.pedals.push({ 6 * Q, false });
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, LISTEN, LISTEN, 1, false);
	defer ses.free();
	ses.start(0, 0);
	for (double now = 0; now < 3; now += 0.01) ses.update(now);
	ses.pause(3);
	ses.out.clear();
	ses.resume(10);
	bool down = false;
	foreach (&o : ses.out) if (o.kind == PEDAL && o.a == 1 && math::abs(o.at - 10) < 1e-9) down = true;
	assert(down, "the pedal goes down again when the music goes on");
	ses.out.clear();
	ses.seek(0.5, 11); // before the pedal
	foreach (&o : ses.out) assert(o.kind != PEDAL || o.a == 0 || o.at > 11.4, "no pedal before it is pressed");
}

<* D192: the file's volume, pan and reverb play along; wherever playing starts they are as the file has them there. *>
fn void file_controllers_follow_the_music() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 8, 60);
	s.controls.push({ 0, 91, 127, 0 });
	s.controls.push({ 4 * Q, 7, 80, 1 });
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.controls.len() == 2 && math::abs(t.controls[1].sec - 4) < 1e-9);
	Session ses;
	ses.init(&t, LISTEN, MUTED, 1, false);
	defer ses.free();
	ses.start(0, 0);
	// At the start: every controller set (the reverb from the file, the rest at their defaults), on the listening
	// hand's channel only.
	int reverb = -1;
	int volume = -1;
	foreach (&o : ses.out)
	{
		if (o.kind != CONTROL) continue;
		assert(o.channel == play::CHANNEL_RIGHT);
		if (o.a == 91) reverb = o.b;
		if (o.a == 7) volume = o.b;
	}
	assert(reverb == 127 && volume == 100, "reverb %d volume %d", reverb, volume);
	ses.out.clear();
	for (double now = 0; now < 5; now += 0.01) ses.update(now);
	bool quieter = false;
	foreach (&o : ses.out) if (o.kind == CONTROL && o.a == 7 && o.b == 80 && math::abs(o.at - 4) < 1e-9) quieter = true;
	assert(quieter, "the volume change at bar 2");
	// Jumping back before it: the volume as it was there.
	ses.out.clear();
	ses.seek(1, 10);
	foreach (&o : ses.out) if (o.kind == CONTROL && o.a == 7) assert(o.b == 100);
}

<* D196: in pure Wait mode a key outside the player's keyboard is played for them, when they complete its chord. *>
fn void notes_outside_the_keyboard_come_with_the_chord() @test
{
	Score s = bars(1);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 1, 60);
	note(&s, 0, 1, 96); // above a 49-key keyboard (C2-C6 = 36-84)
	note(&s, 1, 1, 100); // a chord made only of notes above it
	note(&s, 2, 1, 62);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.set_range(36, 84, 0);
	ses.start(1, 0);
	assert(ses.current_chord() && ses.current_chord().count == 2, "C4 and C7 struck together");
	assert(!ses.in_chord(96) && ses.in_chord(60), "only the key on the keyboard is to play");
	ses.update(1.01);
	foreach (&o : ses.out) assert(o.kind != NOTE_ON || o.a != 96, "not before the player's chord");
	ses.key_down(60, 1.02);
	assert(ses.chord > 0, "C4 alone completes the chord");
	ses.out.clear();
	for (double now = 1.02; now < 4; now += 0.01) ses.update(now);
	int at_96 = 0;
	int at_100 = 0;
	foreach (&o : ses.out)
	{
		if (o.kind == NOTE_ON && o.a == 96) at_96++;
		if (o.kind == NOTE_ON && o.a == 100) at_100++;
	}
	assert(at_96 == 1, "the high note sounds with the chord: %d", at_96);
	assert(at_100 == 1, "the chord of only high notes plays by itself on the way: %d", at_100);
	WaitChord* c = ses.current_chord();
	assert(c && t.keys[c.first].midi == 62, "the next chord to play is D4, the high-only chord was not waited for");
}

<* D196 in tempo (one hand listening): the waiting hand's high note waits for its chord too, then plays on time. *>
fn void notes_outside_the_keyboard_in_tempo() @test
{
	Score s = bars(1);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 1, 60, LEFT);       // played for you
	note(&s, 1, 1, 64);             // the player's
	note(&s, 1, 1, 100);            // the same chord, above the keyboard
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, LISTEN, 1, false);
	defer ses.free();
	ses.set_range(36, 84, 0);
	ses.start(0, 0);
	for (double now = 0; now < 3; now += 0.01) ses.update(now); // stops at beat 2 for the player
	bool early = false;
	foreach (&o : ses.out) if (o.kind == NOTE_ON && o.a == 100) early = true;
	assert(!early, "the high note waits for the player's chord");
	ses.out.clear();
	ses.key_down(64, 3);
	for (double now = 3; now < 3.5; now += 0.01) ses.update(now);
	bool with_chord = false;
	foreach (&o : ses.out) if (o.kind == NOTE_ON && o.a == 100 && o.channel == play::CHANNEL_RIGHT && math::abs(o.at - 3) < 0.02) with_chord = true;
	assert(with_chord, "it sounds the moment the chord is complete, on the waiting hand's channel");
}

// ---------------------------------------------------------------------------------------------
// Judging (milestone 3 step 1)

fn void windows_and_accuracy() @test
{
	assert(play::judgement_of(0.035) == PERFECT && play::judgement_of(-0.036) == GREAT);
	assert(play::judgement_of(0.07) == GREAT && play::judgement_of(0.1) == GOOD && play::judgement_of(-0.12) == GOOD);
	assert(play::judgement_of(0.15) == MEH && play::judgement_of(0.18) == MEH && play::judgement_of(0.181) == MISS, "D250");
	assert(play::accuracy_of(0.015) == 1 && play::accuracy_of(-0.01) == 1, "D51 plateau");
	assert(math::abs(play::accuracy_of(0.0975) - 0.5) < 1e-9, "halfway down the slope");
	assert(play::accuracy_of(0.18) == 0 && play::accuracy_of(0.3) == 0);
}

<* Four right-hand quarters at 120 bpm (0, 0.5, 1, 1.5 s), one left-hand note. *>
fn Score judged_piece()
{
	Score s = bars(2);
	for (int i = 0; i < 4; i++) note(&s, i, 1, 60 + i);
	note(&s, 0, 2, 48, LEFT);
	finish(&s);
	return s;
}

<* D208, D250, D251: the Play hand's notes judged by timing; a passed note is a Miss; a press that hits nothing is wrong. *>
fn void play_hand_is_judged() @test
{
	Score s = judged_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, PLAY, LISTEN, 1, false);
	defer ses.free();
	assert(ses.scored());
	ses.start(0, 0);
	ses.key_down(60, 0.010);
	ses.key_up(60, 0.2);
	ses.key_down(61, 0.560);
	ses.key_down(62, 1.150);
	for (double now = 0; now < 2.2; now += 0.01) ses.update(now);
	Tally* y = &ses.tally;
	assert(y.counts[Judgement.PERFECT.ordinal] == 1 && y.counts[Judgement.GREAT.ordinal] == 1);
	assert(y.counts[Judgement.MEH.ordinal] == 1, "150 ms late: Meh");
	assert(y.counts[Judgement.MISS.ordinal] == 1, "the fourth note was never played");
	assert(y.max_combo == 3 && y.combo == 0, "Meh kept the combo, the Miss broke it");
	double acc = (1 + play::accuracy_of(0.06) + play::accuracy_of(0.15) + 0) / 4;
	assert(math::abs(y.accuracy() - acc) < 1e-9, "accuracy %f", y.accuracy());
	assert(ses.errs.len() == 3 && math::abs(ses.errs[1].err - 0.06) < 1e-9);
	// The left hand (Listen) isn't judged: no Miss for it, and pressing its note is wrong (D251).
	Session two;
	two.init(&t, PLAY, LISTEN, 1, false);
	defer two.free();
	two.start(0, 0);
	two.key_down(48, 0.0);
	two.key_down(60, 0.0);
	two.key_down(60, 0.02); // the same key again
	assert(two.tally.wrong == 2 && two.tally.combo == 0 && two.wrong_down[60], "wrong: %d", two.tally.wrong);
	two.key_up(60, 0.1);
	assert(!two.wrong_down[60]);
}

<* Errors are in real time (tempo %), less the player's offset (D19). *>
fn void judging_tempo_and_offset() @test
{
	Score s = judged_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, PLAY, MUTED, 0.5, false);
	defer ses.free();
	ses.offset = 0.02;
	ses.start(10, 0);
	ses.key_down(60, 10.025);       // 25 ms after the note, 20 of them the offset
	ses.key_down(61, 10 + 1.0 + 0.08); // the second note (0.5 song s) comes a second later at half speed
	assert(math::abs(ses.errs[0].err - 0.005) < 1e-9 && ses.errs[0].j == PERFECT);
	assert(math::abs(ses.errs[1].err - 0.06) < 1e-9 && ses.errs[1].j == GREAT, "err %f", ses.errs[1].err);
}

<* D71: a grace note counts near its beat without timing; a trill's notes while it lasts are not wrong. *>
fn void ornaments_are_lenient() @test
{
	Score s = bars(1);
	defer s.free();
	note(&s, 0, 2, 60); // a trill on C over a half note
	s.notes[^1].ornaments = score::ORN_TRILL;
	s.notes[^1].step = 0;
	s.notes[^1].octave = 4;
	note(&s, 2, 0, 65); // a grace note before the E on beat 3
	s.notes[^1].grace = true;
	s.notes[^1].grace_slash = true;
	note(&s, 2, 1, 64);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.zones.len() == 1 && t.zones[0].a == 60 && t.zones[0].b == 62, "C and D");
	int lenient = 0;
	foreach (&g : t.targets) if (g.lenient) lenient++;
	assert(t.targets.len() == 3 && lenient == 1);
	Session ses;
	ses.init(&t, PLAY, MUTED, 1, false);
	defer ses.free();
	ses.start(0, 0);
	ses.key_down(60, 0.0);
	foreach (k, at : (double[4]){ 0.1, 0.2, 0.3, 0.4 }) ses.key_down(k % 2 ? (char)60 : (char)62, at);
	assert(ses.tally.wrong == 0, "the trill's notes");
	ses.key_down(65, 0.85); // the grace note 150 ms early
	ses.key_down(64, 1.0);
	ses.key_down(67, 1.1);  // not part of anything
	for (double now = 0; now < 2.5; now += 0.01) ses.update(now);
	Tally* y = &ses.tally;
	assert(y.ornaments_hit == 1 && y.ornaments_missed == 0);
	assert(y.counts[Judgement.PERFECT.ordinal] == 2 && y.wrong == 1, "wrong %d", y.wrong);
	assert(y.max_combo == 2, "an ornament's note doesn't count in the combo: %d", y.max_combo);
}

<* D196: a Play hand's notes outside the keyboard are played for you and not judged; D224: only the run's notes. *>
fn void judging_range_and_segment() @test
{
	Score s = judged_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, PLAY, PLAY, 1, false);
	defer ses.free();
	ses.set_range(55, 80, 0);
	ses.set_end(1.0); // the first two beats
	ses.start(0, 0);
	bool sounded = false;
	for (double now = 0; now < 1.5 && ses.state != FINISHED; now += 0.01)
	{
		ses.update(now);
		foreach (&o : ses.out) if (o.kind == NOTE_ON && o.a == 48) sounded = true;
		ses.out.clear();
	}
	assert(sounded, "the left-hand C3 is played for you");
	assert(ses.tally.counts[Judgement.MISS.ordinal] == 2, "only C4 and C#4 are judged (and missed): %d", ses.tally.counts[Judgement.MISS.ordinal]);
	// Waiting is never scored.
	Session w;
	w.init(&t, WAIT, LISTEN, 1, false);
	defer w.free();
	w.start(0, 0);
	w.key_down(70, 0.1);
	assert(!w.scored() && w.tally.wrong == 0);
}

// ---------------------------------------------------------------------------------------------
// Results (milestone 3 step 2)

fn void grades() @test
{
	assert(play::grade_of(1) == SS && play::grade_of(0.999) == S && play::grade_of(0.95) == S);
	assert(play::grade_of(0.9) == A && play::grade_of(0.85) == B && play::grade_of(0.7) == C && play::grade_of(0.69) == D);
}

<* D79, D254, D256: a timed run's grade, histogram, average error, accuracy per bar and weak spots. *>
fn void timed_run_result() @test
{
	Score s = judged_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, PLAY, LISTEN, 1, false);
	defer ses.free();
	ses.start(0, 0);
	ses.key_down(60, 0.010);
	ses.key_down(61, 0.560);
	ses.key_down(62, 1.150);
	ses.key_down(70, 1.2);
	for (double now = 0; now < 5; now += 0.01) ses.update(now);
	assert(ses.state == FINISHED);
	RunResult r;
	defer r.free();
	r.from_session(&ses);
	assert(r.timed && r.wrong == 1 && r.timed_hits == 3);
	assert(math::abs(r.accuracy - ses.tally.accuracy()) < 1e-12 && r.grade == D);
	assert(r.hist[19] == 1 && r.hist[24] == 1 && r.hist[33] == 1, "10, 60 and 150 ms late");
	assert(math::abs(r.mean_err - (0.01 + 0.06 + 0.15) / 3) < 1e-9);
	assert(r.bars.len() == 2 && r.bars[0].n == 5 && r.bars[0].misses == 1 && r.bars[0].wrong == 1, "all in bar 1");
	assert(r.bars[1].n == 0 && r.bars[1].accuracy() == 1, "bar 2 has nothing to play");
	assert(r.weak_n == 1 && r.weak[0].from == 0 && r.weak[0].to == 0 && r.weak[0].misses == 1);
	assert(r.seconds > 4 && r.seconds < 5, "time taken %f", r.seconds);
}

<* D257: a Wait run is graded by the chords right on the first try. *>
fn void wait_run_result() @test
{
	Score s = bars(2);
	defer s.free();
	for (int i = 0; i < 8; i++) note(&s, i, 1, 60 + i);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0, 0);
	double now = 0.1;
	for (int i = 0; i < 8; i++)
	{
		if (i == 1 || i == 5)
		{
			ses.key_down((char)(80 + i), now); // a wrong key first
			ses.key_up((char)(80 + i), now + 0.05);
			now += 0.1;
		}
		ses.key_down((char)(60 + i), now);
		ses.key_up((char)(60 + i), now + 0.05);
		now += 0.2;
		ses.update(now);
	}
	for (int k = 0; k < 300 && ses.state != FINISHED; k++) ses.update(now += 0.01);
	assert(ses.state == FINISHED);
	RunResult r;
	defer r.free();
	r.from_session(&ses);
	assert(!r.timed && r.chords == 8 && r.first_try == 6 && r.wrong == 2);
	assert(math::abs(r.accuracy - 0.75) < 1e-12 && r.grade == C);
	assert(r.bars[0].misses == 1 && r.bars[1].misses == 1 && r.bars[0].n == 4, "one slip in each bar");
	assert(r.weak_n == 1 && r.weak[0].from == 0 && r.weak[0].to == 1, "both bars at 75 %: one stretch");
}

<* Feeds frames of 1/60 s up to audio-clock time `to`. *>
fn void run_until(Session* ses, double* now, double to)
{
	while (*now + 1.0 / 60 < to) ses.update(*now += 1.0 / 60);
	ses.update(*now = to);
}

<* Four one-second chords from second 1 of a 6 s piece (60 bpm, bars of 4/4: the run is bars 1-2 up to 8 s). *>
fn Score timed_wait_piece()
{
	Score s = bars(2);
	s.tempos.push({ 0, 60e6 / 60 });
	for (int i = 0; i < 4; i++) note(&s, (double)(1 + i), 1, 60 + i);
	finish(&s);
	return s;
}

<*
 D272: a Wait run takes its whole length: in tempo to the first chord, standing there until a key is pressed, and in
 tempo from the last chord to the end. Playing in time takes exactly the run's length, however long the first key took.
*>
fn void wait_run_time() @test
{
	Score s = timed_wait_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0, 0);
	double now = 0;
	run_until(&ses, &now, 0.5);
	assert(math::abs(ses.pos - 0.5) < 1e-9, "in tempo to the first chord: %f", ses.pos);
	run_until(&ses, &now, 6); // standing at the first chord (second 1) for five seconds
	assert(ses.pos == 1 && math::abs(ses.wait_seconds() - 1) < 1e-9, "the time stands: %f", ses.wait_seconds());
	for (int i = 0; i < 4; i++)
	{
		run_until(&ses, &now, 6.004 + (double)i); // in time, between two frames
		ses.key_down((char)(60 + i), now + 0.003);
		ses.key_up((char)(60 + i), now + 0.004);
	}
	run_until(&ses, &now, 12); // the last chord is at 4 s, played at 9 s: 4 more seconds to the end
	assert(ses.state == RUNNING && math::abs(ses.pos - 7) < 0.2, "in tempo to the end: %f", ses.pos);
	run_until(&ses, &now, 14.5);
	assert(ses.state == FINISHED);
	RunResult r;
	defer r.free();
	r.from_session(&ses);
	assert(math::abs(r.seconds - 8) < 1e-6, "played in time: the run's 8 s, %f", r.seconds);
}

<* D272: a wrong key sets the time going again, pauses don't count, and a first key before the chord stops nothing. *>
fn void wait_run_time_keys_and_pauses() @test
{
	Score s = timed_wait_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0, 0);
	double now = 0;
	run_until(&ses, &now, 3);
	ses.key_down(80, now); // wrong, 2 s after arriving: from here the time counts
	ses.key_up(80, now);
	run_until(&ses, &now, 5);
	ses.pause(now);
	run_until(&ses, &now, 15);
	ses.resume(now);
	for (int i = 0; i < 4; i++)
	{
		ses.key_down((char)(60 + i), now);
		ses.key_up((char)(60 + i), now);
	}
	run_until(&ses, &now, 25);
	// 1 s to the first chord, 2 s after the wrong key, then the music's 7 s from the first chord to the end.
	assert(ses.state == FINISHED && math::abs(ses.wait_seconds() - 10) < 1e-6, "%f", ses.wait_seconds());

	// Everything completed before the music got there: nothing stands, and the run still takes its whole length.
	ses.start(30, 0);
	now = 30;
	run_until(&ses, &now, 30.5);
	for (int i = 0; i < 4; i++)
	{
		ses.key_down((char)(60 + i), now);
		ses.key_up((char)(60 + i), now);
	}
	run_until(&ses, &now, 40);
	assert(ses.state == FINISHED && math::abs(ses.wait_seconds() - 8) < 1e-6, "%f", ses.wait_seconds());
}

<*
 D274: a Wait run is never faster than the piece, however early the keys come: before the music gets to a chord, or
 stamped a moment before it got there but handled a frame later.
*>
fn void wait_run_is_never_faster() @test
{
	Score s = timed_wait_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	// Each key this long before (-) or after (+) the music reaches its chord, handled at the next frame.
	double[6] offsets = { -1.0, -0.3, -0.005, 0.0, 0.005, 0.7 };
	foreach (offset : offsets)
	{
		Session ses;
		ses.init(&t, WAIT, WAIT, 1, false);
		defer ses.free();
		ses.start(0, 0);
		double now = 0;
		double late = 0; // how much the music has stood so far
		for (int i = 0; i < 4; i++)
		{
			double at = 1 + (double)i + late + offset;
			double frame = math::ceil(at * 60 + 0.5) / 60;
			if (frame > now) run_until(&ses, &now, frame);
			ses.key_down((char)(60 + i), at);
			ses.key_up((char)(60 + i), at);
			if (offset > 0) late += offset;
		}
		run_until(&ses, &now, 30);
		assert(ses.state == FINISHED);
		// Late keys cost their lateness, except at the first chord, where the time stands.
		double expected = 8 + 3 * math::max(offset, 0.0);
		assert(math::abs(ses.wait_seconds() - expected) < 1e-6, "offset %f: %f s, expected %f", offset, ses.wait_seconds(), expected);
	}
}

<* D272 with a listening hand: the same time, the music running in tempo. *>
fn void wait_run_time_with_a_listening_hand() @test
{
	Score s = timed_wait_piece();
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, LISTEN, 1, false);
	defer ses.free();
	ses.start(0, 0);
	double now = 0;
	for (int i = 0; i < 4; i++)
	{
		run_until(&ses, &now, 4.0 + (double)i); // the first key 3 s after arriving, then in time
		ses.key_down((char)(60 + i), now);
		ses.key_up((char)(60 + i), now);
	}
	run_until(&ses, &now, 15);
	assert(ses.state == FINISHED && math::abs(ses.wait_seconds() - 8) < 1e-6, "%f", ses.wait_seconds());
}

<* D275, D277: a pressed key makes an attempt; waiting without one stops counting as playtime after 30 s. *>
fn void playtime_stops_when_idle() @test
{
	Score s = timed_wait_piece(); // the first chord at second 1
	defer s.free();
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, WAIT, WAIT, 1, false);
	defer ses.free();
	ses.start(0, 0);
	double now = 0;
	run_until(&ses, &now, 100);
	assert(!ses.pressed && math::abs(ses.practice_seconds - 31) < 0.05, "1 s of music and 30 s of waiting: %f", ses.practice_seconds);
	ses.key_down(80, now); // wrong, but somebody is there again
	ses.key_up(80, now);
	assert(ses.pressed);
	run_until(&ses, &now, 110);
	assert(math::abs(ses.practice_seconds - 41) < 0.05, "%f", ses.practice_seconds);
	run_until(&ses, &now, 200);
	assert(math::abs(ses.practice_seconds - 61) < 0.05, "idle again: %f", ses.practice_seconds);
	ses.start(now, 0);
	assert(!ses.pressed && ses.practice_seconds == 0);

	// Music that moves always counts.
	Session listen;
	listen.init(&t, LISTEN, LISTEN, 0.1, false); // 80 seconds
	defer listen.free();
	listen.start(0, 0);
	double l = 0;
	run_until(&listen, &l, 60);
	assert(math::abs(listen.practice_seconds - 60) < 0.05);
}

<*
 A wrong note is shown on the staff of the player's nearest note: a right hand reading low notes keeps them on its
 staff, whatever the pitch, and the other hand's notes don't pull it away.
*>
fn void wrong_notes_stay_with_the_playing_hand() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 });
	note(&s, 0, 1, 59);        // right hand, below middle C
	note(&s, 1, 1, 57);
	note(&s, 0, 2, 40, LEFT);  // the left hand, closer to a low wrong press
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	HandMode[2] modes = { PLAY, WAIT };
	foreach (m : modes)
	{
		Session ses;
		ses.init(&t, m, LISTEN, 1, false);
		defer ses.free();
		ses.start(0, 0);
		ses.update(0.01);
		ses.key_down(45, 0.01);
		assert(ses.ghosts.len() == 1 && ses.ghosts[0].hand == RIGHT, "%s", m.key);
		int n = ses.ghosts[0].note;
		assert(n >= 0 && s.notes[n].hand == RIGHT && s.notes[n].staff == 1);
	}
	// Both hands playing: the nearest in pitch decides.
	Session both;
	both.init(&t, PLAY, PLAY, 1, false);
	defer both.free();
	both.start(0, 0);
	both.key_down(41, 0.01);
	both.key_down(60, 0.02);
	assert(both.ghosts[0].hand == LEFT && both.ghosts[1].hand == RIGHT);
}

<* The results cover exactly the run's bars (a run's end is the next bar's start). *>
fn void result_bars_of_a_segment() @test
{
	Score s = bars(3);
	defer s.free();
	for (int i = 0; i < 12; i++) note(&s, i, 1, 60 + i);
	finish(&s);
	Timeline t;
	t.build(&s, false);
	defer t.free();
	Session ses;
	ses.init(&t, PLAY, MUTED, 1, false);
	defer ses.free();
	ses.set_end(t.bars[2].sec); // bars 1-2
	ses.start(0, t.bars[0].sec);
	for (double now = 0; now < 6 && ses.state != FINISHED; now += 0.01) ses.update(now);
	RunResult r;
	defer r.free();
	r.from_session(&ses);
	assert(r.first_bar == 0 && r.bars.len() == 2, "bars %d", r.bars.len());
	assert(r.bars[0].misses == 4 && r.bars[1].misses == 4 && r.counts[Judgement.MISS.ordinal] == 8);
}


// ---------------------------------------------------------------------------------------------
// Calibration (milestone 3 step 4)

<* D72: the offset is the median error to the nearest beat; a stray tap doesn't move it; too few taps give nothing. *>
fn void calibration_median() @test
{
	assert(math::abs(play::beat_error(10.62, 10, 0.6) - 0.02) < 1e-9, "20 ms late for the second beat");
	assert(math::abs(play::beat_error(11.17, 10, 0.6) + 0.03) < 1e-9, "30 ms early for the third");
	double[20] errs;
	foreach (i, &e : errs) *e = 0.025 + (double)((int)i % 3 - 1) * 0.004; // 21-29 ms
	errs[7] = 0.29;                                           // a stray tap
	double median;
	double spread;
	assert(play::calibration_result(&errs, &median, &spread));
	assert(math::abs(median - 0.025) < 1e-9, "median %f", median);
	assert(spread <= 0.004 + 1e-9, "spread %f", spread);
	assert(!play::calibration_result(errs[:11], &median, &spread), "11 taps aren't enough");
}

<* D365: the parts played along sound on their own channels with their programs, also after a seek. *>
fn void backing_parts_play_along() @test
{
	Score s = bars(2);
	defer s.free();
	s.tempos.push({ 0, 1e6 }); // a quarter is a second
	note(&s, 0, 1, 60);
	finish(&s);
	s.backing.push({ 0, Q, 48, 90, 1 });
	s.backing.push({ 4 * Q, Q, 50, 90, 1 });
	s.backing.push({ 2 * Q, Q / 2, 36, 100, 9 });
	s.backing_events.push({ 0, 1, PROGRAM, 48, 0, 0 });
	s.backing_events.push({ 0, 9, PROGRAM, 0, 0, 1 });
	s.backing_events.push({ 4 * Q, 1, PROGRAM, 49, 0, 2 });
	s.backing_events.push({ 4 * Q, 1, BEND, 0, 80, 3 });
	Timeline t;
	t.build(&s, false);
	defer t.free();
	assert(t.back.len() == 3 && t.back_events.len() == 4);
	assert(math::abs(t.back[2].on - 4) < 1e-9 && math::abs(t.back[2].off - 5) < 1e-9, "bar 2 at 4 s");
	Session ses;
	ses.init(&t, MUTED, MUTED, 1, false);
	defer ses.free();
	ses.start(10);
	for (double now = 10; now < 19; now += 0.01) ses.update(now);
	bool strings = false;
	bool drum = false;
	bool second_program = false;
	bool bend = false;
	foreach (&o : ses.out)
	{
		if (o.kind == NOTE_ON && o.a == 48) strings = o.channel == play::BACKING_CHANNEL + 1 && math::abs(o.at - 10) < 1e-9;
		if (o.kind == NOTE_ON && o.a == 36) drum = o.channel == play::BACKING_CHANNEL + 9 && math::abs(o.at - 12) < 1e-9;
		if (o.kind == PROGRAM && o.a == 49) second_program = o.channel == play::BACKING_CHANNEL + 1 && math::abs(o.at - 14) < 1e-9;
		if (o.kind == BEND && o.b == 80) bend = math::abs(o.at - 14) < 1e-9;
		assert(!(o.kind == NOTE_ON && o.a == 60), "the hands are muted");
	}
	assert(strings && drum && second_program && bend);
	// Started in bar 2: the strings have their program there, the drums their kit, the bend as it is.
	ses.free();
	ses.init(&t, MUTED, MUTED, 1, false);
	ses.start(20, 4.5);
	int prog_strings = -1;
	int prog_drums = -1;
	bool kit = false;
	bool bent = false;
	foreach (&o : ses.out)
	{
		if (o.kind == PROGRAM && o.channel == play::BACKING_CHANNEL + 1) prog_strings = o.a;
		if (o.kind == PROGRAM && o.channel == play::BACKING_CHANNEL + 9) { prog_drums = o.a; kit = o.b == 1; }
		if (o.kind == BEND && o.channel == play::BACKING_CHANNEL + 1 && o.b == 80) bent = true;
	}
	assert(prog_strings == 49 && prog_drums == 0 && kit && bent, "%d %d", prog_strings, prog_drums);
}

<*
 A MusicXML file may have as few as 1 or 2 ticks a quarter: the sheet still glides between them (it used to jump from
 tick to tick, twice a beat).
*>
fn void coarse_ticks_glide() @test
{
	Score s;
	defer s.free();
	s.init(MUSICXML, 2);
	s.tempos.push({ 0, 60e6 / 60 });
	s.measures.push({ .tick = 0, .length = 8, .time = { 4, 4 }, .number = "1".copy(mem), .ending = "".copy(mem) });
	s.notes.push({ .tick = 0, .duration = 8, .perf_duration = 8, .midi = 60, .velocity = 70, .hand = RIGHT, .staff = 1, .voice = 1 });
	finish(&s);
	Timeline tl;
	tl.build(&s, false);
	defer tl.free();
	assert(tl.tick_at(0.6) == 1 && math::abs(tl.tick_pos_at(0.6) - 1.2) < 1e-9, "%f", tl.tick_pos_at(0.6));
	double last = tl.tick_pos_at(0);
	for (int frame = 1; frame < 120; frame++)
	{
		double pos = tl.tick_pos_at(frame / 60.0);
		assert(math::abs(pos - last - 2 / 60.0) < 1e-9, "the same way on every frame: frame %d moved %f", frame, pos - last);
		last = pos;
	}
}

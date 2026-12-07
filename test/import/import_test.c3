// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::import_test;
import mtrain::score, mtrain::importer, mtrain::library, mtrain::store, mtrain::store::paths;
import std::io, std::io::path, std::collections::list, std::compression::zip, std::math, std::os::env;

fn String fresh_dir(String name)
{
	String d = string::tformat("build/test-tmp/%s", name);
	if (file::is_dir(d)) (void)path::rmtree(path::tnew(d)!!);
	paths::ensure_dir(d)!!;
	return d;
}

<* MIDI chunk helper: "MTrk" + big-endian length + data. *>
fn void put_chunk(DString* out, String tag, char[] data)
{
	out.append(tag);
	char[4] len = { (char)(data.len >> 24), (char)(data.len >> 16), (char)(data.len >> 8), (char)data.len };
	out.append((String)&len);
	out.append((String)data);
}

fn char[] smf(int format, char[][] tracks)
{
	DString out;
	out.tinit();
	char[6] hdr = { 0, (char)format, 0, (char)tracks.len, 0x01, 0xE0 }; // ppq 480
	put_chunk(&out, "MThd", &hdr);
	foreach (t : tracks) put_chunk(&out, "MTrk", t);
	return (char[])out.str_view();
}

const char[*] FORMAT0_TRACK = {
	0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20,       // tempo 500000 (120 bpm)
	0x00, 0xFF, 0x58, 0x04, 0x03, 0x02, 0x18, 0x08, // 3/4
	0x00, 0xFF, 0x59, 0x02, 0xFD, 0x00,             // key: 3 flats
	0x00, 0x90, 0x3F, 0x64,                         // Eb4 on
	0x00, 0x43, 0x64,                               // G4 on (running status)
	0x00, 0xB0, 0x40, 0x7F,                         // pedal down
	0x83, 0x60, 0x80, 0x3F, 0x00,                   // +480: Eb4 off
	0x00, 0x90, 0x43, 0x00,                         // G4 off (velocity 0)
	0x00, 0xFF, 0x51, 0x03, 0x0F, 0x42, 0x40,       // tempo 1000000 (60 bpm) at tick 480
	0x83, 0x60, 0x90, 0x30, 0x50,                   // +480: C3 on (tick 960)
	0x83, 0x60, 0x80, 0x30, 0x00,                   // +480: C3 off (tick 1440)
	0x00, 0xB0, 0x40, 0x00,                         // pedal up
	0x00, 0xFF, 0x2F, 0x00,
};

fn void midi_format0_running_status_tempo_and_key() @test
{
	Score s;
	importer::import_midi(&s, smf(0, { &FORMAT0_TRACK }))!!;
	defer s.free();
	// The converter (D24) scales the file's 480 ticks per quarter so quintuplets and septuplets fit too.
	long q = s.ppq;
	assert(q % 480 == 0 && s.notes.len() == 3, "notes %d", s.notes.len());
	Note* eb = &s.notes[0];
	assert(eb.midi == 63 && eb.tick == 0 && eb.duration == q && eb.type == QUARTER);
	assert(eb.step == 2 && eb.alter == -1 && eb.octave == 4, "spelled Eb4 in a flat key");
	assert(s.notes[1].midi == 67 && s.notes[1].duration == q, "note-on velocity 0 ends the note");
	Note* c3 = &s.notes[2];
	assert(c3.midi == 48 && c3.tick == 2 * q && c3.duration == q);
	assert(eb.hand == RIGHT && c3.hand == LEFT, "position split");
	assert(math::abs(s.tick_to_seconds(2 * q) - 1.5) < 1e-9, "tempo map: 0.5 s + 1.0 s");
	assert(s.measures.len() == 1 && s.measures[0].length == 3 * q && s.measures[0].time.beats == 3);
	assert(s.pedals.len() == 2 && s.pedals[0].down && !s.pedals[1].down && s.pedals[1].tick == 3 * q);
	// Rests fill the bar showing the beats: two quarter rests after the right-hand chord, a half rest before
	// the left-hand note.
	int quarters = 0;
	int halves = 0;
	foreach (&r : s.rests)
	{
		if (r.staff == 1 && r.type == QUARTER) quarters++;
		if (r.staff == 2 && r.type == HALF && r.tick == 0) halves++;
	}
	assert(s.rests.len() == 3 && quarters == 2 && halves == 1, "rests %d", s.rests.len());
}

const char[*] CONTROLS_TRACK = {
	0x00, 0xB0, 0x07, 0x64,                         // volume 100
	0x00, 0xB0, 0x5B, 0x7F,                         // reverb 127
	0x00, 0xB0, 0x0A, 0x40,                         // pan centre
	0x00, 0xB0, 0x01, 0x20,                         // modulation: not played
	0x00, 0x90, 0x3C, 0x64,                         // C4 on
	0x83, 0x60, 0xB0, 0x07, 0x50,                   // +480: volume 80
	0x00, 0x80, 0x3C, 0x00,                         // C4 off
	0x00, 0xFF, 0x2F, 0x00,
};

<* D192: the file's volume, pan and reverb are kept for playing (other controllers are not). *>
fn void midi_keeps_volume_pan_and_reverb() @test
{
	Score s;
	importer::import_midi(&s, smf(0, { &CONTROLS_TRACK }))!!;
	defer s.free();
	assert(s.controls.len() == 4, "controls %d", s.controls.len());
	assert(s.controls[0].controller == 7 && s.controls[0].value == 100 && s.controls[1].controller == 91);
	assert(s.controls[3].controller == 7 && s.controls[3].value == 80 && s.controls[3].tick == s.ppq, "ticks scaled with the notes");
}

fn void midi_format1_hands_from_track_names() @test
{
	char[*] conductor = { 0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20, 0x00, 0xFF, 0x2F, 0x00 };
	// "Piano left" plays high notes, "Piano right" low ones: names win over pitch.
	char[*] left = { 0x00, 0xFF, 0x03, 0x0A, 'P', 'i', 'a', 'n', 'o', ' ', 'l', 'e', 'f', 't',
	                 0x00, 0x90, 0x54, 0x40, 0x83, 0x60, 0x80, 0x54, 0x00, 0x00, 0xFF, 0x2F, 0x00 };
	char[*] right = { 0x00, 0xFF, 0x03, 0x0B, 'P', 'i', 'a', 'n', 'o', ' ', 'r', 'i', 'g', 'h', 't',
	                  0x00, 0x90, 0x24, 0x40, 0x83, 0x60, 0x80, 0x24, 0x00, 0x00, 0xFF, 0x2F, 0x00 };
	Score s;
	importer::import_midi(&s, smf(1, { &conductor, &left, &right }))!!;
	defer s.free();
	assert(s.notes.len() == 2);
	foreach (&n : s.notes)
	{
		if (n.midi == 0x54) assert(n.hand == LEFT && n.staff == 2);
		if (n.midi == 0x24) assert(n.hand == RIGHT && n.staff == 1);
	}
}

fn void midi_rejects_garbage() @test
{
	Score s;
	assert(@catch(importer::import_midi(&s, "not a midi file at all")));
	char[*] smpte = { 'M', 'T', 'h', 'd', 0, 0, 0, 6, 0, 0, 0, 0, 0xE7, 0x28 };
	assert(@catch(importer::import_midi(&s, &smpte)));
}

fn void musicxml_features() @test
{
	Score s;
	importer::import_file(&s, "test/data/features.musicxml")!!;
	defer s.free();
	assert(s.title == "Importer Test" && s.composer == "Test Composer");
	assert(s.ppq == 6, "lcm of divisions 2 and 3, got %d", s.ppq);
	assert(s.notes.len() == 12, "notes %d", s.notes.len());
	assert(s.count_hand(LEFT) == 1 && s.count_hand(RIGHT) == 10, "played notes: the tied C3 counts once");
	assert(s.measures.len() == 4 && s.measures[0].length == 18 && s.measures[1].tick == 18);
	assert(s.measures[0].time.beats == 3 && s.measures[0].key.fifths == -3 && s.measures[0].key.minor);
	// Measure 1: E-flat/G chord with fingering and staccato, a grace note, a dotted trilled C.
	Note* eb = null;
	Note* grace = null;
	Note* trill = null;
	foreach (&n : s.notes)
	{
		if (n.tick == 0 && n.midi == 75) eb = n;
		if (n.grace) grace = n;
		if (n.ornaments & score::ORN_TRILL) trill = n;
	}
	assert(eb && eb.fingering == 3 && (eb.articulations & score::ART_STACCATO) && eb.alter == -1 && eb.velocity == 49);
	assert(grace && grace.midi == 74 && grace.duration == 0 && grace.tick == 6);
	assert(trill && trill.midi == 72 && trill.tick == 6 && trill.duration == 9 && trill.dots == 1 && trill.type == QUARTER);
	// Measure 2: triplet eighths (2 ticks each) at forte.
	int triplets = 0;
	foreach (&n : s.notes)
	{
		if (n.tuplet_actual == 3 && n.tuplet_normal == 2)
		{
			triplets++;
			assert(n.duration == 2 && n.velocity == 96);
		}
	}
	assert(triplets == 3);
	// Tempo 90 bpm, pedal down at the start and up at the end of measure 2.
	assert(math::abs(s.tempos[0].us_per_quarter - 60_000_000.0 / 90) < 1e-6);
	assert(s.pedals.len() == 2 && s.pedals[0].tick == 0 && s.pedals[1].tick == 36);
	// The tied C3 sounds as one note across the bar line.
	List{Note} sounding = s.sounding_notes(mem);
	defer sounding.free();
	assert(sounding.len() == 11);
	foreach (&n : sounding) if (n.midi == 48) assert(n.duration == 36, "tie merged: %d", n.duration);
	// |: m1 m2 [1. m3 :| [2. m4
	List{int} order = s.play_order(mem);
	defer order.free();
	int[*] expected = { 0, 1, 2, 0, 1, 3 };
	assert(order.len() == expected.len, "order length %d", order.len());
	foreach (i, v : expected) assert(order[i] == v, "order[%d] = %d", i, order[i]);
}

fn void mxl_container() @test
{
	String dir = fresh_dir("mxl");
	String path = string::tformat("%s/test.mxl", dir);
	ZipArchive z = zip::open(mem, path, "w")!!;
	z.write_file("META-INF/container.xml", "<?xml version=\"1.0\"?><container><rootfiles><rootfile full-path=\"inner/score.xml\"/></rootfiles></container>")!!;
	z.write_file("inner/score.xml", file::load_temp("test/data/features.musicxml")!!)!!;
	z.close()!!;
	Score s;
	importer::import_file(&s, path)!!;
	defer s.free();
	assert(s.title == "Importer Test" && s.notes.len() == 12);
}

fn void make_measures(Score* s, int n)
{
	s.init(MUSICXML, 4);
	for (int i = 0; i < n; i++)
	{
		s.measures.push({ .tick = i * 16L, .length = 16, .number = string::format(mem, "%d", i + 1), .ending = "".copy(mem) });
	}
}

fn void check_order(Score* s, int[] expected)
{
	List{int} order = s.play_order(mem);
	defer order.free();
	assert(order.len() == expected.len, "length %d vs %d", order.len(), expected.len);
	foreach (i, v : expected) assert(order[i] == v, "order[%d] = %d, expected %d", i, order[i], v);
}

fn void play_order_jumps() @test
{
	// A B :|x3 C
	Score a;
	make_measures(&a, 3);
	defer a.free();
	a.measures[1].repeat_backward = true;
	a.measures[1].repeat_times = 3;
	check_order(&a, { 0, 1, 0, 1, 0, 1, 2 });
	// D.C. al Fine: A B(Fine) C D(D.C.) -> A B C D A B
	Score b;
	make_measures(&b, 4);
	defer b.free();
	b.measures[1].fine = true;
	b.measures[3].da_capo = true;
	check_order(&b, { 0, 1, 2, 3, 0, 1 });
	// D.S. al Coda: A S:B C(To Coda) D(D.S.) Coda:E -> A B C D B C E
	Score c;
	make_measures(&c, 5);
	defer c.free();
	c.measures[1].segno = true;
	c.measures[2].to_coda = true;
	c.measures[3].dal_segno = true;
	c.measures[4].coda = true;
	check_order(&c, { 0, 1, 2, 3, 1, 2, 4 });
}

fn void library_import_and_dedupe() @test
{
	String dir = fresh_dir("library");
	String midi_path = string::tformat("%s/test piece.mid", dir);
	File f = file::open(midi_path, "wb")!!;
	f.write(smf(0, { &FORMAT0_TRACK }))!!;
	f.close()!!;
	Library lib;
	lib.init(dir)!!;
	defer lib.free();
	assert(lib.entries.len() == 0);
	String hash = lib.add_file(midi_path)!!;
	defer free(hash);
	assert(hash.len == 64);
	assert(lib.entries.len() == 1);
	library::Entry* e = lib.find(hash);
	assert(e && e.title == "test piece.mid" && e.notes == 3 && e.format == "midi" && e.right_notes == 2);
	assert(file::is_file(e.file), "source copied into the library");
	String again = lib.add_file(midi_path)!!;
	defer free(again);
	assert(again == hash && lib.entries.len() == 1, "same content is not imported twice");
	String bad = string::tformat("%s/bad.mid", dir);
	File g = file::open(bad, "wb")!!;
	g.write("garbage")!!;
	g.close()!!;
	assert(@catch(lib.add_file(bad)) && lib.entries.len() == 1, "invalid files are not added");
	Library reopened;
	reopened.init(dir)!!;
	defer reopened.free();
	assert(reopened.entries.len() == 1 && reopened.entries[0].hash == hash, "piece.ini read back");
	Score s;
	reopened.load_score(&reopened.entries[0], &s)!!;
	defer s.free();
	assert(s.notes.len() == 3);
}

fn void real_liszt_midi_if_present() @test
{
	String p = string::tformat("%s/midi/liz_rhap02.mid", env::tget_var("HOME") ?? "");
	if (!file::is_file(p)) return; // optional: the owner's test file
	Score s;
	importer::import_file(&s, p)!!;
	defer s.free();
	assert(s.notes.len() > 6000 && s.count_hand(LEFT) > 2000 && s.count_hand(RIGHT) > 3000);
	assert(math::abs(s.duration_seconds() - 526.4) < 1.0, "duration %f", s.duration_seconds());
}

<* The rest of D33 (M2 step 3): grace notes, ornaments, slurs, lines, directions, pedal styles, cross-staff hands. *>
fn void musicxml_notation() @test
{
	Score s;
	importer::import_file(&s, "test/data/engrave/notation.musicxml")!!;
	defer s.free();
	assert(s.ppq == 4);
	Note* grace_d = null;
	int graces = 0;
	foreach (&n : s.notes)
	{
		if (!n.grace) continue;
		graces++;
		if (n.midi == 74) grace_d = n;
	}
	assert(graces == 3 && grace_d && grace_d.grace_slash && grace_d.tick == 0 && grace_d.grace_order == 1);
	// The two beamed grace notes of measure 2 keep their order (A before B) although sorted by onset.
	sz a6 = 0;
	sz b6 = 0;
	foreach (i, &n : s.notes)
	{
		if (n.grace && n.midi == 93) a6 = i;
		if (n.grace && n.midi == 95) b6 = i;
	}
	assert(a6 < b6 && s.notes[a6].grace_order == 1 && s.notes[b6].grace_order == 2 && !s.notes[a6].grace_slash);
	// Slurs follow their notes through sorting.
	assert(s.slurs.len() == 2);
	foreach (&sl : s.slurs)
	{
		Note* a = &s.notes[sl.from];
		Note* b = &s.notes[sl.to];
		if (a.staff == 1) assert(a.midi == 72 && b.midi == 79 && sl.placement == 0, "C5 to G5");
		if (a.staff == 2) assert(a.midi == 43 && b.midi == 50 && sl.placement == 2, "G2 to D3, below");
	}
	// Lines: hairpins, the ottava and the trill's wavy line.
	int found = 0;
	foreach (&sp : s.spans)
	{
		switch (sp.kind)
		{
			case CRESCENDO: assert(sp.tick == 16 && sp.end == 24 && sp.staff == 1 && sp.placement == 2); found |= 1;
			case DIMINUENDO: assert(sp.tick == 48 && sp.end == 64); found |= 2;
			case OTTAVA: assert(sp.tick == 16 && sp.end == 24 && sp.shift == 1 && sp.staff == 1); found |= 4;
			case TRILL_LINE: assert(sp.tick == 8 && sp.end == 12); found |= 8;
		}
	}
	assert(found == 15, "spans %d", found);
	// Directions.
	int dirs = 0;
	foreach (&d : s.directions)
	{
		if (d.kind == WORDS && d.text == "Allegro") { assert(d.tempo && (d.style & score::WORDS_BOLD) && d.placement == 1); dirs |= 1; }
		if (d.kind == METRONOME) { assert(d.per_minute == 120 && d.beat_unit == QUARTER && d.tick == 0); dirs |= 2; }
		if (d.kind == WORDS && d.text == "dolce") { assert((d.style & score::WORDS_ITALIC) && d.placement == 2 && d.tick == 32); dirs |= 4; }
		if (d.kind == DYNAMIC && d.text == "sfz") { assert(d.tick == 40 && d.measure == 2); dirs |= 8; }
	}
	assert(dirs == 15, "directions %d", dirs);
	// Pedal: a bracket line with a change (measures 1-2), then Ped./✱ signs (measures 3-4); the release at the end
	// of measure 2 stays in measure 2.
	assert(s.pedal_marks.len() == 5);
	PedalMark* pm = s.pedal_marks.array_view().ptr;
	assert(pm[0].kind == START && pm[0].tick == 0 && pm[0].line && !pm[0].sign && pm[0].staff == 2);
	assert(pm[1].kind == CHANGE && pm[1].tick == 8);
	assert(pm[2].kind == STOP && pm[2].tick == 32 && pm[2].measure == 1);
	assert(pm[3].kind == START && pm[3].tick == 32 && pm[3].sign && !pm[3].line);
	assert(pm[4].kind == STOP && pm[4].tick == 56);
	assert(s.pedals.len() == 6, "sound: down, up+down at the change, up, down, up");
	// Ornaments, arpeggios, tremolos, fermatas.
	foreach (&n : s.notes)
	{
		if (n.tick == 8 && n.midi == 78) assert((n.ornaments & score::ORN_TRILL) && n.orn_acc_above == SHARP);
		if (n.tick == 20 && n.midi == 98) assert(n.ornaments & score::ORN_TURN);
		if (n.tick == 24) assert(n.ornaments & score::ORN_INVERTED_MORDENT);
		if (n.tick == 28) assert((n.ornaments & score::ORN_MORDENT) && (n.articulations & score::ART_STACCATISSIMO));
		if (n.tick == 32) assert((n.ornaments & (score::ORN_ARPEGGIO | score::ORN_ARPEGGIO_UP)) == (score::ORN_ARPEGGIO | score::ORN_ARPEGGIO_UP) && n.arpeggio_number == 1);
		if (n.tick == 40 && n.midi == 72) assert(n.tremolo == 2 && n.tremolo_type == 1);
		if (n.tick == 44 && n.midi == 76) assert(n.tremolo == 2 && n.tremolo_type == 2);
		if (n.tick == 36 && n.midi == 48) assert(n.tremolo == 3 && (n.ornaments & score::ORN_TREMOLO));
		if (n.tick == 56 && n.staff == 1) assert(n.articulations & score::ART_FERMATA);
	}
	bool rest_fermata = false;
	foreach (&r : s.rests) if (r.tick == 56 && r.staff == 2) rest_fermata = r.fermata;
	assert(rest_fermata);
	// D165: the right hand's eighths drawn on the lower staff stay right hand.
	foreach (&n : s.notes)
	{
		if (n.tick >= 48 && n.tick < 56 && n.staff == 2 && n.voice == 1) assert(n.hand == RIGHT, "cross-staff note %d", n.midi);
		if (n.tick == 48 && n.voice == 5) assert(n.hand == LEFT);
	}
	// D164: p, an accent, a crescendo to mf, staccato and staccatissimo lengths.
	foreach (&n : s.notes)
	{
		if (n.tick == 0 && n.midi == 72) assert(n.velocity == 49 && n.perf_duration == 2, "staccato C5: v %d len %d", n.velocity, n.perf_duration);
		if (n.tick == 12 && n.midi == 79) assert(n.velocity == 49 + 16, "accent");
		if (n.tick == 20 && n.midi == 98) assert(n.velocity == 65, "half way up the crescendo: %d", n.velocity);
		if (n.tick == 24 && n.midi == 76) assert(n.velocity == 80, "mf");
		if (n.tick == 28 && n.midi == 78) assert(n.perf_duration == 1, "staccatissimo");
	}
}

<* A file lists one voice after the other: a slur or hairpin can stop (first voice) before it starts (second). *>
fn void musicxml_stops_before_starts() @test
{
	String text = `<?xml version="1.0"?><score-partwise><part-list><score-part id="P1"/></part-list><part id="P1">
<measure number="1"><attributes><divisions>1</divisions><time><beats>2</beats><beat-type>4</beat-type></time></attributes>
<note><pitch><step>C</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
<note><pitch><step>D</step><octave>5</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type><notations><slur type="stop" number="1"/></notations></note>
<direction><direction-type><wedge type="stop" number="1"/></direction-type></direction>
<backup><duration>2</duration></backup>
<direction><direction-type><wedge type="crescendo" number="1"/></direction-type></direction>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type><notations><slur type="start" number="1"/></notations></note>
<note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><voice>2</voice><type>quarter</type></note>
</measure></part></score-partwise>`;
	Score s;
	importer::import_musicxml(&s, text)!!;
	defer s.free();
	assert(s.slurs.len() == 1 && s.notes[s.slurs[0].from].midi == 64 && s.notes[s.slurs[0].to].midi == 74, "E4 to D5");
	assert(s.spans.len() == 1 && s.spans[0].kind == CRESCENDO && s.spans[0].tick == 0 && s.spans[0].end == 2);
}

<* D175/D177: last played is kept in piece.ini; removing deletes the piece's folder but not the original file. *>
fn void library_last_played_and_remove() @test
{
	String dir = fresh_dir("library-remove");
	String midi_path = string::tformat("%s/keep me.mid", dir);
	File f = file::open(midi_path, "wb")!!;
	f.write(smf(0, { &FORMAT0_TRACK }))!!;
	f.close()!!;
	Library lib;
	lib.init(dir)!!;
	defer lib.free();
	String profile = string::tformat("%s/profiles/1", dir);
	lib.set_profile(profile);
	String hash = lib.add_file(midi_path)!!;
	defer free(hash);
	assert(lib.find(hash).last_played == 0, "never played");
	lib.touch_played(hash);
	Library again;
	again.init(dir)!!;
	defer again.free();
	assert(again.find(hash).last_played == 0, "D311: no profile, not played");
	again.set_profile(profile);
	assert(again.find(hash) && again.find(hash).last_played > 0, "last played read back");
	String piece_dir = lib.find(hash).dir.tcopy();
	lib.remove(hash)!!;
	assert(lib.entries.len() == 0 && !lib.find(hash), "gone from the library");
	assert(!file::is_dir(piece_dir), "its folder is deleted");
	assert(file::is_file(midi_path), "the original file stays");
	assert(!file::is_file(string::tformat("%s/pieces/%s.ini", profile, hash)), "D311: the profile's data for it too");
}

<* Older MIDI files write text in Windows-1252: titles come out as UTF-8 ("Fantasie über"); UTF-8 stays as it is. *>
fn void midi_text_in_windows_1252() @test
{
	assert(score::is_utf8("Fantasie über") && !score::is_utf8((String)(char[]){ 'F', 0xFC, 'r' }));
	assert(!score::is_utf8((String)(char[]){ 0xC3 }) && !score::is_utf8((String)(char[]){ 0xED, 0xA0, 0x80 }), "cut off, surrogate");
	assert(score::text_to_utf8((char[]){ 'F', 0xFC, 'r' }, tmem) == "Für");
	assert(score::text_to_utf8((char[]){ 0x93, 'a', 0x94, ' ', 0x80 }, tmem) == "“a” €", "Windows-1252 quotes and euro");
	assert(score::text_to_utf8("Für", tmem) == "Für", "UTF-8 untouched");
	// A format 0 file named in Windows-1252.
	char[*] track = { 0x00, 0xFF, 0x03, 0x0D, 'F', 'a', 'n', 't', 'a', 's', 'i', 'e', ' ', 0xFC, 'b', 'e', 'r',
	                  0x00, 0x90, 0x3C, 0x40, 0x83, 0x60, 0x80, 0x3C, 0x00, 0x00, 0xFF, 0x2F, 0x00 };
	Score s;
	importer::import_midi(&s, smf(0, { &track }))!!;
	defer s.free();
	assert(s.title == "Fantasie über", "title %s", s.title);
}

<* A track of meta events (type, text) then one note and the end. *>
fn char[] meta_track(char[] types, String[] texts, bool note = true)
{
	DString d;
	d.tinit();
	foreach (i, t : types)
	{
		d.append_char(0x00);
		d.append_char(0xFF);
		d.append_char(t);
		d.append_char((char)texts[i].len);
		d.append(texts[i]);
	}
	if (note) d.append((String)(char[]){ 0x00, 0x90, 0x3C, 0x40, 0x83, 0x60, 0x80, 0x3C, 0x00 });
	d.append((String)(char[]){ 0x00, 0xFF, 0x2F, 0x00 });
	return (char[])d.str_view();
}

const char[*] PIANO_TRACK = { 0x00, 0x90, 0x3C, 0x40, 0x83, 0x60, 0x80, 0x3C, 0x00, 0x00, 0xFF, 0x2F, 0x00 };

<* D287: composer spellings to one name; unknown names stay as written. *>
fn void composer_names() @test
{
	assert(score::canonical_composer("Frediric Chopin") == "Frédéric Chopin");
	assert(score::canonical_composer("Schubert") == "Franz Schubert");
	assert(score::canonical_composer("Frans Liszt") == "Franz Liszt");
	assert(score::canonical_composer("Mendelslsohn") == "Felix Mendelssohn");
	assert(score::canonical_composer("Friedrich Buergmueller") == "Friedrich Burgmüller");
	assert(score::canonical_composer("Friedrich Burgmüller") == "Friedrich Burgmüller", "accents fold");
	assert(score::canonical_composer("Peter Tschaikowsky") == "Pyotr Ilyich Tchaikovsky");
	assert(score::canonical_composer(" Robert Leonard ") == "Robert Leonard", "unknown kept");
	assert(score::canonical_composer("") == "");
}

<* D288: piano-midi.de's meta events give the work and movement as the title, the first text as the composer. *>
fn void midi_title_and_composer() @test
{
	// Format 1, a conductor track: two names, copyright, composer text, a tempo text.
	char[] conductor = meta_track({ 3, 3, 2, 1, 1 }, { "Sonate KV 330", "1. Satz", "Copyright 1997 by Bernd Krueger",
	                                                  "Mozart", "Allegro moderato" }, false);
	Score s;
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.title == "Sonate KV 330 – 1. Satz" && s.composer == "Wolfgang Amadeus Mozart", "%s / %s", s.title, s.composer);
	s.free();
	// The first text is the sequencer (in the copyright line): the composer comes from "Name: " in the title.
	conductor = meta_track({ 3, 2, 1 }, { "Mendelssohn: Lieder ohne Worte Opus 30 Nr. 2", "Copyright 2014 by Bernd Krueger",
	                                     "Bernd Krueger" }, false);
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.title == "Lieder ohne Worte Opus 30 Nr. 2" && s.composer == "Felix Mendelssohn", "%s / %s", s.title, s.composer);
	s.free();
	// A tempo marking is no composer; a known surname in front of the title goes; spaces collapse.
	conductor = meta_track({ 3, 3 }, { ": Sonate in C - 3. Satz", "Scherzo" }, false);
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.title == "Sonate in C - 3. Satz – Scherzo", "punctuation in front: %s", s.title);
	s.free();
	conductor = meta_track({ 3, 1 }, { "Chopin Prelude  No. 6", "Assai lento" }, false);
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.composer == "" && s.title == "Chopin Prelude No. 6", "%s / %s", s.title, s.composer);
	s.free();
	conductor = meta_track({ 3, 1 }, { "Chopin Prelude No. 6", "Frederic Chopin" }, false);
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.composer == "Frédéric Chopin" && s.title == "Prelude No. 6", "%s / %s", s.title, s.composer);
	s.free();
	// An unknown "Name: " is not taken for a composer.
	conductor = meta_track({ 3 }, { "Kinderszenen: Träumerei" }, false);
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.composer == "" && s.title == "Kinderszenen: Träumerei", "%s / %s", s.title, s.composer);
	s.free();
	// A hand's track name after the title is not part of it; a track with notes gives no title (format 1).
	conductor = meta_track({ 3, 3 }, { "Nocturne", "Piano right" }, false);
	importer::import_midi(&s, smf(1, { conductor, &PIANO_TRACK }))!!;
	assert(s.title == "Nocturne", "%s", s.title);
	s.free();
	importer::import_midi(&s, smf(1, { meta_track({ 3 }, { "Piano right" }), &PIANO_TRACK }))!!;
	assert(s.title == "", "%s", s.title);
	s.free();
}

<* D287, D288, D290: favourites and edits are kept; pieces imported before the metadata reading are read again. *>
fn void library_favorites_edits_and_meta_refresh() @test
{
	String dir = fresh_dir("library-meta");
	String midi_path = string::tformat("%s/mz.mid", dir);
	File f = file::open(midi_path, "wb")!!;
	f.write(smf(1, { meta_track({ 3, 3, 1 }, { "Sonate KV 330", "1. Satz", "Mozart" }, false), &PIANO_TRACK }))!!;
	f.close()!!;
	Library lib;
	lib.init(dir)!!;
	defer lib.free();
	String profile = string::tformat("%s/profiles/1", dir);
	lib.set_profile(profile);
	String hash = lib.add_file(midi_path)!!;
	defer free(hash);
	library::Entry* e = lib.find(hash);
	assert(e.title == "Sonate KV 330 – 1. Satz" && e.composer == "Wolfgang Amadeus Mozart" && !e.favorite);
	lib.set_favorite(hash, true);
	// An old import: the title as it used to be read, no composer, no meta version.
	String ini = string::tformat("%s/songs/%s/piece.ini", dir, hash);
	IniDoc doc;
	doc.load(ini)!!;
	doc.set("piece", "title", "1. Satz");
	doc.set("piece", "composer", "");
	doc.set("piece", "meta", "0");
	doc.save(ini)!!;
	doc.free();
	Library again;
	again.init(dir)!!;
	defer again.free();
	again.set_profile(profile);
	e = again.find(hash);
	assert(e.title == "Sonate KV 330 – 1. Satz" && e.composer == "Wolfgang Amadeus Mozart", "read again: %s", e.title);
	assert(e.favorite, "favourite kept");
	again.set_meta(hash, "  KV 330 first movement ", "W. A. Mozart");
	// Edited: never read again from the file.
	doc.load(ini)!!;
	doc.set("piece", "meta", "0");
	doc.save(ini)!!;
	doc.free();
	Library third;
	third.init(dir)!!;
	defer third.free();
	e = third.find(hash);
	assert(e.edited && e.title == "KV 330 first movement" && e.composer == "W. A. Mozart", "%s / %s", e.title, e.composer);
}

// D365: parts. A track: a name, a program change on its channel, notes (tick 0 then every quarter), end.
fn char[] part_track(String name, char channel, int program, char[] keys, char volume = 0)
{
	DString out;
	out.tinit();
	out.append_char(0x00);
	out.append_char(0xFF);
	out.append_char(0x03);
	out.append_char((char)name.len);
	out.append(name);
	if (program >= 0)
	{
		out.append_char(0x00);
		out.append_char(0xC0 | channel);
		out.append_char((char)program);
	}
	if (volume)
	{
		out.append_char(0x00);
		out.append_char(0xB0 | channel);
		out.append_char(7);
		out.append_char(volume);
	}
	foreach (k : keys)
	{
		out.append_char(0x00); // at once after the last one
		out.append_char(0x90 | channel);
		out.append_char(k);
		out.append_char(0x50);
		out.append_char(0x83); // +480
		out.append_char(0x60);
		out.append_char(0x80 | channel);
		out.append_char(k);
		out.append_char(0x00);
	}
	out.append_char(0x00);
	out.append_char(0xFF);
	out.append_char(0x2F);
	out.append_char(0x00);
	return (char[])out.str_view();
}

const char[*] TEMPO_TRACK = { 0x00, 0xFF, 0x51, 0x03, 0x07, 0xA1, 0x20, 0x00, 0xFF, 0x2F, 0x00 };

fn void midi_parts_piano_played_rest_along() @test
{
	char[] piano = part_track("Spur 1", 0, 0, { 60, 62, 64, 65 });
	char[] strings = part_track("Strings", 1, 48, { 48, 50 }, 90);
	char[] drums = part_track("Drums", 9, -1, { 36, 38, 36 });
	Score s;
	importer::import_midi(&s, smf(1, { &TEMPO_TRACK, piano, strings, drums }))!!;
	defer s.free();
	assert(s.parts.len() == 3, "parts %d", s.parts.len());
	assert(s.parts[0].mode == PLAY && s.parts[0].program == 0 && s.parts[0].notes == 4 && s.parts[0].name == "Spur 1");
	assert(s.parts[1].mode == LISTEN && s.parts[1].program == 48 && s.parts[1].lo == 48 && s.parts[1].hi == 50);
	assert(s.parts[2].mode == LISTEN && s.parts[2].drums());
	assert(s.played_count() == 4, "only the piano on the sheet: %d", s.played_count());
	assert(s.backing.len() == 5, "strings and drums played along: %d", s.backing.len());
	foreach (i, &b : s.backing) if (i) assert(b.tick >= s.backing[i - 1].tick, "sorted");
	// They keep time with the sheet (the converter scales the file's ticks): the strings' second note is a quarter in.
	bool second = false;
	foreach (&b : s.backing) if (b.midi == 50) second = b.tick == s.ppq && b.duration == s.ppq;
	assert(second, "ppq %d", s.ppq);
	// The strings' volume is theirs, not the piano's; each channel played along has its program.
	assert(s.controls.len() == 0, "controls %d", s.controls.len());
	int programs = 0;
	bool volume = false;
	foreach (&e : s.backing_events)
	{
		if (e.kind == PROGRAM) programs++;
		if (e.kind == PROGRAM && e.channel == 1) assert(e.a == 48 && e.tick == 0);
		if (e.kind == CONTROL && e.channel == 1 && e.a == 7) volume = e.b == 90;
	}
	assert(programs == 2 && volume, "programs %d", programs);
	assert(s.parts_setup(tmem) == "play,listen,listen", "%s", s.parts_setup(tmem));
	// The setup read back: the strings played, the piano along, the drums left out.
	Score t;
	importer::import_midi(&t, smf(1, { &TEMPO_TRACK, piano, strings, drums }), importer::parse_part_modes("listen, play,muted"))!!;
	defer t.free();
	assert(t.parts[1].mode == PLAY && t.played_count() == 2 && t.backing.len() == 4, "%d %d", t.played_count(), t.backing.len());
	foreach (&n : t.notes) assert(n.midi == 48 || n.midi == 50);
	// One that doesn't fit (too short, drums played, nothing played): the defaults.
	foreach (bad : (String[*]){ "listen,play", "listen,listen,play", "listen,listen,listen", "" })
	{
		Score u;
		importer::import_midi(&u, smf(1, { &TEMPO_TRACK, piano, strings, drums }), importer::parse_part_modes(bad))!!;
		assert(u.parts_setup(tmem) == "play,listen,listen", "%s: %s", bad, u.parts_setup(tmem));
		u.free();
	}
}

fn void midi_parts_without_a_piano_and_copies() @test
{
	char[] bass = part_track("Bass", 0, 33, { 36, 38, 40, 41, 43 });
	char[] lead = part_track("Lead", 1, 81, { 72, 74, 76 });
	char[] lead_copy = part_track("Lead again", 1, -1, { 72, 74, 76 });
	char[] drums = part_track("Drums", 9, -1, { 36, 38, 36, 38, 36, 38 });
	Score s;
	importer::import_midi(&s, smf(1, { &TEMPO_TRACK, bass, lead, lead_copy, drums }))!!;
	defer s.free();
	assert(s.parts.len() == 3, "the copy of the lead is left out: %d", s.parts.len());
	assert(s.parts[0].mode == LISTEN && s.parts[1].mode == PLAY && s.parts[2].mode == LISTEN,
	       "the busiest part that is no bass or drums: %s", s.parts_setup(tmem));
	assert(!importer::part_playable(s.parts.array_view(), 2) && importer::part_playable(s.parts.array_view(), 0));
	// A piano file of one part: no parts to choose, nothing played along.
	Score p;
	importer::import_midi(&p, smf(1, { &TEMPO_TRACK, part_track("Piano", 0, -1, { 60, 64 }) }))!!;
	defer p.free();
	assert(p.parts.len() == 1 && p.parts[0].mode == PLAY && p.backing.len() == 0 && p.parts_setup(tmem) == "");
	assert(!p.has_instruments() && s.has_instruments());
	// A piano piece on several tracks: all played, nothing to choose.
	Score q;
	importer::import_midi(&q, smf(1, { &TEMPO_TRACK, part_track("RH", 0, 0, { 72, 76 }), part_track("LH", 1, 1, { 48 }) }))!!;
	defer q.free();
	assert(q.parts.len() == 2 && q.played_count() == 3 && !q.has_instruments());
}

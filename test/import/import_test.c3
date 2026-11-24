// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::import_test;
import mtrain::score, mtrain::importer, mtrain::library, mtrain::store::paths;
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

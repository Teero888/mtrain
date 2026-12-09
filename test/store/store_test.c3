// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::store_test;
import mtrain::store, mtrain::store::paths, mtrain::stats, mtrain::i18n, mtrain::gfx, mtrain::score;
import std::io, std::os::env, std::io::path;

<* A fresh empty directory under build/ for one test. *>
fn String temp_dir(String name)
{
	String d = string::tformat("build/test-tmp/%s", name);
	if (file::is_dir(d)) (void)path::rmtree(path::tnew(d)!!);
	paths::ensure_dir(d)!!;
	return d;
}

fn void ini_parse_and_write() @test
{
	IniDoc doc;
	doc.parse("# comment\nglobal = 1\n[display]\nui_scale = 1.5\n  fps_cap=auto  \n; another\n[audio]\nname = \"spaced value \"\nbad line\nui_sounds = off\n");
	defer doc.free();
	assert(doc.get("", "global")!! == "1");
	assert(doc.get("display", "ui_scale")!! == "1.5");
	assert(doc.get("display", "fps_cap")!! == "auto");
	assert(doc.get("audio", "name")!! == "spaced value ");
	assert(!doc.get_bool("audio", "ui_sounds")!!);
	assert(doc.get_float("display", "ui_scale")!! == 1.5);
	assert(@catch(doc.get("display", "missing")));
	assert(@catch(doc.get_int("display", "fps_cap")), "auto is not a number");
	doc.set("display", "ui_scale", "2");
	doc.set("new", "key", "v");
	doc.set_comment("new", "hello");
	String out = doc.to_string(tmem);
	assert(out.contains("[display]\nui_scale = 2\nfps_cap = auto\n"), "order kept: %s", out);
	assert(out.contains("# hello\n[new]\nkey = v\n"));
	IniDoc again;
	again.parse(out);
	defer again.free();
	assert(again.get("new", "key")!! == "v" && again.get("display", "ui_scale")!! == "2");
}

fn void settings_roundtrip_and_fallbacks() @test
{
	String dir = temp_dir("settings");
	Settings s;
	s.load(dir); // no file yet: defaults
	defer s.free_strings();
	assert(s.fps_cap == -1 && !s.vsync && s.ui_sounds && s.auto_save_pb, "D30/D57/D56 defaults");
	assert(!s.show_fps, "D109: FPS display off by default");
	assert(s.ramp_min == 40 && s.ramp_max == 100, "D53 defaults");
	assert(s.difficulty == 5);
	s.ui_scale = 1.25f;
	s.fps_cap = 0;
	s.show_fps = true;
	s.window_mode = BORDERLESS;
	s.colors.accent = gfx::rgba(1, 2, 3);
	s.colors.highlight = gfx::rgba(4, 5, 6, 7); // D187: one of the colours added later
	s.set_source_disabled("Launchkey MK4 49:Launchkey MK4 49 DAW In", true);
	s.set_source_disabled("Racing Pedal:Sustain", true);
	s.set_source_disabled("Launchkey MK4 49:Launchkey MK4 49 DAW In", false);
	s.save(dir)!!;
	Settings t;
	t.load(dir);
	defer t.free_strings();
	assert(t.ui_scale == 1.25f && t.fps_cap == 0 && t.window_mode == BORDERLESS && t.show_fps);
	assert(t.colors.accent.r == 1 && t.colors.accent.g == 2 && t.colors.accent.b == 3);
	assert(t.colors.highlight.b == 6 && t.colors.highlight.a == 7);
	assert(t.colors.paper.r == 248, "colours missing from the file keep their defaults");
	assert(t.source_disabled("Racing Pedal:Sustain"));
	assert(!t.source_disabled("Launchkey MK4 49:Launchkey MK4 49 DAW In"));
	// Hand-edited garbage falls back to defaults instead of failing.
	File f = file::open(store::settings_path(tmem, dir), "wb")!!;
	f.write("[display]\nui_scale = banana\nfps_cap = 99999\nwindow_mode = huge\n[gameplay]\nramp_min = 90\nramp_max = 50\n[theme]\naccent = #zz\n")!!;
	f.close()!!;
	Settings u;
	u.load(dir);
	defer u.free_strings();
	assert(u.ui_scale == 1 && u.window_mode == WINDOWED);
	assert(u.fps_cap == 2000, "clamped");
	assert(u.ramp_min == 90 && u.ramp_max == 90, "max never below min");
	assert(u.colors.accent.pack() == store::default_colors().accent.pack(), "bad colour keeps default");
	// D390: a saved colour still at its old default takes the new (osu!) one; a picked one stays.
	f = file::open(store::settings_path(tmem, dir), "wb")!!;
	f.write("[theme]\njudge_perfect = #338cedff\njudge_meh = #9887ef\nbad = #ff5a5aff\njudge_good = #010203ff\n")!!;
	f.close()!!;
	Settings m;
	m.load(dir);
	defer m.free_strings();
	ThemeColors d = store::default_colors();
	assert(m.colors.judge_perfect.pack() == d.judge_perfect.pack() && d.judge_perfect.pack() == gfx::rgba(153, 238, 255).pack());
	assert(m.colors.judge_meh.pack() == d.judge_meh.pack(), "#rrggbb without alpha counts too");
	assert(m.colors.bad.pack() == gfx::rgba(237, 17, 33).pack());
	assert(m.colors.judge_good.pack() == gfx::rgba(1, 2, 3).pack(), "a colour the user picked stays");
}

fn void csv_quoting_and_partial_lines() @test
{
	String[4] fields = { "plain", "with, comma", "say \"hi\"", "multi\nline" };
	String line = store::csv_line(tmem, &fields);
	assert(line == "plain,\"with, comma\",\"say \"\"hi\"\"\",\"multi\nline\"\n", "got %s", line);
	String text = string::tformat("a,b\n%sunterminated,record", line);
	String[][] rows = store::csv_parse_temp(text);
	assert(rows.len == 2, "the cut-off last record is dropped");
	assert(rows[0][0] == "a" && rows[0][1] == "b");
	assert(rows[1].len == 4);
	foreach (i, f : fields) assert(rows[1][i] == f, "field %d: %s", i, rows[1][i]);
	String[][] empty_fields = store::csv_parse_temp("x,,z\n,\n");
	assert(empty_fields[0][1] == "" && empty_fields[1].len == 2);
}

fn void run_history_roundtrip() @test
{
	String dir = temp_dir("history");
	RunRecord r = {
		.time = 1764000000, .piece = "abc123", .from_bar = 8, .to_bar = 23, .kind = "play", .hands = "right",
		.tempo_percent = 72.5f, .accuracy = 96.125f, .grade = "S", .max_combo = 311,
		.perfect = 280, .great = 25, .good = 6, .meh = 4, .miss = 3, .wrong = 2, .mean_err_ms = -12.5f, .duration_s = 61.5f,
	};
	stats::append_run(dir, &r)!!;
	r.grade = "A";
	r.time++;
	stats::append_run(dir, &r)!!;
	RunRecord[] runs = stats::load_runs_temp(dir);
	assert(runs.len == 2);
	assert(runs[0].from_bar == 8 && runs[0].to_bar == 23 && runs[0].kind == "play" && runs[0].hands == "right");
	assert(runs[0].grade == "S" && runs[1].grade == "A" && runs[0].meh == 4 && runs[0].mean_err_ms == -12.5f);
	assert(runs[0].accuracy == 96.125f && runs[0].perfect == 280 && runs[0].wrong == 2);
	// Exactly one header line.
	String text = (String)file::load_temp(paths::join(tmem, dir, "runs.csv"))!!;
	assert(text.starts_with("time,piece,") && text.count("time,piece,") == 1);
	// In memory: personal bests per key (D258), a piece's runs newest first.
	History h;
	h.load(dir);
	defer h.free();
	RunRecord faster = r;
	faster.tempo_percent = 80;
	faster.accuracy = 99;
	faster.time += 10;
	h.add(dir, &faster)!!;
	assert(h.runs.len() == 3);
	RunRecord* best = h.best(&r);
	assert(best && best.accuracy == 96.125f, "the 80 % run is another best");
	assert(h.best(&faster).accuracy == 99);
	RunRecord*[] mine = h.of_piece("abc123");
	assert(mine.len == 3 && mine[0].tempo_percent == 80, "newest first");
	RunRecord waited = r;
	waited.kind = "wait";
	RunRecord other = waited;
	other.tempo_percent = 100.3f;
	assert(waited.same_key(&other), "D266: Wait bests ignore the stored tempo");
	assert(!waited.same_key(&r), "Play and Wait apart");
	PracticeSession p = { .start = 1764000000, .duration_s = 300, .piece = "abc123", .mode = "wait" };
	stats::append_practice(dir, &p)!!;
	PracticeSession[] ps = stats::load_practice_temp(dir);
	assert(ps.len == 1 && ps[0].duration_s == 300 && ps[0].mode == "wait");
}

fn void xdg_dirs_follow_environment() @test @feat(!WIN32)
{
	String base = temp_dir("xdg");
	String abs = string::tformat("%s/%s", path::tcwd()!!, base);
	env::set_var("XDG_CONFIG_HOME", abs);
	String cfg = paths::dir(tmem, CONFIG)!!;
	assert(cfg == string::tformat("%s/mtrain", abs), "got %s", cfg);
	assert(file::is_dir(cfg), "created");
	env::set_var("XDG_CONFIG_HOME", "relative/ignored");
	String home = env::tget_var("HOME")!!;
	assert(paths::dir(tmem, CONFIG)!! == string::tformat("%s/.config/mtrain", home), "relative XDG values are ignored");
	env::clear_var("XDG_CONFIG_HOME");
}

<* D351: %APPDATA%\mtrain for config and data, %LOCALAPPDATA%\mtrain for the cache, with "/" inside mtrain. *>
fn void windows_dirs_follow_environment() @test @feat(WIN32)
{
	String base = temp_dir("appdata");
	String abs = string::tformat("%s\\%s", path::tcwd()!!, base).treplace("/", "\\");
	String roaming = string::tformat("%s\\Roaming", abs);
	String local = string::tformat("%s\\Local", abs);
	String old_roaming = env::tget_var("APPDATA") ?? "";
	String old_local = env::tget_var("LOCALAPPDATA") ?? "";
	env::set_var("APPDATA", roaming);
	env::set_var("LOCALAPPDATA", local);
	String cfg = paths::dir(tmem, CONFIG)!!;
	String data = paths::dir(tmem, DATA)!!;
	String cache = paths::dir(tmem, CACHE)!!;
	env::set_var("APPDATA", old_roaming);
	env::set_var("LOCALAPPDATA", old_local);
	String want = string::tformat("%s/mtrain", roaming.treplace("\\", "/"));
	assert(cfg == want && data == want, "got %s and %s", cfg, data);
	assert(cache == string::tformat("%s/mtrain", local.treplace("\\", "/")), "got %s", cache);
	assert(file::is_dir(cfg) && file::is_dir(cache), "created");
}

<* Saves replace the old file (Windows' rename() refuses to; MoveFileExW does it). *>
fn void rename_replaces_existing_file() @test
{
	String dir = temp_dir("rename");
	String a = string::tformat("%s/a.txt", dir);
	String b = string::tformat("%s/b.txt", dir);
	file::save(a, "new")!!;
	file::save(b, "old")!!;
	paths::rename_replace(a, b)!!;
	assert(!file::is_file(a));
	assert((String)file::load_temp(b)!! == "new");
	store::write_atomic(b, "newer")!!;
	assert((String)file::load_temp(b)!! == "newer");
}

fn void string_table_lookup_and_fallback() @test
{
	i18n::load("resources", "xx"); // no such file: English fallback
	defer i18n::unload();
	assert(i18n::tr("screen.midi") == "MIDI monitor");
	assert(i18n::tr("no.such.key") == "no.such.key");
}

<* D195/D200: note names and the playable range per keyboard, saved as "C2-C6". *>
fn void key_ranges_per_keyboard() @test
{
	assert(score::parse_note_name("C4")!! == 60 && score::parse_note_name("c#2")!! == 37 && score::parse_note_name("Bb0")!! == 22);
	assert(score::parse_note_name("C-1")!! == 0 && score::parse_note_name("G9")!! == 127);
	assert(@catch(score::parse_note_name("H2")) && @catch(score::parse_note_name("C")) && @catch(score::parse_note_name("C10")));
	assert(score::note_name(60, tmem) == "C4" && score::note_name(37, tmem) == "C#2" && score::note_name(0, tmem) == "C-1");
	String dir = "build/test-tmp/key-ranges";
	if (file::is_dir(dir)) (void)path::rmtree(path::tnew(dir)!!);
	paths::ensure_dir(dir)!!;
	Settings s;
	s.set_defaults();
	defer s.free_strings();
	int lo;
	int hi;
	assert(!s.key_range("Launchkey:Keys", &lo, &hi), "no range: all keys");
	s.set_key_range("Launchkey:Keys", 84, 36); // either order
	s.set_key_range("Piano:Keys", 21, 108);
	s.set_key_range("Piano:Keys", -1, -1); // all keys again
	s.save(dir)!!;
	String text = (String)file::load_temp(string::tformat("%s/settings.ini", dir))!!;
	assert(text.contains("Launchkey:Keys = C2-C6"), "saved by note name");
	Settings t;
	t.load(dir);
	defer t.free_strings();
	assert(t.key_range("Launchkey:Keys", &lo, &hi) && lo == 36 && hi == 84);
	assert(!t.key_range("Piano:Keys", &lo, &hi));
}

<*
 D275-D280: older practice lines count as one attempt each for the piece, new ones when a key was pressed or the run
 finished; a setup counts every finished run and the unfinished attempts recorded since.
*>
fn void playtime_and_attempts() @test
{
	String dir = temp_dir("totals");
	String path = paths::join(tmem, dir, "practice.csv");
	String old = "1764000000,100.0,abc,wait\n1764000200,50.0,abc,listen\n1764000300,10.0,other,play\n";
	file::save(path, string::tformat("start,duration_s,piece,mode\n%s", old))!!;
	History h;
	h.load(dir);
	defer h.free();
	RunRecord run = {
		.time = 1764000400, .piece = "abc", .from_bar = 0, .to_bar = 3, .kind = "wait", .hands = "both",
		.tempo_percent = 100, .grade = "A", .duration_s = 20,
	};
	h.add(dir, &run)!!; // an older finished run of the setup
	PracticeSession s = {
		.start = 1764000500, .duration_s = 30, .piece = "abc", .mode = "wait", .detailed = true, .from_bar = 0,
		.to_bar = 3, .hands = "both", .attempt = true,
	};
	h.add_practice(dir, &s)!!;      // left unfinished
	s.attempt = false;
	h.add_practice(dir, &s)!!;      // left before a key: time only
	s.attempt = true;
	s.finished = true;
	h.add_practice(dir, &s)!!;      // finished ...
	h.add(dir, &run)!!;             // ... and in the history
	s.finished = false;
	s.hands = "right";
	h.add_practice(dir, &s)!!;      // another setup

	Totals piece = h.totals("abc");
	assert(piece.seconds == 270 && piece.finished == 2, "%f %d", piece.seconds, piece.finished);
	assert(piece.attempts == 4, "one old Wait line (not the Listen one) and three new: %d", piece.attempts);
	assert(h.totals().seconds == 280 && h.totals().attempts == 5);
	Totals setup = h.setup_totals(&run);
	assert(setup.finished == 2 && setup.attempts == 3, "two finished, one unfinished: %d %d", setup.attempts, setup.finished);

	// The file: one new header, the old lines untouched, everything read back.
	String text = (String)file::load_temp(path)!!;
	assert(text.starts_with("start,duration_s,piece,mode,from_bar,to_bar,hands,attempt,finished\n") && text.contains(old));
	assert(text.tsplit("start,duration_s").len == 2, "one header");
	History again;
	again.load(dir);
	defer again.free();
	assert(again.practice.len() == 7 && !again.practice[0].detailed && again.practice[3].attempt && again.practice[5].finished);
	assert(again.setup_totals(&run).attempts == 3);
}

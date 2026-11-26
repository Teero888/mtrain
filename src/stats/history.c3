// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Run history and practice time (D13, D221, D222), stored as append-only CSV (D22) in ~/.local/share/mtrain:
   runs.csv      one line per finished rated run (D217): a hand on Play, or a Wait run (D232)
   practice.csv  one line per stretch of playing (all modes), for practice time, attempts and streaks (D261, D279).
                 Lines from before D279 have only the first four fields
 Personal bests (D56, D65, D258) are per piece, bars played, kind (Play / Wait), hands and, for Play runs, tempo
 (Wait runs are always at 100 %, D266). A Wait run's tempo_percent is not what is shown: its achieved tempo is
 worked out from duration_s and the piece (D264, D265).
*>
module mtrain::stats;
import mtrain::store, mtrain::store::paths;
import std::io, std::math, std::collections::list;

const String[23] RUN_HEADER = {
	"time", "piece", "from_bar", "to_bar", "kind", "hands", "tempo_percent", "rubato", "accuracy", "grade",
	"max_combo", "perfect", "great", "good", "meh", "miss", "wrong", "ornaments_hit", "ornaments_missed",
	"chords", "first_try", "mean_err_ms", "duration_s",
};

<* One finished rated run. *>
struct RunRecord
{
	long time;           // Unix time it finished
	String piece;        // the library hash (D15)
	int from_bar;        // the bars played, in playing order (-1: the whole piece)
	int to_bar;
	String kind;         // play | wait (D258)
	String hands;        // right | left | both: the hands played (on Play, or waiting)
	float tempo_percent;
	bool rubato;
	float accuracy;      // 0..100 (D51; a Wait run: chords right first time, D257)
	String grade;        // SS S A B C D
	int max_combo;
	int perfect, great, good, meh, miss, wrong;
	int ornaments_hit, ornaments_missed;
	int chords, first_try; // a Wait run
	float mean_err_ms;   // a Play run's average timing error (+ = late)
	float duration_s;
}

fn String[23] RunRecord.fields(&self)
{
	return {
		string::tformat("%d", self.time), self.piece, string::tformat("%d", self.from_bar), string::tformat("%d", self.to_bar),
		self.kind, self.hands, string::tformat("%.1f", self.tempo_percent), self.rubato ? "1" : "0",
		string::tformat("%.3f", self.accuracy), self.grade, string::tformat("%d", self.max_combo),
		string::tformat("%d", self.perfect), string::tformat("%d", self.great), string::tformat("%d", self.good),
		string::tformat("%d", self.meh), string::tformat("%d", self.miss), string::tformat("%d", self.wrong),
		string::tformat("%d", self.ornaments_hit), string::tformat("%d", self.ornaments_missed),
		string::tformat("%d", self.chords), string::tformat("%d", self.first_try),
		string::tformat("%.1f", self.mean_err_ms), string::tformat("%.2f", self.duration_s),
	};
}

<* D258, D266: the same personal-best key (piece, bars, kind, hands; Play runs: tempo too). *>
fn bool RunRecord.same_key(&self, RunRecord* o)
{
	return self.piece == o.piece && self.from_bar == o.from_bar && self.to_bar == o.to_bar && self.kind == o.kind
	       && self.hands == o.hands && (self.kind == "wait" || math::abs(self.tempo_percent - o.tempo_percent) < 0.05f);
}

fn void RunRecord.free(&self)
{
	foreach (s : (String[*]){ self.piece, self.kind, self.hands, self.grade }) if (s.ptr) free(s);
}

fn RunRecord RunRecord.copy(&self)
{
	RunRecord r = *self;
	r.piece = self.piece.copy(mem);
	r.kind = self.kind.copy(mem);
	r.hands = self.hands.copy(mem);
	r.grade = self.grade.copy(mem);
	return r;
}

faultdef BAD_RECORD;

<* Parses a CSV record (strings point into row; temp memory). *>
fn RunRecord? parse_run(String[] row)
{
	if (row.len < RUN_HEADER.len) return BAD_RECORD~;
	RunRecord r;
	r.time = row[0].to_long()!;
	r.piece = row[1];
	r.from_bar = row[2].to_int()!;
	r.to_bar = row[3].to_int()!;
	r.kind = row[4];
	r.hands = row[5];
	r.tempo_percent = (float)row[6].to_double()!;
	r.rubato = row[7] == "1";
	r.accuracy = (float)row[8].to_double()!;
	r.grade = row[9];
	r.max_combo = row[10].to_int()!;
	r.perfect = row[11].to_int()!;
	r.great = row[12].to_int()!;
	r.good = row[13].to_int()!;
	r.meh = row[14].to_int()!;
	r.miss = row[15].to_int()!;
	r.wrong = row[16].to_int()!;
	r.ornaments_hit = row[17].to_int()!;
	r.ornaments_missed = row[18].to_int()!;
	r.chords = row[19].to_int()!;
	r.first_try = row[20].to_int()!;
	r.mean_err_ms = (float)row[21].to_double()!;
	r.duration_s = (float)row[22].to_double()!;
	return r;
}

fn void? append_run(String data_dir, RunRecord* r)
{
	@pool()
	{
		store::csv_append(paths::join(tmem, data_dir, "runs.csv"), &RUN_HEADER, &&r.fields())!;
	};
}

<* All valid runs (temp memory); malformed lines (and an older layout) are skipped. *>
fn RunRecord[] load_runs_temp(String data_dir)
{
	List{RunRecord} out;
	out.tinit();
	char[]? data = file::load_temp(paths::join(tmem, data_dir, "runs.csv"));
	if (catch data) return {};
	String[][] rows = store::csv_parse_temp((String)data);
	foreach (i, row : rows)
	{
		if (row.len > 0 && row[0] == "time") continue; // header
		if (try r = parse_run(row)) out.push(r);
	}
	return out.to_array(tmem);
}

<* Every run in memory (owned), oldest first, for song select, the results and the history screen (D218). *>
struct History
{
	List{RunRecord} runs;
	List{PracticeSession} practice;
}

fn void History.load(&self, String data_dir)
{
	self.runs.init(mem);
	self.practice.init(mem);
	@pool()
	{
		foreach (&r : load_runs_temp(data_dir)) self.runs.push(r.copy());
		foreach (&s : load_practice_temp(data_dir)) self.practice.push(s.copy());
	};
}

fn void History.free(&self)
{
	foreach (&r : self.runs) r.free();
	self.runs.free();
	foreach (&s : self.practice) s.free();
	self.practice.free();
}

<* Saves a stretch of playing (appended to practice.csv) and keeps it. *>
fn void? History.add_practice(&self, String data_dir, PracticeSession* s)
{
	append_practice(data_dir, s)!;
	self.practice.push(s.copy());
}

<* Playtime, attempts and finished runs (D276). *>
struct Totals
{
	double seconds;
	int attempts;
	int finished;
}

<*
 A piece's totals, or every piece's (""). Attempts (D275): the Wait and Play runs with a key pressed, or finished;
 each older line of those counts as one (D278). Finished: the runs in the history.
*>
fn Totals History.totals(&self, String piece = "")
{
	Totals t;
	foreach (&s : self.practice)
	{
		if (piece.len && s.piece != piece) continue;
		t.seconds += s.duration_s;
		if (s.mode != "listen" && (!s.detailed || s.attempt || s.finished)) t.attempts++;
	}
	foreach (&r : self.runs) if (!piece.len || r.piece == piece) t.finished++;
	return t;
}

<*
 The attempts and finished runs of a setup (piece, bars, Play or Wait, hands; any tempo): every finished run in the
 history, older ones too (D280), and the unfinished attempts recorded since D279.
*>
fn Totals History.setup_totals(&self, RunRecord* key)
{
	Totals t;
	foreach (&r : self.runs)
	{
		if (r.piece == key.piece && r.from_bar == key.from_bar && r.to_bar == key.to_bar && r.kind == key.kind && r.hands == key.hands) t.finished++;
	}
	t.attempts = t.finished;
	foreach (&s : self.practice)
	{
		if (!s.detailed || !s.attempt || s.finished) continue;
		if (s.piece == key.piece && s.from_bar == key.from_bar && s.to_bar == key.to_bar && s.mode == key.kind && s.hands == key.hands) t.attempts++;
	}
	return t;
}

<* Saves a finished run (appended to runs.csv) and keeps it. *>
fn void? History.add(&self, String data_dir, RunRecord* r)
{
	append_run(data_dir, r)!;
	self.runs.push(r.copy());
}

<* The best run with r's key (D258), or null. *>
fn RunRecord* History.best(&self, RunRecord* key)
{
	RunRecord* best = null;
	foreach (&r : self.runs)
	{
		if (!r.same_key(key)) continue;
		if (!best || r.accuracy > best.accuracy) best = r;
	}
	return best;
}

<* The piece's runs, newest first (temp memory). *>
fn RunRecord*[] History.of_piece(&self, String piece)
{
	List{RunRecord*} out;
	out.tinit();
	for (sz i = self.runs.len(); i > 0; i--)
	{
		if (self.runs[i - 1].piece == piece) out.push(&self.runs[i - 1]);
	}
	return out.to_array(tmem);
}

const int PRACTICE_FIELDS_BEFORE_ATTEMPTS = 4;

const String[9] PRACTICE_HEADER = {
	"start", "duration_s", "piece", "mode", "from_bar", "to_bar", "hands", "attempt", "finished",
};

<* One stretch of playing: a run, finished or left. Feeds playtime, attempts and day streaks (D13). *>
struct PracticeSession
{
	long start;       // Unix time
	float duration_s; // time played (D277: without long idle waits)
	String piece;
	String mode;      // wait | play | listen
	// D279 (not in older lines: detailed false)
	bool detailed;
	int from_bar;     // as in RunRecord
	int to_bar;
	String hands;     // right | left | both: the hands played; "" when listening
	bool attempt;     // a Wait or Play run with a key pressed (D275)
	bool finished;    // ... that reached its end
}

fn void PracticeSession.free(&self)
{
	foreach (s : (String[*]){ self.piece, self.mode, self.hands }) if (s.ptr) free(s);
}

fn PracticeSession PracticeSession.copy(&self)
{
	PracticeSession s = *self;
	s.piece = self.piece.copy(mem);
	s.mode = self.mode.copy(mem);
	s.hands = self.hands.copy(mem);
	return s;
}

fn void? append_practice(String data_dir, PracticeSession* s)
{
	@pool()
	{
		String path = paths::join(tmem, data_dir, "practice.csv");
		extend_practice_header(path)!;
		String[9] f = {
			string::tformat("%d", s.start), string::tformat("%.1f", s.duration_s), s.piece, s.mode,
			string::tformat("%d", s.from_bar), string::tformat("%d", s.to_bar), s.hands, s.attempt ? "1" : "0",
			s.finished ? "1" : "0",
		};
		store::csv_append(path, &PRACTICE_HEADER, &f)!;
	};
}

<* A practice.csv from before D279 gets the new header; its lines stay as they are. *>
fn void? extend_practice_header(String path) @private
{
	char[]? data = file::load_temp(path);
	if (catch data) return; // none yet
	String text = (String)data;
	String old = store::csv_line(tmem, PRACTICE_HEADER[:PRACTICE_FIELDS_BEFORE_ATTEMPTS]);
	if (!text.starts_with(old)) return;
	DString out;
	out.tinit();
	out.append(store::csv_line(tmem, &PRACTICE_HEADER));
	out.append(text[old.len..]);
	store::write_atomic(path, (char[])out.str_view())!;
}

fn PracticeSession[] load_practice_temp(String data_dir)
{
	List{PracticeSession} out;
	out.tinit();
	char[]? data = file::load_temp(paths::join(tmem, data_dir, "practice.csv"));
	if (catch data) return {};
	foreach (i, row : store::csv_parse_temp((String)data))
	{
		if (row.len < PRACTICE_FIELDS_BEFORE_ATTEMPTS || (i == 0 && row[0] == "start")) continue;
		long? start = row[0].to_long();
		double? dur = row[1].to_double();
		if (catch start) continue;
		if (catch dur) continue;
		PracticeSession s = { .start = start, .duration_s = (float)dur, .piece = row[2], .mode = row[3] };
		if (row.len >= PRACTICE_HEADER.len)
		{
			int? from = row[4].to_int();
			int? to = row[5].to_int();
			if (catch from) continue;
			if (catch to) continue;
			s.detailed = true;
			s.from_bar = from;
			s.to_bar = to;
			s.hands = row[6];
			s.attempt = row[7] == "1";
			s.finished = row[8] == "1";
		}
		out.push(s);
	}
	return out.to_array(tmem);
}

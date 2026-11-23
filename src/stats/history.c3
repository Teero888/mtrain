// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Run history and practice time (D13), stored as append-only CSV (D22) in ~/.local/share/mtrain:
   runs.csv      one line per scored run (realtime / rhythm-only; wait mode is not scored, D62)
   practice.csv  one line per practice session (all modes, incl. wait mode), for practice time and streaks
*>
module mtrain::stats;
import mtrain::store, mtrain::store::paths;
import std::io, std::collections::list;

const String[17] RUN_HEADER = {
	"time", "piece", "segment", "mode", "tempo_percent", "difficulty", "accuracy", "grade", "max_combo",
	"perfect", "great", "good", "miss", "wrong", "pedal_accuracy", "duration_s", "replay",
};

<* One finished scored run. time is a Unix timestamp (seconds). *>
struct RunRecord
{
	long time;
	String piece;   // content hash of the imported file (D15)
	String segment; // segment name, "" = whole piece
	String mode;    // realtime | rhythm
	float tempo_percent;
	float difficulty;
	float accuracy;  // 0..100 (D51)
	String grade;    // SS S A B C D
	int max_combo;
	int perfect, great, good, miss, wrong;
	float pedal_accuracy; // -1 = no pedal marks in the piece
	float duration_s;
	String replay;   // replay file name, "" if none was saved (D38)
}

fn String[17] RunRecord.fields(&self)
{
	return {
		string::tformat("%d", self.time), self.piece, self.segment, self.mode,
		string::tformat("%.1f", self.tempo_percent), string::tformat("%.2f", self.difficulty),
		string::tformat("%.3f", self.accuracy), self.grade, string::tformat("%d", self.max_combo),
		string::tformat("%d", self.perfect), string::tformat("%d", self.great), string::tformat("%d", self.good),
		string::tformat("%d", self.miss), string::tformat("%d", self.wrong),
		string::tformat("%.3f", self.pedal_accuracy), string::tformat("%.2f", self.duration_s), self.replay,
	};
}

faultdef BAD_RECORD;

<* Parses a CSV record (strings point into row; temp memory). *>
fn RunRecord? parse_run(String[] row)
{
	if (row.len < RUN_HEADER.len) return BAD_RECORD~;
	RunRecord r;
	r.time = row[0].to_long()!;
	r.piece = row[1];
	r.segment = row[2];
	r.mode = row[3];
	r.tempo_percent = (float)row[4].to_double()!;
	r.difficulty = (float)row[5].to_double()!;
	r.accuracy = (float)row[6].to_double()!;
	r.grade = row[7];
	r.max_combo = row[8].to_int()!;
	r.perfect = row[9].to_int()!;
	r.great = row[10].to_int()!;
	r.good = row[11].to_int()!;
	r.miss = row[12].to_int()!;
	r.wrong = row[13].to_int()!;
	r.pedal_accuracy = (float)row[14].to_double()!;
	r.duration_s = (float)row[15].to_double()!;
	r.replay = row[16];
	return r;
}

fn void? append_run(String data_dir, RunRecord* r)
{
	@pool()
	{
		store::csv_append(paths::join(tmem, data_dir, "runs.csv"), &RUN_HEADER, &&r.fields())!;
	};
}

<* All valid runs (temp memory); malformed lines are skipped. *>
fn RunRecord[] load_runs_temp(String data_dir)
{
	List{RunRecord} out;
	out.tinit();
	char[]? data = file::load_temp(paths::join(tmem, data_dir, "runs.csv"));
	if (catch data) return {};
	String[][] rows = store::csv_parse_temp((String)data);
	foreach (i, row : rows)
	{
		if (i == 0 && row.len > 0 && row[0] == "time") continue; // header
		if (try r = parse_run(row)) out.push(r);
	}
	return out.to_array(tmem);
}

const String[4] PRACTICE_HEADER = { "start", "duration_s", "piece", "mode" };

<* One practice session; feeds practice time and day streaks (D13). *>
struct PracticeSession
{
	long start;       // Unix time
	float duration_s;
	String piece;
	String mode;      // wait | realtime | rhythm | listen | free
}

fn void? append_practice(String data_dir, PracticeSession* s)
{
	@pool()
	{
		String[4] f = { string::tformat("%d", s.start), string::tformat("%.1f", s.duration_s), s.piece, s.mode };
		store::csv_append(paths::join(tmem, data_dir, "practice.csv"), &PRACTICE_HEADER, &f)!;
	};
}

fn PracticeSession[] load_practice_temp(String data_dir)
{
	List{PracticeSession} out;
	out.tinit();
	char[]? data = file::load_temp(paths::join(tmem, data_dir, "practice.csv"));
	if (catch data) return {};
	foreach (i, row : store::csv_parse_temp((String)data))
	{
		if (row.len < 4 || (i == 0 && row[0] == "start")) continue;
		long? start = row[0].to_long();
		double? dur = row[1].to_double();
		if (catch start) continue;
		if (catch dur) continue;
		out.push({ start, (float)dur, row[2], row[3] });
	}
	return out.to_array(tmem);
}

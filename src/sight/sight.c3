// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Sight-reading training (D295-D305, D373-D379): a round of notes (or chords, D297) shown as a row on a staff (D373),
 played left to right; each must be played on its exact keys (D298); the time to it (from the previous note played,
 the first from the row appearing, D376) and the attempts it took are measured (D299: a wrong key is one more attempt,
 the note stays). In the Listen mode (D380) each note is played to be heard instead, timed from when it sounds
 (D385), after a reference note (D384). Reading, the next notes to play can be hidden (D397), to be played from
 memory. Notes the player is slow on or misses come up more often (D300), remembered
 across rounds in sight_notes.csv; every round is kept in sight.csv (D304).
 This module has no UI: the screen is src/app/sight_screen.c3.
*>
module mtrain::sight;
import mtrain::store, mtrain::store::paths;
import std::io, std::math, std::collections::list;

enum Clef : char (String key)
{
	TREBLE { "sight.clef_treble" },
	BASS { "sight.clef_bass" },
	GRAND { "sight.clef_grand" },
}

<* D301: which sharps and flats appear. *>
enum Accidentals : char (String key)
{
	NATURALS { "sight.acc_naturals" },   // white keys only, no key signature
	WRITTEN { "sight.acc_written" },     // every key, black ones written ♯ or ♭
	KEYS { "sight.acc_keys" },           // a key signature per round, the notes of that key
}

<* D380: read the notes on the staff, or hear them. *>
enum Mode : char (String key)
{
	READ { "sight.mode_read" },
	LISTEN { "sight.mode_listen" },
}

const int MAX_CHORD = 4;
const int MAX_HIDDEN = 4; // D397

struct Setup
{
	Mode mode;
	Clef clef;
	int lo, hi;           // the range, MIDI notes (within the keyboard's, D302)
	Accidentals acc;
	int chord;            // notes per prompt: 1 = single notes, 2-4 chords (D297)
	int span;             // a chord's widest interval in semitones (7 = a fifth ... 16 = a tenth)
	int length;           // prompts per round (the row's length, D373)
	int hidden;           // D397: reading, this many prompts from the one to play on are invisible (0 = none)
}

<* D397: how many prompts are hidden: only in the Read mode (listening, none is shown before it is found anyway). *>
fn int Setup.hidden_notes(&self) => self.mode == READ ? self.hidden : 0;

const Setup DEFAULT_SETUP = { .mode = READ, .clef = TREBLE, .lo = 60, .hi = 84, .acc = NATURALS, .chord = 1, .span = 12, .length = 30 };

<* The default range for a clef (a staff and a ledger line or two around it). *>
fn void Clef.default_range(self, int* lo, int* hi)
{
	switch (self)
	{
		case TREBLE: *lo = 60; *hi = 84; // C4-C6
		case BASS: *lo = 36; *hi = 60;   // C2-C4
		case GRAND: *lo = 36; *hi = 84;
	}
}

<* A written note: its key and how it is spelled, on which staff (1 = top). *>
struct Pitch
{
	char midi;
	char step;   // 0-6 = C D E F G A B
	ichar alter; // -1 flat, 0, 1 sharp
	char octave;
	char staff;
}

const String STEP_NAMES = "CDEFGAB";
const int[7] STEP_SEMI = { 0, 2, 4, 5, 7, 9, 11 };

fn Pitch make_pitch(int step, int alter, int octave, int staff)
{
	return { (char)(12 * (octave + 1) + STEP_SEMI[step] + alter), (char)step, (ichar)alter, (char)octave, (char)staff };
}

<* "F#4", "Bb3" (temp memory). *>
fn String Pitch.name(&self)
{
	String acc = self.alter > 0 ? "#" : self.alter < 0 ? "b" : "";
	return string::tformat("%c%s%d", STEP_NAMES[self.step], acc, self.octave);
}

<* One thing to play: a note or a chord (lowest first), all on one staff. *>
struct Prompt
{
	Pitch[MAX_CHORD] p;
	int count;
}

fn bool Prompt.has(&self, int midi)
{
	for (int i = 0; i < self.count; i++) if (self.p[i].midi == midi) return true;
	return false;
}

fn bool Prompt.same(&self, Prompt* o)
{
	if (self.count != o.count) return false;
	for (int i = 0; i < self.count; i++) if (self.p[i].midi != o.p[i].midi || self.p[i].alter != o.p[i].alter) return false;
	return true;
}

<* "C4 E4 G4" (temp memory). *>
fn String Prompt.name(&self)
{
	DString d;
	d.tinit();
	for (int i = 0; i < self.count; i++)
	{
		if (i) d.append(" ");
		d.append(self.p[i].name());
	}
	return d.str_view();
}

<* A small seedable generator (xorshift64*), so rounds can be replayed in tests. *>
struct Rng
{
	ulong s;
}

fn void Rng.seed(&self, ulong seed) => self.s = seed ? seed : 0x9E3779B97F4A7C15;

fn ulong Rng.next(&self)
{
	self.s ^= self.s >> 12;
	self.s ^= self.s << 25;
	self.s ^= self.s >> 27;
	return self.s * 0x2545F4914F6CDD1D;
}

fn int Rng.below(&self, int n) => n <= 1 ? 0 : (int)(self.next() % (ulong)n);
fn double Rng.unit(&self) => (double)(self.next() >> 11) / (double)(1UL << 53);

// ---------------------------------------------------------------------------------------------
// D300: how each note has gone, for choosing the next ones

<* A note as read on its staff ("G:F#4": the clef matters, the same key reads differently in the bass). *>
struct NoteStat
{
	String key;      // owned
	int count;       // times hit
	double ema_ms;   // recent time to hit it
	double ema_miss; // recent share of prompts with a wrong key first
}

const double EMA = 0.3;          // weight of the newest hit
const double UNSEEN_WEIGHT = 2;  // a note never shown comes up this often (relative)

struct Stats
{
	List{NoteStat} notes;
}

fn void Stats.init(&self) => self.notes.init(mem);

fn void Stats.free(&self)
{
	foreach (&n : self.notes) free(n.key);
	self.notes.free();
}

const String[12] SHARP_NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

<*
 A note's key in the statistics: as read on its staff ("G:F#4", "F:Bb2"); heard (D380), by its key alone, however it
 is written ("L:F#4" for F#4 and Gb4), so reading and hearing are learnt apart.
*>
fn String stat_key(Pitch* p, Setup* s)
{
	if (s.mode == LISTEN) return string::tformat("L:%s%d", SHARP_NAMES[p.midi % 12], p.midi / 12 - 1);
	char sign = s.clef == BASS || (s.clef == GRAND && p.staff == 2) ? 'F' : 'G';
	return string::tformat("%c:%s", sign, p.name());
}

fn NoteStat* Stats.find(&self, String key)
{
	foreach (&n : self.notes) if (n.key == key) return n;
	return null;
}

<* The typical time over the notes seen (the median of their recent times; 1500 ms before any). *>
fn double Stats.typical_ms(&self)
{
	if (self.notes.len() == 0) return 1500;
	List{double} v;
	v.tinit();
	foreach (&n : self.notes) v.push(n.ema_ms);
	return median(v.array_view());
}

<* How often a note should come up: unseen ones often, slow or missed ones more, quick sure ones less. *>
fn double Stats.weight(&self, String key, double typical)
{
	NoteStat* n = self.find(key);
	if (!n) return UNSEEN_WEIGHT;
	double slow = n.ema_ms / math::max(typical, 1.0);
	return math::clamp(slow * slow * (1 + 3 * n.ema_miss), 0.3, 6.0);
}

fn void Stats.record(&self, String key, double ms, bool missed)
{
	NoteStat* n = self.find(key);
	if (!n)
	{
		self.notes.push({ key.copy(mem), 1, ms, missed ? 1 : 0 });
		return;
	}
	n.count++;
	n.ema_ms += (ms - n.ema_ms) * EMA;
	n.ema_miss += ((missed ? 1.0 : 0.0) - n.ema_miss) * EMA;
}

const String[4] NOTES_HEADER = { "note", "count", "ema_ms", "ema_miss" };

fn void Stats.load(&self, String data_dir)
{
	@pool()
	{
		char[]? data = file::load_temp(paths::join(tmem, data_dir, "sight_notes.csv"));
		if (catch data) return;
		foreach (row : store::csv_parse_temp((String)data))
		{
			if (row.len < 4 || row[0] == "note") continue;
			int? count = row[1].to_int();
			double? ms = row[2].to_double();
			double? miss = row[3].to_double();
			if (catch count, ms, miss) continue;
			if (self.find(row[0])) continue;
			self.notes.push({ row[0].copy(mem), count, ms, miss });
		}
	};
}

fn void? Stats.save(&self, String data_dir)
{
	@pool()
	{
		DString d;
		d.tinit();
		d.append(store::csv_line(tmem, &NOTES_HEADER));
		foreach (&n : self.notes)
		{
			String[4] f = { n.key, string::tformat("%d", n.count), string::tformat("%.1f", n.ema_ms), string::tformat("%.3f", n.ema_miss) };
			d.append(store::csv_line(tmem, &f));
		}
		store::write_atomic(paths::join(tmem, data_dir, "sight_notes.csv"), d.str_view())!;
	};
}

// ---------------------------------------------------------------------------------------------
// Choosing notes

<* Line-of-fifths position of a step (C = 0, G = 1, ... F = -1). *>
const int[7] STEP_LOF = { 0, 2, 4, -1, 1, 3, 5 };

fn bool is_black(int midi)
{
	int pc = midi % 12;
	return pc == 1 || pc == 3 || pc == 6 || pc == 8 || pc == 10;
}

<* The alteration a key signature (fifths) gives a step. *>
fn int key_alter(int fifths, int step)
{
	int lof = STEP_LOF[step];
	if (fifths > 0 && lof <= fifths - 2) return 1;  // F C G D A E B get sharps in order
	if (fifths < 0 && lof >= 6 + fifths) return -1; // B E A D G C F get flats in order
	return 0;
}

<* Every way a note in the range may be written with this setup and key, on its staff. *>
fn Pitch[] candidates(Setup* s, int fifths)
{
	List{Pitch} out;
	out.tinit();
	for (int octave = 0; octave <= 9; octave++)
	{
		for (int step = 0; step < 7; step++)
		{
			for (int alter = -1; alter <= 1; alter++)
			{
				Pitch p = make_pitch(step, alter, octave, 1);
				if (p.midi < s.lo || p.midi > s.hi) continue;
				switch (s.acc)
				{
					case NATURALS: if (alter != 0) continue;
					case WRITTEN:
						// Black keys as ♯ or ♭; white keys as naturals (no E♯, C♭).
						if (alter != 0 && !is_black(p.midi)) continue;
					case KEYS: if (alter != key_alter(fifths, step)) continue;
				}
				if (s.clef == GRAND && p.midi < 60) p.staff = 2;
				out.push(p);
			}
		}
	}
	return out.array_view();
}

<* A key for the round (D301): any from 6 flats to 6 sharps with key signatures, else C. *>
fn int choose_key(Setup* s, Rng* rng) => s.acc == KEYS ? rng.below(13) - 6 : 0;

<*
 D384: the reference a listening round starts with: the key's tonic (C without a key signature), from middle C up on
 the treble and grand staff (on the top staff), from C3 up on the bass staff.
*>
fn Pitch reference(Setup* s, int fifths)
{
	int lof = math::clamp(fifths, -6, 6) + 1;   // the tonic on the line of fifths, from F (0) on: F C G D A E B ...
	char letter = "FCGDAEB"[((lof % 7) + 7) % 7];
	int alter = lof >= 7 ? 1 : (lof < 0 ? -1 : 0);
	int step = 0;
	foreach (i, c : STEP_NAMES) if (c == letter) step = (int)i;
	return make_pitch(step, alter, s.clef == BASS ? 3 : 4, 1);
}

fn int pick_weighted(double[] w, Rng* rng)
{
	double total = 0;
	foreach (x : w) total += x;
	if (total <= 0) return rng.below((int)w.len);
	double r = rng.unit() * total;
	foreach (i, x : w)
	{
		r -= x;
		if (r < 0) return (int)i;
	}
	return (int)w.len - 1;
}

<*
 The next prompt: a note chosen by how it has gone (D300); for chords, more notes above it on the same staff within
 the span, each on its own letter (no F and F♯ together). Never the same as the previous prompt when there is a choice.
*>
fn Prompt next_prompt(Setup* s, int fifths, Stats* stats, Rng* rng, Prompt* prev)
{
	Pitch[] cands = candidates(s, fifths);
	Prompt best;
	if (cands.len == 0) return best;
	double typical = stats.typical_ms();
	double[] w = mem::talloc_array(double, cands.len);
	foreach (i, &c : cands) w[i] = stats.weight(stat_key(c, s), typical);
	for (int attempt = 0; attempt < 24; attempt++)
	{
		Prompt pr;
		pr.p[0] = cands[pick_weighted(w, rng)];
		pr.count = 1;
		int want = math::clamp(s.chord, 1, MAX_CHORD);
		// Chord notes: shuffle the rest, take those that fit.
		int[] order = mem::talloc_array(int, cands.len);
		foreach (i, &o : order) *o = (int)i;
		for (sz i = order.len; i > 1; i--)
		{
			int j = rng.below((int)i);
			int t = order[i - 1];
			order[i - 1] = order[j];
			order[j] = t;
		}
		foreach (k : order)
		{
			if (pr.count >= want) break;
			Pitch c = cands[k];
			if (c.staff != pr.p[0].staff || c.midi <= pr.p[0].midi || c.midi - pr.p[0].midi > s.span) continue;
			bool clash = false;
			for (int i = 0; i < pr.count; i++)
			{
				if (pr.p[i].midi == c.midi || (pr.p[i].step == c.step && pr.p[i].octave == c.octave)) clash = true;
			}
			if (!clash) pr.p[pr.count++] = c;
		}
		// Lowest first.
		for (int a = 1; a < pr.count; a++)
		{
			Pitch x = pr.p[a];
			int b = a;
			while (b > 0 && pr.p[b - 1].midi > x.midi) { pr.p[b] = pr.p[b - 1]; b--; }
			pr.p[b] = x;
		}
		if (pr.count > best.count) best = pr;
		if (pr.count == want && !(prev && pr.same(prev))) return pr;
	}
	return best;
}

// ---------------------------------------------------------------------------------------------
// A round

enum KeyResult : char
{
	NOTHING, // a key of the prompt, not all down yet (or nothing shown)
	WRONG,   // D299: a key not in the prompt: one more attempt
	HIT,     // the prompt is played: the next one comes
}

struct Hit
{
	Prompt prompt;
	double ms;    // shown to played
	int attempts; // 1 = first try
}

struct Round
{
	Setup setup;
	int fifths;
	Rng rng;
	Stats* stats;
	List{Prompt} row;  // D373: the whole round, chosen at its start
	int at;            // the prompt to play next
	long shown_ns;     // D376: when its time started (the first: appeared on screen; then the previous hit; 0 = not yet;
	                   // D385: listening, when it sounds)
	int attempts;
	bool[128] down;    // keys held
	bool[128] fresh;   // keys of the prompt struck since it appeared
	List{Hit} hits;
	long first_ns;     // the first prompt appeared
	long last_ns;      // the last hit
	bool done;
}

<*
 D373: the round's whole row is chosen at its start (so it can be shown ahead), each prompt by how the notes have gone
 so far (D300) and different from the one before it.
*>
fn void Round.start(&self, Setup s, Stats* stats, ulong seed)
{
	*self = { .setup = s, .stats = stats };
	self.rng.seed(seed);
	self.hits.init(mem);
	self.row.init(mem);
	self.fifths = choose_key(&self.setup, &self.rng);
	Prompt prev;
	for (int i = 0; i < math::max(s.length, 1); i++)
	{
		@pool()
		{
			Prompt p = next_prompt(&self.setup, self.fifths, stats, &self.rng, i ? &prev : null);
			self.row.push(p);
			prev = p;
		};
	}
	self.attempts = 1;
}

fn void Round.free(&self)
{
	self.hits.free();
	self.row.free();
}

<* The prompt to play now. *>
fn Prompt* Round.current(&self) => &self.row[self.at];

<* D376: the next prompt's time starts with the hit at t_ns (it was already on screen); D385: listening, once it sounds. *>
fn void Round.next(&self, long t_ns)
{
	self.at++;
	self.shown_ns = self.setup.mode == LISTEN ? 0 : t_ns;
	self.attempts = 1;
	self.fresh = {};
}

<*
 The row is on screen now (it appears visual_ms later than drawn, D72): the first prompt's time starts. Listening
 (D385), the prompt is played now and heard offset_ms later (the audio offset, D72).
*>
fn void Round.shown(&self, long now_ns, double visual_ms)
{
	if (self.shown_ns != 0 || self.done) return;
	self.shown_ns = now_ns + (long)(visual_ms * 1_000_000);
	if (self.first_ns == 0) self.first_ns = self.shown_ns;
}

fn KeyResult Round.key_down(&self, int midi, long t_ns)
{
	if (midi < 0 || midi > 127) return NOTHING;
	self.down[midi] = true;
	if (self.done || self.shown_ns == 0) return NOTHING;
	Prompt* cur = self.current();
	if (!cur.has(midi))
	{
		self.attempts++;
		return WRONG;
	}
	self.fresh[midi] = true;
	// D297: a chord counts when all its keys are down together, each struck since its time started.
	for (int i = 0; i < cur.count; i++)
	{
		int m = cur.p[i].midi;
		if (!self.down[m] || !self.fresh[m]) return NOTHING;
	}
	double ms = math::max((double)(t_ns - self.shown_ns) / 1_000_000, 0.0);
	self.hits.push({ *cur, ms, self.attempts });
	self.last_ns = t_ns;
	if (self.stats)
	{
		for (int i = 0; i < cur.count; i++) self.stats.record(stat_key(&cur.p[i], &self.setup), ms, self.attempts > 1);
	}
	if (self.at + 1 >= (int)self.row.len())
	{
		self.done = true;
	}
	else
	{
		self.next(t_ns);
	}
	return HIT;
}

fn void Round.key_up(&self, int midi)
{
	if (midi < 0 || midi > 127) return;
	self.down[midi] = false;
	if (!self.done) self.fresh[midi] = false;
}

fn double median(double[] v)
{
	if (v.len == 0) return 0;
	double[] s = mem::talloc_array(double, v.len);
	s[..] = v[..];
	for (sz a = 1; a < s.len; a++)
	{
		double x = s[a];
		sz b = a;
		while (b > 0 && s[b - 1] > x) { s[b] = s[b - 1]; b--; }
		s[b] = x;
	}
	return s.len % 2 ? s[s.len / 2] : (s[s.len / 2 - 1] + s[s.len / 2]) / 2;
}

// ---------------------------------------------------------------------------------------------
// D304: finished rounds

const String[16] ROUND_HEADER = {
	"time", "clef", "lo", "hi", "accidentals", "chord", "span", "length", "fifths",
	"avg_ms", "median_ms", "first_try", "total_s", "notes", "mode", "hidden",
};

struct RoundRecord
{
	long time;       // Unix time it finished
	Setup setup;
	int fifths;
	double avg_ms;
	double median_ms;
	int first_try;   // prompts hit on the first try
	double total_s;  // first prompt shown to last hit
	int notes;       // prompts
}

fn RoundRecord Round.record(&self, long time)
{
	RoundRecord r = { .time = time, .setup = self.setup, .fifths = self.fifths, .notes = (int)self.hits.len() };
	double[] ms = mem::talloc_array(double, self.hits.len());
	double sum = 0;
	foreach (i, &h : self.hits)
	{
		ms[i] = h.ms;
		sum += h.ms;
		if (h.attempts == 1) r.first_try++;
	}
	r.avg_ms = self.hits.len() ? sum / self.hits.len() : 0;
	r.median_ms = median(ms);
	r.total_s = (double)(self.last_ns - self.first_ns) / 1e9;
	return r;
}

<*
 Rounds with the same setup are compared (the history chart, D304), the mode (D380) and the hidden notes (D401)
 included; the key of a key-signature round is not part of it.
*>
fn bool Setup.same(&self, Setup* o)
{
	return self.mode == o.mode && self.clef == o.clef && self.lo == o.lo && self.hi == o.hi && self.acc == o.acc && self.chord == o.chord &&
	       (self.chord == 1 || self.span == o.span) && self.length == o.length && self.hidden_notes() == o.hidden_notes();
}

fn void? append_round(String data_dir, RoundRecord* r)
{
	@pool()
	{
		Setup* s = &r.setup;
		String[16] f = {
			string::tformat("%d", r.time), s.clef.key[11..], string::tformat("%d", s.lo), string::tformat("%d", s.hi),
			s.acc.key[10..], string::tformat("%d", s.chord), string::tformat("%d", s.span), string::tformat("%d", s.length),
			string::tformat("%d", r.fifths), string::tformat("%.1f", r.avg_ms), string::tformat("%.1f", r.median_ms),
			string::tformat("%d", r.first_try), string::tformat("%.2f", r.total_s), string::tformat("%d", r.notes),
			s.mode.key[11..], string::tformat("%d", s.hidden_notes()),
		};
		store::csv_append(paths::join(tmem, data_dir, "sight.csv"), &ROUND_HEADER, &f)!;
	};
}

fn RoundRecord? parse_round(String[] row) @private
{
	if (row.len < 14) return io::EOF~;
	RoundRecord r;
	r.time = row[0].to_long()!;
	bool found;
	foreach (c : Clef::values) if (c.key[11..] == row[1]) { r.setup.clef = c; found = true; }
	if (!found) return io::EOF~;
	found = false;
	foreach (a : Accidentals::values) if (a.key[10..] == row[4]) { r.setup.acc = a; found = true; }
	if (!found) return io::EOF~;
	r.setup.lo = row[2].to_int()!;
	r.setup.hi = row[3].to_int()!;
	r.setup.chord = row[5].to_int()!;
	r.setup.span = row[6].to_int()!;
	r.setup.length = row[7].to_int()!;
	r.fifths = row[8].to_int()!;
	r.avg_ms = row[9].to_double()!;
	r.median_ms = row[10].to_double()!;
	r.first_try = row[11].to_int()!;
	r.total_s = row[12].to_double()!;
	r.notes = row[13].to_int()!;
	// D380: rounds from before the Listen mode have no mode: read.
	if (row.len > 14) foreach (m : Mode::values) if (m.key[11..] == row[14]) r.setup.mode = m;
	// D397: rounds from before the hidden notes have none.
	if (row.len > 15) r.setup.hidden = row[15].to_int()!;
	return r;
}

<* Every round kept (temp memory), oldest first; malformed lines are skipped. *>
fn RoundRecord[] load_rounds_temp(String data_dir)
{
	List{RoundRecord} out;
	out.tinit();
	char[]? data = file::load_temp(paths::join(tmem, data_dir, "sight.csv"));
	if (catch data) return {};
	foreach (row : store::csv_parse_temp((String)data))
	{
		if (row.len > 0 && row[0] == "time") continue;
		if (try r = parse_round(row)) out.push(r);
	}
	return out.array_view();
}

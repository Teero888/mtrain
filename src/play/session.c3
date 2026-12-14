// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 One run through a piece (M2 step 2). Each hand is waited for, played by you and judged (D208, judge.c3), played for
 you, or muted (D157):

 - The music always runs in tempo (D274). Listen hands sound.
 - Hands wait: the music stops at the next chord of the waiting hands until all its keys are down, struck together
   (within CHORD_WINDOW) since the previous chord, with no other key down except keys the score still holds (D160; a
   wrong key blocks until released), then runs on from there (D140), and stops at your next chord. A chord completed
   before the music gets there doesn't stop it, so a Wait run is never faster than the piece; its time stands still
   only at the first chord, until a first key is pressed (D272).
 - A hand on Play (never together with Wait, D252): the music runs in tempo and your notes of that hand are judged.

 A run plays from where it starts to its end (D224, D226: a segment or the whole piece, once): at a segment's end
 what still sounds stops and the run is finished; at the piece's end the recording's own releases and pedal run out.

 Time: `pos` is the song position in song seconds (Timeline, 100 % tempo). The caller passes the audio clock in
 seconds (D46); while running in tempo, pos = anchor_pos + (now - anchor_now) * tempo. What should sound is
 appended to `out` with the audio-clock time it is due, LOOKAHEAD ahead, for the caller to schedule
 sample-accurately. Wrong keys leave fading ghosts (D131).
*>
module mtrain::play;
import mtrain::score;
import std::collections::list, std::math;

const double LOOKAHEAD = 0.15;      // seconds of sound scheduled ahead of the audio clock
const double GHOST_SECONDS = 1.2;   // D131: wrong-note ghosts fade over this long
const double PRACTICE_IDLE = 30;   // D277: seconds of waiting without a key after which playtime stops counting
const double GHOST_NEAR = 1.0;     // a wrong note in a scored run goes by your notes this many seconds around it
const double CHORD_WINDOW = 0.12;   // D160: a chord's keys must be struck within this many seconds of each other
// Score playback channels on the synth: above MIDI's 16, so nothing played live (it keeps its own channel, 0-15)
// can ever stop, bend or detune what the score plays.
const char CHANNEL_RIGHT = 16;
const char CHANNEL_LEFT = 17;
// D365: the parts played along sound on 32 + their channel in the file (audio::SYNTH_CHANNELS has room for them).
const char BACKING_CHANNEL = 32;

enum HandMode : char (String key)
{
	WAIT { "wait" },
	PLAY { "play" },     // D208: in tempo, judged
	LISTEN { "listen" },
	MUTED { "muted" },
}

enum RunState : char
{
	READY,    // opened, not started yet (D158)
	RUNNING,
	PAUSED,
	FINISHED,
}

enum OutKind : char
{
	NOTE_ON,
	NOTE_OFF,
	PEDAL,
	CLICK,
	CLEAR,       // drop everything scheduled (notes sounding go on)
	SILENCE,     // drop everything scheduled and stop all score notes
	CHANNEL_OFF, // stop the notes of one channel
	CONTROL,     // a controller (a) to a value (b): the file's volume, pan, reverb (D192)
	PROGRAM,     // D365: a channel played along gets program a (b = 1: a drum kit)
	BEND,        // D365: pitch bend of a channel played along (a: low 7 bits, b: high 7 bits)
}

<* Something to sound at audio-clock time `at` (seconds). *>
struct Out
{
	double at;
	OutKind kind;
	char channel;
	char a;   // note / accent / pedal down
	char b;   // velocity
}

struct Ghost
{
	char midi;
	long tick;      // where it is shown (the chord the player was at)
	double born;    // audio-clock seconds
	Hand hand;      // the hand of the nearest note the player has to play ...
	int note;       // ... and that note (index into Score.notes; -1 none): drawn on its staff
}

fn char channel_of(Hand h) => h == RIGHT ? CHANNEL_RIGHT : CHANNEL_LEFT;

struct Session
{
	Timeline* tl;
	HandMode[2] hands;     // by Hand
	double tempo;          // 1 = 100 %
	bool metronome;
	RunState state;
	RunState before_pause;
	double pos;            // song seconds at the playhead
	double start_pos;
	double anchor_pos;
	double anchor_now;
	double now;            // last audio-clock time seen
	// Waiting
	int chord;             // the chord to play next (index into tl.chords; only chords with keys of waiting hands)
	double reached;        // audio-clock time the music got to the chord it is standing at
	char range_lo;         // D195: the keys the player's keyboard has (all by default)
	char range_hi;
	bool[128] down;        // keys held
	bool[128] fresh;       // pressed since the last completed chord
	double[128] pressed_at; // audio-clock time of each key's last press
	List{Ghost} ghosts;
	// Scheduling: next items to schedule
	sz next_on;
	sz next_off;
	sz next_pedal;
	sz next_control;
	sz next_beat;
	sz next_back_on;       // D365: the parts played along
	sz next_back_off;
	sz next_back_event;
	ushort back_channels;  // ... the file's channels they use
	double scheduled_to;   // song seconds scheduled so far
	double end;            // D224: where the run ends (song seconds; 0: at the piece's end)
	// Judging (judge.c3): with a hand on Play and none waiting
	List{Hit} hits;        // by tl.targets
	sz judge_from;         // the targets before it are all decided
	Tally tally;
	List{ErrMark} errs;    // recent timing errors (the hit-error bar)
	double offset;         // D19: seconds the player's presses come late by (subtracted before judging)
	bool[128] wrong_down;  // keys held down that were wrong notes (D251)
	// For the results (result.c3)
	List{WrongAt} wrongs;  // every wrong press of the run (D251; Wait: a key not in the chord)
	List{ChordTry} tries;  // Wait (D257): each completed chord, right on the first try or not
	bool chord_slip;       // a wrong key was pressed while the current chord was the one to play
	double run_seconds;    // time spent running (not paused)
	double practice_seconds; // ... of it counted as playtime (D277)
	double active_run;     // when the music last moved or a key was pressed (run_seconds' clock)
	bool pressed;          // a key was pressed during the run (D275: it is an attempt)
	// A Wait run's time (D272), on run_seconds' clock
	int first_wait;        // the first chord to wait for (index into tl.chords)
	double resume_run;     // the first key pressed at or after reaching it (-1: none) ...
	double end_run;        // the playhead reaching the run's end (-1: not yet)
	List{Out} out;
}

fn void Session.init(&self, Timeline* tl, HandMode right, HandMode left, double tempo, bool metronome)
{
	*self = { .tl = tl, .tempo = math::clamp(tempo, 0.1, 4.0), .metronome = metronome, .range_hi = 127 };
	self.hands[Hand.RIGHT.ordinal] = right;
	self.hands[Hand.LEFT.ordinal] = left;
	self.ghosts.init(mem);
	self.out.init(mem);
	self.hits.init(mem);
	self.errs.init(mem);
	self.wrongs.init(mem);
	self.tries.init(mem);
	foreach (&n : tl.back) self.back_channels |= (ushort)(1 << (n.channel & 15));
	foreach (&e : tl.back_events) self.back_channels |= (ushort)(1 << (e.channel & 15));
}

fn void Session.free(&self)
{
	self.ghosts.free();
	self.out.free();
	self.hits.free();
	self.errs.free();
	self.wrongs.free();
	self.tries.free();
}

fn HandMode Session.hand(&self, Hand h) => self.hands[h.ordinal];
fn bool Session.waiting(&self) => self.hands[0] == WAIT || self.hands[1] == WAIT;
fn bool Session.listening(&self) => self.hands[0] == LISTEN || self.hands[1] == LISTEN;
fn bool Session.running(&self) => self.state == RUNNING;

<* Index of the first chord at or after sec with a key of a waiting hand (tl.chords.len() if none). *>
fn int Session.wait_chord_from(&self, double sec)
{
	if (!self.waiting()) return (int)self.tl.chords.len();
	foreach (i, &c : self.tl.chords)
	{
		if (c.sec < sec - 1e-6) continue;
		if (self.has_wait_key(c)) return (int)i;
	}
	return (int)self.tl.chords.len();
}

<* A chord to play before the run's end. *>
fn bool Session.has_chord(&self) => self.chord < (int)self.tl.chords.len() && self.tl.chords[self.chord].sec < self.end_sec() - 1e-6;

<* D224: where the run ends (song seconds; the piece's end when sec is 0 or past it); before it starts. *>
fn void Session.set_end(&self, double sec) => self.end = sec > 0 && sec < self.tl.length - 1e-6 ? sec : 0;

<* The run ends before the piece does (a segment). *>
fn bool Session.ends_early(&self) => self.end > 0;

<* Where the run ends (song seconds). *>
fn double Session.end_sec(&self) => self.end > 0 ? self.end : self.tl.length;

<* The next chord after index i with a key of a waiting hand. *>
fn int Session.next_wait_chord(&self, int i)
{
	int n = (int)self.tl.chords.len();
	for (int k = i + 1; k < n; k++) if (self.has_wait_key(&self.tl.chords[k])) return k;
	return n;
}

fn bool Session.has_wait_key(&self, WaitChord* c)
{
	for (int k = c.first; k < c.first + c.count; k++) if (self.to_play(&self.tl.keys[k])) return true;
	return false;
}

<* D195: a key the player's keyboard has. *>
fn bool Session.playable(&self, char midi) => midi >= self.range_lo && midi <= self.range_hi;

<* A key of a chord the player plays: a waiting hand's, on the keyboard. *>
fn bool Session.to_play(&self, ChordKey* k) => self.hand(k.hand) == WAIT && self.playable(k.midi);

<* D196: a note mtrain sounds: a listening hand's, or a waiting hand's outside the player's keyboard. *>
fn bool Session.sounds(&self, PlayNote* n)
{
	HandMode m = self.hand(n.hand);
	return m == LISTEN || ((m == WAIT || m == PLAY) && !self.playable(n.midi));
}

<*
 D195: the keys the player's keyboard has (lo..hi); notes outside are played for the player (D196). Takes effect at
 once: what sounds stops, the chord to play is looked for again.
*>
fn void Session.set_range(&self, int lo, int hi, double now)
{
	char l = (char)math::clamp(math::min(lo, hi), 0, 127);
	char h = (char)math::clamp(math::max(lo, hi), 0, 127);
	if (l == self.range_lo && h == self.range_hi) return;
	if (self.running()) self.update(now);
	self.range_lo = l;
	self.range_hi = h;
	foreach (hand : (Hand[2]){ RIGHT, LEFT }) if (self.hand(hand) == WAIT) self.out.push({ now, CHANNEL_OFF, channel_of(hand), 0, 0 });
	self.fresh[..] = false;
	self.chord = self.wait_chord_from(self.pos - 1e-3);
	if (self.tries.len() == 0) self.first_wait = self.chord;
	if (self.running()) self.reschedule(now);
}

<* Where the music has to stop for the player (song seconds), or the end. *>
fn double Session.stop_sec(&self) => self.has_chord() ? self.tl.chords[self.chord].sec : self.end_sec();

<* Opens at song position `at`, not running yet (D158). *>
fn void Session.ready(&self, double now, double at = 0)
{
	self.out.push({ now, SILENCE, 0, 0, 0 });
	self.now = now;
	self.reached = now;
	self.state = READY;
	self.start_pos = math::clamp(at, 0.0, self.tl.length);
	self.pos = self.start_pos;
	self.chord = self.wait_chord_from(self.start_pos);
	self.fresh[..] = false;
	self.ghosts.clear();
	self.judge_reset();
	self.wrongs.clear();
	self.tries.clear();
	self.chord_slip = false;
	self.run_seconds = 0;
	self.practice_seconds = 0;
	self.active_run = 0;
	self.pressed = false;
	self.first_wait = self.chord;
	self.resume_run = -1;
	self.end_run = -1;
}

<* The running time (pauses left out) at audio-clock time `at`, which may be a little off the last update. *>
fn double Session.run_time(&self, double at) => self.run_seconds + (at - self.now);

<* Where the first chord to wait for is (song seconds), or the run's end when there is none. *>
fn double Session.first_wait_sec(&self)
{
	if (self.first_wait >= (int)self.tl.chords.len()) return self.end_sec();
	return math::min(self.tl.chords[self.first_wait].sec, self.end_sec());
}

<* The running time at which the playhead reaches that chord: it goes there in tempo. *>
fn double Session.arrival_run(&self) => (self.first_wait_sec() - self.start_pos) / self.tempo;

<*
 D272: a Wait run's time: from its start to its end, without the stand at the first chord (from reaching it until a
 first key is pressed). So far, while the run goes on.
*>
fn double Session.wait_seconds(&self)
{
	double end = self.end_run >= 0 ? self.end_run : self.run_seconds;
	double arrival = self.arrival_run();
	double stood = 0;
	if (self.resume_run >= 0)
	{
		stood = self.resume_run - arrival;
	}
	else if (self.tries.len() == 0)
	{
		stood = end - arrival;
	}
	return math::max(end - math::max(stood, 0.0), 0.0);
}

<* A first key (or the first chord completed) once the first chord is reached: the time goes on. *>
fn void Session.resume_time(&self, double at)
{
	if (self.resume_run >= 0 || self.tries.len() > 0) return;
	double t = self.run_time(at);
	if (t >= self.arrival_run() - 1e-9) self.resume_run = t;
}

<* Starts (or restarts) at song position `at`, at once (no count-in, D204). *>
fn void Session.start(&self, double now, double at = 0)
{
	self.ready(now, at);
	self.seek_schedule(self.start_pos, now);
	self.state = RUNNING;
	self.anchor(now);
}

fn void Session.anchor(&self, double now)
{
	self.anchor_pos = self.pos;
	self.anchor_now = now;
}

<* Audio-clock time when the song reaches `sec` at the current tempo. *>
fn double Session.when(&self, double sec) => self.anchor_now + (sec - self.anchor_pos) / self.tempo;

<* Restarts the schedule from song position sec. *>
fn void Session.seek_schedule(&self, double sec, double now)
{
	Timeline* tl = self.tl;
	self.next_on = 0;
	while (self.next_on < tl.notes.len() && tl.notes[self.next_on].on < sec) self.next_on++;
	self.next_off = 0;
	while (self.next_off < tl.by_off.len() && tl.notes[tl.by_off[self.next_off]].off < sec) self.next_off++;
	self.next_pedal = 0;
	while (self.next_pedal < tl.pedals.len() && tl.pedals[self.next_pedal].sec < sec) self.next_pedal++;
	// Starting inside a pedalled passage: the pedal goes down again (a pause or a jump let it up).
	if (self.next_pedal > 0 && tl.pedals[self.next_pedal - 1].down) self.push_pedal(now, true);
	// D192: the file's volume, pan and reverb as they are at sec (their defaults when the file has none, so
	// nothing carries over from another piece).
	self.next_control = 0;
	while (self.next_control < tl.controls.len() && tl.controls[self.next_control].sec <= sec) self.next_control++;
	foreach (k, c : score::FILE_CONTROLLERS)
	{
		char v = score::CONTROLLER_DEFAULTS[k];
		for (sz i = 0; i < self.next_control; i++) if (tl.controls[i].controller == c) v = tl.controls[i].value;
		self.push_control(now, c, v);
	}
	self.next_beat = 0;
	while (self.next_beat < tl.beats.len() && tl.beats[self.next_beat].sec < sec - 1e-6) self.next_beat++;
	self.seek_backing(sec, now);
	self.scheduled_to = sec;
}

<* D365: a change of a channel played along, as an Out. *>
fn void Session.push_back_event(&self, double at, BackEventAt* e)
{
	char ch = BACKING_CHANNEL + (e.channel & 15);
	switch (e.kind)
	{
		case PROGRAM: self.out.push({ at, PROGRAM, ch, e.a, e.channel == 9 ? (char)1 : (char)0 });
		case CONTROL: self.out.push({ at, CONTROL, ch, e.a, e.b });
		case BEND: self.out.push({ at, BEND, ch, e.a, e.b });
	}
}

const char[*] BACKING_RESET = { 1, 7, 10, 11, 64, 91 };       // D365: controllers set back where the file has not set them yet
const char[*] BACKING_RESET_TO = { 0, 100, 64, 127, 0, 0 };

<*
 D365: the parts played along from song position sec: their cursors, and each channel's program, controllers and pitch
 bend as the file has them there (defaults where it has not set them yet, so nothing carries over from elsewhere).
*>
fn void Session.seek_backing(&self, double sec, double now)
{
	Timeline* tl = self.tl;
	self.next_back_on = 0;
	while (self.next_back_on < tl.back.len() && tl.back[self.next_back_on].on < sec) self.next_back_on++;
	self.next_back_off = 0;
	while (self.next_back_off < tl.back_by_off.len() && tl.back[tl.back_by_off[self.next_back_off]].off < sec) self.next_back_off++;
	self.next_back_event = 0;
	while (self.next_back_event < tl.back_events.len() && tl.back_events[self.next_back_event].sec <= sec) self.next_back_event++;
	for (char c = 0; c < 16; c++)
	{
		if (!(self.back_channels & (1 << c))) continue;
		char ch = BACKING_CHANNEL + c;
		foreach (k, ctrl : BACKING_RESET) self.out.push({ now, CONTROL, ch, ctrl, BACKING_RESET_TO[k] });
		self.out.push({ now, BEND, ch, 0, 64 });
		// The changes so far, each controller's last one, in the order they came.
		int[128] last_ctrl;
		last_ctrl[..] = -1;
		int last_prog = -1;
		int last_bend = -1;
		int first_prog = -1;
		foreach (i, &e : tl.back_events)
		{
			if (e.channel != c) continue;
			if (e.kind == PROGRAM && first_prog < 0) first_prog = (int)i;
			if (i >= self.next_back_event) continue;
			switch (e.kind)
			{
				case PROGRAM: last_prog = (int)i;
				case CONTROL: last_ctrl[e.a & 127] = (int)i;
				case BEND: last_bend = (int)i;
			}
		}
		int prog = last_prog >= 0 ? last_prog : first_prog;
		if (prog >= 0) self.push_back_event(now, &tl.back_events[prog]);
		foreach (i, &e : tl.back_events)
		{
			if (i >= self.next_back_event) break;
			if (e.channel == c && e.kind == CONTROL && last_ctrl[e.a & 127] == (int)i) self.push_back_event(now, e);
		}
		if (last_bend >= 0) self.push_back_event(now, &tl.back_events[last_bend]);
	}
}

<* D365: the notes of the parts played along stop. *>
fn void Session.backing_off(&self, double now)
{
	for (char c = 0; c < 16; c++)
	{
		if (self.back_channels & (1 << c)) self.out.push({ now, CHANNEL_OFF, BACKING_CHANNEL + c, 0, 0 });
	}
}

fn void Session.pause(&self, double now)
{
	if (!self.running()) return;
	self.update(now);
	self.before_pause = self.state;
	self.state = PAUSED;
	self.out.push({ now, SILENCE, 0, 0, 0 });
}

fn void Session.resume(&self, double now)
{
	if (self.state != PAUSED) return;
	self.state = self.before_pause;
	self.anchor(now);
	self.seek_schedule(math::max(self.pos, self.start_pos), now);
}

<*
 After a change while running (tempo, metronome, hands): what is scheduled but not yet sounding is dropped
 and scheduled again from the current position. Notes already sounding go on and get their new release times
 (never struck again).
*>
fn void Session.reschedule(&self, double now)
{
	self.out.push({ now, CLEAR, 0, 0, 0 });
	self.anchor(now);
	if (self.state != RUNNING) return;
	self.seek_schedule(math::max(self.pos, self.start_pos), now);
}

<* Tempo change (D58 ↑/↓, the control bar): continues from the current position. *>
fn void Session.set_tempo(&self, double tempo, double now)
{
	tempo = math::clamp(tempo, 0.1, 4.0);
	if (tempo == self.tempo) return;
	if (!self.running())
	{
		self.tempo = tempo;
		return;
	}
	self.update(now);
	self.tempo = tempo;
	self.reschedule(now);
}

fn void Session.set_metronome(&self, bool on, double now)
{
	if (on == self.metronome) return;
	if (self.running()) self.update(now);
	self.metronome = on;
	if (self.running()) self.reschedule(now);
}

<* D157: changes how a hand is played; takes effect at once. *>
fn void Session.set_hand(&self, Hand h, HandMode m, double now)
{
	if (self.hand(h) == m) return;
	if (self.running()) self.update(now);
	bool was_sounding = self.hand(h) != MUTED; // a waiting hand's channel sounds the notes outside the keyboard (D196)
	self.hands[h.ordinal] = m;
	if (was_sounding) self.out.push({ now, CHANNEL_OFF, channel_of(h), 0, 0 });
	self.fresh[..] = false;
	self.chord = self.wait_chord_from(self.pos - 1e-3);
	if (self.running()) self.reschedule(now);
}

<* Jumps to song position sec (the control bar's position); keeps running or paused. *>
fn void Session.seek(&self, double sec, double now)
{
	sec = math::clamp(sec, 0.0, self.tl.length);
	self.out.push({ now, SILENCE, 0, 0, 0 });
	self.pos = sec;
	self.start_pos = sec;
	self.chord = self.wait_chord_from(sec);
	self.fresh[..] = false;
	self.ghosts.clear();
	if (self.state == FINISHED) self.state = PAUSED;
	self.anchor(now);
	self.seek_schedule(sec, now);
}

<* Advances to audio-clock time now. *>
fn void Session.update(&self, double now)
{
	double dt = math::max(now - self.now, 0.0);
	self.now = now;
	for (sz i = self.ghosts.len(); i > 0; i--)
	{
		if (now - self.ghosts[i - 1].born > GHOST_SECONDS) self.ghosts.remove_at(i - 1);
	}
	switch (self.state)
	{
		case READY:
		case PAUSED:
		case FINISHED:
			return;
		case RUNNING:
			self.run_seconds += dt;
			double p = self.anchor_pos + (now - self.anchor_now) * self.tempo;
			if (self.waiting() && p >= self.stop_sec() && self.has_chord())
			{
				// D140: stopped at the player's chord; the clock starts again when it is complete.
				if (self.anchor_pos < self.stop_sec()) self.reached = self.when(self.stop_sec());
				self.pos = self.stop_sec();
				self.anchor(now);
			}
			else
			{
				self.pos = p;
			}
			self.count_practice(dt);
			self.schedule(now);
			if (self.scored()) self.judge_misses(now);
			// A segment ends at its end; the piece a moment after its last bar.
			if (self.pos >= (self.ends_early() ? self.end : self.tl.length + 0.3))
			{
				// D272: the time ends where the playhead passed the end.
				if (self.waiting()) self.end_run = self.run_seconds - math::max(self.pos - self.end_sec(), 0.0) / self.tempo;
				self.finish(now);
			}
	}
}

<*
 D277: the last dt seconds of running count as playtime, except waiting at a chord for longer than PRACTICE_IDLE
 since the music got there or since the last key.
*>
fn void Session.count_practice(&self, double dt)
{
	bool standing = self.waiting() && self.has_chord() && self.pos >= self.stop_sec() - 1e-9;
	if (!standing)
	{
		self.practice_seconds += dt;
		self.active_run = self.run_seconds;
		return;
	}
	self.practice_seconds += math::clamp(self.active_run + PRACTICE_IDLE - (self.run_seconds - dt), 0.0, dt);
}

<*
 The run's end: at the piece's end what still sounds lets go when the recording says (releases and the pedal after
 the last bar); at a segment's end it stops there (the pedal goes up, the score's notes end).
*>
fn void Session.finish(&self, double now)
{
	if (self.scored()) self.judge_misses(now, true);
	if (self.ends_early())
	{
		self.push_pedal(now, false);
		foreach (h : (Hand[2]){ RIGHT, LEFT }) self.out.push({ now, CHANNEL_OFF, channel_of(h), 0, 0 });
		self.backing_off(now);
	}
	else
	{
		self.schedule(now, 1e30);
	}
	self.state = FINISHED;
}

<*
 Queues notes of listening hands, pedal and clicks due before now + LOOKAHEAD (never past the player's next chord),
 or before `until` when given. Releases go first, then the pedal, then new notes: the audio thread applies what is
 due at the same frame in this order, so a key released and struck again at once sounds again.
*>
fn void Session.schedule(&self, double now, double until = -1)
{
	Timeline* tl = self.tl;
	if (until < 0)
	{
		until = self.anchor_pos + (now + LOOKAHEAD - self.anchor_now) * self.tempo;
		if (self.waiting() && self.has_chord()) until = math::min(until, self.stop_sec());
		if (self.ends_early()) until = math::min(until, self.end);
	}
	if (until <= self.scheduled_to) return;
	while (self.next_off < tl.by_off.len() && tl.notes[tl.by_off[self.next_off]].off < until)
	{
		PlayNote* n = &tl.notes[tl.by_off[self.next_off++]];
		if (!self.sounds(n)) continue;
		self.out.push({ self.when(n.off), NOTE_OFF, channel_of(n.hand), n.midi, 0 });
	}
	while (self.next_pedal < tl.pedals.len() && tl.pedals[self.next_pedal].sec < until)
	{
		PedalAt* p = &tl.pedals[self.next_pedal++];
		self.push_pedal(self.when(p.sec), p.down);
	}
	while (self.next_control < tl.controls.len() && tl.controls[self.next_control].sec < until)
	{
		ControlAt* c = &tl.controls[self.next_control++];
		self.push_control(self.when(c.sec), c.controller, c.value);
	}
	// D365: the parts played along: releases, their channels' changes, then new notes, as for the hands.
	while (self.next_back_off < tl.back_by_off.len() && tl.back[tl.back_by_off[self.next_back_off]].off < until)
	{
		BackNote* n = &tl.back[tl.back_by_off[self.next_back_off++]];
		self.out.push({ self.when(n.off), NOTE_OFF, BACKING_CHANNEL + n.channel, n.midi, 0 });
	}
	while (self.next_back_event < tl.back_events.len() && tl.back_events[self.next_back_event].sec < until)
	{
		BackEventAt* e = &tl.back_events[self.next_back_event++];
		self.push_back_event(self.when(e.sec), e);
	}
	while (self.next_on < tl.notes.len() && tl.notes[self.next_on].on < until)
	{
		PlayNote* n = &tl.notes[self.next_on++];
		if (!self.sounds(n)) continue;
		self.out.push({ self.when(n.on), NOTE_ON, channel_of(n.hand), n.midi, n.velocity });
	}
	while (self.next_back_on < tl.back.len() && tl.back[self.next_back_on].on < until)
	{
		BackNote* n = &tl.back[self.next_back_on++];
		self.out.push({ self.when(n.on), NOTE_ON, BACKING_CHANNEL + n.channel, n.midi, n.velocity });
	}
	if (self.metronome)
	{
		while (self.next_beat < tl.beats.len() && tl.beats[self.next_beat].sec < until)
		{
			BeatAt* b = &tl.beats[self.next_beat++];
			if (b.sec >= self.start_pos - 1e-6) self.out.push({ self.when(b.sec), CLICK, 0, b.downbeat ? (char)1 : (char)0, 0 });
		}
	}
	self.scheduled_to = until;
}

<* The sustain pedal on the channels of the hands that are not muted (a waiting hand's channel sounds the notes
   outside the player's keyboard, D196). *>
fn void Session.push_pedal(&self, double at, bool down)
{
	foreach (h : (Hand[2]){ RIGHT, LEFT })
	{
		if (self.hand(h) != MUTED) self.out.push({ at, PEDAL, channel_of(h), down ? (char)1 : (char)0, 0 });
	}
}

<* A controller change on the channels of the listening hands (D192). *>
fn void Session.push_control(&self, double at, char controller, char value)
{
	foreach (h : (Hand[2]){ RIGHT, LEFT })
	{
		if (self.hand(h) != MUTED) self.out.push({ at, CONTROL, channel_of(h), controller, value });
	}
}

<* A key of the current chord that the player has to press. *>
fn bool Session.in_chord(&self, char midi)
{
	WaitChord* c = self.current_chord();
	if (!c) return false;
	for (int k = c.first; k < c.first + c.count; k++)
	{
		if (self.tl.keys[k].midi == midi && self.to_play(&self.tl.keys[k])) return true;
	}
	return false;
}

<* A key pressed on the player's keyboard (not bound to an action, D114). *>
fn void Session.key_down(&self, char midi, double now)
{
	if (midi >= 128) return;
	self.down[midi] = true;
	self.pressed_at[midi] = now;
	if (self.running())
	{
		self.pressed = true;
		self.active_run = self.run_time(now);
	}
	if (self.scored() && self.running())
	{
		self.judge_press(midi, now);
		return;
	}
	if (!self.waiting() || !self.running()) return;
	self.resume_time(now); // D272: any key, right or wrong
	if (!self.in_chord(midi))
	{
		if (self.held_by_score(midi)) return;
		self.add_ghost(midi, now);
		// D257: the chord isn't right on the first try any more.
		WaitChord* c = self.current_chord();
		self.wrongs.push({ c ? c.tick : self.tl.tick_at(math::max(self.pos, 0.0)), midi, now });
		self.chord_slip = true;
		return;
	}
	self.fresh[midi] = true;
	self.try_complete(now);
}

fn void Session.key_up(&self, char midi, double now = 0)
{
	if (midi >= 128) return;
	self.down[midi] = false;
	self.fresh[midi] = false;
	self.wrong_down[midi] = false;
	// Releasing a wrong key (or the previous chord, played legato) can complete the chord.
	if (self.waiting() && self.running()) self.try_complete(now > 0 ? now : self.now);
}

<* A key the score still holds at the current chord (from an earlier note of a waiting hand). *>
fn bool Session.held_by_score(&self, char midi)
{
	WaitChord* c = self.current_chord();
	if (!c) return false;
	for (int k = c.held_first; k < c.held_first + c.held_count; k++)
	{
		if (self.tl.held[k].midi == midi && self.hand(self.tl.held[k].hand) == WAIT) return true;
	}
	return false;
}

<* D160: complete when every key is down and freshly struck, all within CHORD_WINDOW, and nothing wrong is down. *>
fn void Session.try_complete(&self, double now)
{
	WaitChord* c = self.current_chord();
	if (!c) return;
	double first = 1e18;
	double last = -1e18;
	for (int k = c.first; k < c.first + c.count; k++)
	{
		if (!self.to_play(&self.tl.keys[k])) continue;
		char m = self.tl.keys[k].midi;
		if (!self.down[m] || !self.fresh[m]) return;
		first = math::min(first, self.pressed_at[m]);
		last = math::max(last, self.pressed_at[m]);
	}
	if (last - first > CHORD_WINDOW && !c.rolled) return; // D162: an arpeggio may be rolled
	for (int m = 0; m < 128; m++)
	{
		if (self.down[m] && !self.in_chord((char)m) && !self.held_by_score((char)m)) return;
	}
	// Complete. The music runs on from the chord (D140).
	self.resume_time(now);
	self.tries.push({ c.tick, !self.chord_slip });
	self.chord_slip = false;
	double at = c.sec;
	self.chord = self.next_wait_chord(self.chord);
	self.fresh[..] = false;
	// Stopped at it: the clock starts again now. Completed early: the music just goes on.
	// (Never from before it got there: a press stamped a moment earlier than its arrival counts from the arrival.)
	if (self.state == RUNNING && self.pos >= at - 1e-6)
	{
		double arrival = self.anchor_pos < at ? self.when(at) : self.reached;
		self.anchor(math::max(now, arrival));
	}
}

fn void Session.add_ghost(&self, char midi, double now)
{
	// With nothing to go by: middle C and up on the upper staff.
	Ghost g = { .midi = midi, .born = now, .hand = midi >= 60 ? Hand.RIGHT : Hand.LEFT, .note = -1 };
	WaitChord* c = self.current_chord();
	if (c)
	{
		g.tick = c.tick;
		int best = 128;
		for (int k = c.first; k < c.first + c.count; k++)
		{
			ChordKey* key = &self.tl.keys[k];
			int d = math::abs((int)key.midi - (int)midi);
			if (self.to_play(key) && d < best)
			{
				best = d;
				g.hand = key.hand;
				g.note = key.note;
			}
		}
	}
	else
	{
		g.tick = self.tl.tick_at(math::max(self.pos, 0.0));
		Target* t = self.scored() ? self.nearest_target(midi, self.song_at(now)) : null;
		if (t)
		{
			g.hand = t.hand;
			g.note = t.note;
		}
	}
	self.ghosts.push(g);
}

<*
 The judged note a wrong press at song second `song` was most likely meant for: of those within GHOST_NEAR the closest
 in pitch (then in time); with none that near, the closest in time. Null when nothing is judged.
*>
fn Target* Session.nearest_target(&self, char midi, double song)
{
	Target* best = null;
	bool best_near = false;
	int best_pitch = 0;
	double best_time = 0;
	foreach (&t : self.tl.targets)
	{
		if (!self.judges(t)) continue;
		double time = math::abs(t.sec - song) / self.tempo;
		bool near = time <= GHOST_NEAR;
		int pitch = math::abs((int)t.midi - (int)midi);
		bool better = !best || (near && !best_near);
		if (!better && near == best_near)
		{
			better = near ? (pitch < best_pitch || (pitch == best_pitch && time < best_time)) : time < best_time;
		}
		if (!better) continue;
		best = t;
		best_near = near;
		best_pitch = pitch;
		best_time = time;
	}
	return best;
}

<* The chord the player has to play next, or null. *>
fn WaitChord* Session.current_chord(&self) => self.waiting() && self.has_chord() ? &self.tl.chords[self.chord] : null;

<* Play tick at the playhead. *>
fn long Session.tick(&self) => self.tl.tick_at(math::max(self.pos, 0.0));

<* The same between two ticks: for drawing where the music is. *>
fn double Session.tick_pos(&self) => self.tl.tick_pos_at(math::max(self.pos, 0.0));

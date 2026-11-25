// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 One run through a piece (M2 step 2). Each hand is waited for, played for you, or muted (D157):

 - No hand waits: the piece runs in tempo; Listen hands sound (Listen mode).
 - Hands wait, none listens: the music stops at the next chord of the waiting hands until all its keys are down,
   struck together (within CHORD_WINDOW) since the previous chord, with no other key down except keys the score
   still holds (D160; a wrong key blocks until released), then glides on (D129).
 - One hand waits, the other listens: after you complete a chord the music runs on in tempo, playing the other
   hand, and stops at your next chord (D140).

 A loop (D12, step 5) repeats a stretch: in tempo each pass starts again with a count-in; when only waiting, the
 chord after the loop's last one is the loop's first again.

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
const double GLIDE_RATE = 14;       // Wait mode: 1/s, exponential glide to the next chord
const double CHORD_WINDOW = 0.12;   // D160: a chord's keys must be struck within this many seconds of each other
// Score playback channels on the synth: above MIDI's 16, so nothing played live (it keeps its own channel, 0-15)
// can ever stop, bend or detune what the score plays.
const char CHANNEL_RIGHT = 16;
const char CHANNEL_LEFT = 17;

enum HandMode : char (String key)
{
	WAIT { "wait" },
	LISTEN { "listen" },
	MUTED { "muted" },
}

enum RunState : char
{
	READY,    // opened, not started yet (D158)
	COUNT_IN,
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
	Hand hand;      // staff it is drawn on (the hand of the nearest chord key)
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
	double scheduled_to;   // song seconds scheduled so far
	int count_in_beats;
	double count_in_beat;  // seconds per count-in beat (song seconds)
	// Loop (D12)
	bool loop;
	double loop_start;     // song seconds
	double loop_end;
	List{Out} out;
}

fn void Session.init(&self, Timeline* tl, HandMode right, HandMode left, double tempo, bool metronome)
{
	*self = { .tl = tl, .tempo = math::clamp(tempo, 0.1, 4.0), .metronome = metronome, .range_hi = 127 };
	self.hands[Hand.RIGHT.ordinal] = right;
	self.hands[Hand.LEFT.ordinal] = left;
	self.ghosts.init(mem);
	self.out.init(mem);
}

fn void Session.free(&self)
{
	self.ghosts.free();
	self.out.free();
}

fn HandMode Session.hand(&self, Hand h) => self.hands[h.ordinal];
fn bool Session.waiting(&self) => self.hands[0] == WAIT || self.hands[1] == WAIT;
fn bool Session.listening(&self) => self.hands[0] == LISTEN || self.hands[1] == LISTEN;
<* The music moves in tempo (anything but pure waiting). *>
fn bool Session.in_tempo(&self) => self.listening() || !self.waiting();
fn bool Session.running(&self) => self.state == RUNNING || self.state == COUNT_IN;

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
fn bool Session.sounds(&self, PlayNote* n) => self.hand(n.hand) == LISTEN || (self.hand(n.hand) == WAIT && !self.playable(n.midi));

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
	if (self.running()) self.reschedule(now);
}

<* Loops [start, end) (song seconds); takes effect at once (a run past the end starts the next pass). *>
fn void Session.set_loop(&self, bool on, double start, double end, double now)
{
	if (self.running()) self.update(now);
	self.loop = on && end > start;
	self.loop_start = start;
	self.loop_end = end;
	if (!self.running()) return;
	if (self.loop && (self.pos >= end || self.pos < start - 1e-6))
	{
		self.start(now, start);
		return;
	}
	self.reschedule(now);
	self.wrap_chord();
}

<* With a loop, waiting: past the loop's last chord comes its first one again. *>
fn void Session.wrap_chord(&self)
{
	if (!self.loop || !self.waiting()) return;
	int n = (int)self.tl.chords.len();
	if (self.chord < n && self.tl.chords[self.chord].sec < self.loop_end - 1e-6) return;
	if (self.in_tempo()) return; // runs on to the loop's end and starts the next pass with a count-in
	self.chord = self.wait_chord_from(self.loop_start);
	self.pos = self.loop_start;
	self.fresh[..] = false;
}

<* Where the music has to stop for the player (song seconds), or the end. *>
fn double Session.stop_sec(&self) => self.chord < (int)self.tl.chords.len() ? self.tl.chords[self.chord].sec : self.tl.length;

<* Opens at song position `at`, not running yet (D158). *>
fn void Session.ready(&self, double now, double at = 0)
{
	self.out.push({ now, SILENCE, 0, 0, 0 });
	self.now = now;
	self.state = READY;
	self.start_pos = math::clamp(at, 0.0, self.tl.length);
	self.pos = self.start_pos;
	self.chord = self.wait_chord_from(self.start_pos);
	self.fresh[..] = false;
	self.ghosts.clear();
}

<* Starts (or restarts) at song position `at`; with a count-in when the music runs in tempo (unless count_in is off). *>
fn void Session.start(&self, double now, double at = 0, bool count_in = true)
{
	self.ready(now, at);
	self.seek_schedule(self.start_pos, now);
	if (!self.in_tempo() || !count_in)
	{
		self.state = RUNNING;
		self.anchor(now);
		return;
	}
	// One bar of count-in at the starting bar's tempo (D20).
	Bar* bar = &self.tl.bars[self.tl.bar_at(self.tl.tick_at(self.start_pos))];
	self.count_in_beats = math::max(bar.beats, 1);
	self.count_in_beat = bar.beat_sec > 0 ? bar.beat_sec : 0.5;
	self.state = COUNT_IN;
	self.pos = self.start_pos - self.count_in_beats * self.count_in_beat;
	self.anchor(now);
	for (int i = 0; i < self.count_in_beats; i++)
	{
		self.out.push({ self.when(self.pos + i * self.count_in_beat), CLICK, 0, i == 0 ? (char)1 : (char)0, 0 });
	}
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
	self.scheduled_to = sec;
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
	if (self.state == COUNT_IN)
	{
		self.start(now, self.start_pos);
		return;
	}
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
	if (self.state == COUNT_IN)
	{
		self.start(now, self.start_pos);
		return;
	}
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
	if (self.state == COUNT_IN && !self.in_tempo())
	{
		self.state = RUNNING;
		self.pos = self.start_pos;
	}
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
	if (self.state == COUNT_IN) self.state = RUNNING;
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
		case COUNT_IN:
			self.pos = self.anchor_pos + (now - self.anchor_now) * self.tempo;
			if (self.pos >= self.start_pos) self.state = RUNNING;
			self.schedule(now);
			if (self.loop && self.pos >= self.loop_end) self.start(now, self.loop_start);
		case RUNNING:
			if (!self.in_tempo())
			{
				// Pure waiting: glide to the next chord (D129).
				double target = self.stop_sec();
				double k = 1 - math::exp(-GLIDE_RATE * dt);
				self.pos += (target - self.pos) * k;
				if (math::abs(target - self.pos) < 1e-4) self.pos = target;
				self.play_auto(now);
				if (self.chord >= (int)self.tl.chords.len() && self.pos >= self.tl.length - 1e-3)
				{
					self.play_auto(now, true);
					self.state = FINISHED;
				}
				return;
			}
			double p = self.anchor_pos + (now - self.anchor_now) * self.tempo;
			if (self.waiting() && p >= self.stop_sec() && self.chord < (int)self.tl.chords.len())
			{
				// D140: stopped at the player's chord; the clock starts again when it is complete.
				self.pos = self.stop_sec();
				self.anchor(now);
			}
			else
			{
				self.pos = p;
			}
			if (self.loop && self.pos >= self.loop_end - 1e-9)
			{
				// The next pass, with a count-in (D12).
				self.start(now, self.loop_start);
				return;
			}
			self.schedule(now);
			if (self.pos >= self.tl.length + 0.3)
			{
				// What still sounds lets go when the recording says (releases and the pedal after the last bar).
				self.schedule(now, 1e30);
				self.state = FINISHED;
			}
	}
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
		if (self.waiting() && self.chord < (int)tl.chords.len()) until = math::min(until, self.stop_sec());
		if (self.loop && self.state == RUNNING) until = math::min(until, self.loop_end);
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
	while (self.next_on < tl.notes.len() && tl.notes[self.next_on].on < until)
	{
		PlayNote* n = &tl.notes[self.next_on++];
		if (!self.sounds(n)) continue;
		self.out.push({ self.when(n.on), NOTE_ON, channel_of(n.hand), n.midi, n.velocity });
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

<*
 Pure waiting (D196): the notes mtrain plays for a waiting hand (outside the player's keyboard) sound as the playhead
 glides past them; those at the chord the player has to play wait for it. flush: everything left lets go (the end).
*>
fn void Session.play_auto(&self, double now, bool flush = false)
{
	Timeline* tl = self.tl;
	double upto = flush ? 1e30 : self.pos + 1e-6;
	double stop = flush ? 1e30 : self.stop_sec() - 1e-6;
	// Releases and strikes in time order (a release first when they coincide), all at once now.
	while (true)
	{
		bool has_off = self.next_off < tl.by_off.len() && tl.notes[tl.by_off[self.next_off]].off <= upto;
		bool has_on = !flush && self.next_on < tl.notes.len() && tl.notes[self.next_on].on <= upto && tl.notes[self.next_on].on < stop;
		if (!has_off && !has_on) break;
		if (has_off && (!has_on || tl.notes[tl.by_off[self.next_off]].off <= tl.notes[self.next_on].on))
		{
			PlayNote* n = &tl.notes[tl.by_off[self.next_off++]];
			if (self.sounds(n)) self.out.push({ now, NOTE_OFF, channel_of(n.hand), n.midi, 0 });
			continue;
		}
		PlayNote* n = &tl.notes[self.next_on++];
		if (self.sounds(n)) self.out.push({ now, NOTE_ON, channel_of(n.hand), n.midi, n.velocity });
	}
	while (self.next_pedal < tl.pedals.len() && tl.pedals[self.next_pedal].sec <= upto)
	{
		PedalAt* p = &tl.pedals[self.next_pedal++];
		self.push_pedal(now, p.down);
	}
	while (self.next_control < tl.controls.len() && tl.controls[self.next_control].sec <= upto)
	{
		ControlAt* c = &tl.controls[self.next_control++];
		self.push_control(now, c.controller, c.value);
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
	if (!self.waiting() || !self.running()) return;
	if (!self.in_chord(midi))
	{
		if (!self.held_by_score(midi)) self.add_ghost(midi, now);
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
	// Complete. Glide on (D129), or run on in tempo from the chord (D140).
	double at = c.sec;
	self.chord = self.next_wait_chord(self.chord);
	self.fresh[..] = false;
	self.wrap_chord();
	// Stopped at it: the clock starts again now. Completed early: the music just goes on.
	if (self.in_tempo() && self.state == RUNNING && self.pos >= at - 1e-6) self.anchor(now);
}

fn void Session.add_ghost(&self, char midi, double now)
{
	long tick;
	Hand hand = midi >= 60 ? Hand.RIGHT : Hand.LEFT;
	WaitChord* c = self.current_chord();
	if (c)
	{
		tick = c.tick;
		int best = 128;
		for (int k = c.first; k < c.first + c.count; k++)
		{
			int d = math::abs((int)self.tl.keys[k].midi - (int)midi);
			if (d < best)
			{
				best = d;
				hand = self.tl.keys[k].hand;
			}
		}
	}
	else
	{
		tick = self.tl.tick_at(self.pos);
	}
	self.ghosts.push({ midi, tick, now, hand });
}

<* The chord the player has to play next, or null. *>
fn WaitChord* Session.current_chord(&self) => self.waiting() && self.chord < (int)self.tl.chords.len() ? &self.tl.chords[self.chord] : null;

<* Play tick at the playhead. *>
fn long Session.tick(&self) => self.tl.tick_at(math::max(self.pos, 0.0));

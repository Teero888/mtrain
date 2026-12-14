// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The play screen: a run (D224) of the piece set up in song select (D240, song_setup.c3): the engraved bars to play
 scrolling under a fixed playhead (D129), only they are shown, the first one starting like a new line (D242, D246);
 each hand waited for, played for you or muted (D157; D28/D160 waiting, D140 in tempo after your chord), the chord to
 play highlighted pink/blue (D130), wrong notes as fading red ghosts (D131), a keyboard strip in the hand colours
 (D159), the metronome (D20; no count-in, D204), how far into the piece in large at the top right (D237, D238).

 A run starts after a short silent lead-in (D242) and plays its bars once without interruptions (D226): only the
 keyboard strip, the piano and metronome volumes, the metronome and the sheet size can change, in a reduced bar at
 the top edge that Enter also opens (D228, D229, D212-D215). Esc pauses (Continue / Retry / Quit, D227); while paused
 (and after the run) a click on a symbol explains it (D243, play_info.c3). Holding R retries (D234), Space does
 nothing (D235). After the run Retry or Back; Back and Quit return to song select (D231).
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::score, mtrain::importer, mtrain::library, mtrain::i18n, mtrain::help;
import mtrain::play, mtrain::audio, mtrain::bind, mtrain::store, mtrain::store::paths, mtrain::midi;
import std::io, std::math, std::time::clock, std::collections::list;

enum PlayPanel : char
{
	NONE,
	PAUSE,    // D139, D227
	FINISHED, // the end of a run that isn't rated (only Listen / Muted hands)
	RESULTS,  // D79: the results screen (play_results.c3)
}

const float BAR_TRIGGER = 48;  // D229: the run's bar opens when the mouse is this close to the top
const float BAR_LINGER = 0.6;  // seconds it stays after the mouse leaves
const double RETRY_HOLD = 0.5; // D234: seconds R is held to retry
const double LEAD_IN = 1.5;    // D242: seconds the sheet stands still before the music starts
const String RUN_BAR_FIRST = "###run-keyboard";

struct PlayScreen
{
	bool loaded;
	String source;   // file being played (or set up in song select), owned
	String dir;      // its library folder ("" when not from the library), owned
	String hash;     // its library hash ("" when not from the library), owned: the key of its history (D221)
	String error;    // owned
	Score score;
	Engraving eng;
	Timeline tl;
	Session ses;
	bool has_session;
	PlayPanel panel;
	bool leading;    // D242: the lead-in before the music starts ...
	double lead_until; // ... until then (UI clock)
	Engraving head;  // D246: the line start in front of a segment's first bar
	bool has_head;
	int[] target_head; // D219: each judged note's notehead in eng.heads (-1 none), owned (play_judge.c3)
	RunResult result;  // D79: the last rated run, summed up (play_results.c3)
	bool had_best;     // D79: there was a personal best with its key (D258) ...
	float prev_best;   // ... with this accuracy (%)
	bool practice_logged; // D222: this run's line is in practice.csv
	// Setup, remembered per piece (D137/D158)
	HandMode[2] hands;
	float tempo_pct;
	bool metronome;
	bool rubato;
	int key_lo;      // keyboard strip range
	int key_hi;
	// The run's bar (D229)
	float bar_open;      // the run's bar: 0 hidden .. 1 shown (animated)
	bool bar_touch;      // touch screens: a tap at the top edge opened it; it stays until a tap below it
	double bar_until;    // stays open until then (seconds, UI clock)
	bool bar_keys;       // D212: opened with Enter: stays open, its controls take the menu keys, until Esc (D215)
	bool retry_held;     // D234: R went down during the run ...
	double retry_since;  // ... at this time (UI clock)
	// A click on the sheet while paused (D243)
	bool dragging;       // the left button went down on the sheet (a drag once it moves, else a click, D178)
	bool drag_moved;
	float drag_mx;
	float drag_my;
	int press_item;      // the symbol under the press (-1 none)
	// Symbol info (D178-D186, play_info.c3)
	SymbolInfo info;
	bool info_open;
	int info_item;       // the clicked item (index into eng.items)
	List{sz} info_parts; // the items of its symbol, highlighted
	bool info_place;     // work out the glide for a newly opened symbol
	float info_shift;    // D183: the view moved left by this much (logical px), animated
	float info_shift_target;
	float info_anim;     // the panel sliding in, 0..1
	// Practice (step 5, play_practice.c3)
	bool practice;       // the lists below are initialised
	int seg_a;           // D224: the bars to play, first and last in playing order (-1: none, the whole piece)
	int seg_b;
	List{Segment} segments;
	int segment;         // the active segment (-1 none)
	bool marking;        // D170: right-dragging across bars
	bool mark_moved;     // D193: it moved (a right click without moving clears the marks instead)
	float mark_mx;
	float mark_my;
	int mark_from;
	int mark_a;          // the range being marked or dragged
	int mark_b;
	int edge_drag;       // dragging the marked range's start (1) or end (2) edge
	DString seg_name;    // the active segment's name being edited
	// Song select's setup (song_setup.c3)
	float preview_x;     // the sheet preview's left edge (engraving x)
	float preview_w;     // ... and its width (staff spaces, as last drawn)
	bool preview_drag;   // dragging it (D245)
	bool preview_follow; // gliding to the preview's line
	bool preview_moved;  // the press on it has moved: a drag, not a click (D319)
	bool preview_manual; // D317: scrolled or dragged by hand: it no longer follows the preview playing
	float preview_drag_mx;
	float preview_drag_x;
	DString from_text;   // D241: the "from bar" / "to bar" fields
	DString to_text;
	Timeline[2] original; // D265: timelines by rubato (off, on) for past runs' original lengths, built when needed
	bool[2] has_original;
}

fn void PlayScreen.free(&self)
{
	if (self.has_session) self.ses.free();
	if (self.has_head) self.head.free();
	if (self.target_head.ptr) free(self.target_head);
	self.result.free();
	foreach (i, has : self.has_original) if (has) self.original[i].free();
	if (self.loaded)
	{
		self.tl.free();
		self.eng.free();
		self.score.free();
	}
	foreach (s : (String[*]){ self.source, self.dir, self.error, self.hash }) if (s.ptr) free(s);
	self.info.free();
	self.info_parts.free();
	self.practice_free();
	*self = {};
}

<* Audio-clock seconds (D46), the song's time base: at the time this frame is drawn for (FrameClock), or now before the first frame. *>
fn double App.play_now(&self)
{
	long t = self.frame_ns ?: (long)clock::now();
	if (self.audio && self.audio.clock.sample_rate > 0) return self.audio.clock.frames_at(t) / (double)self.audio.clock.sample_rate;
	return (double)t / 1e9;
}

<*
 Loads a piece for setting up and playing (D240): its score (taken over), engraving, timeline, setup and segments
 from piece.ini. dir: its library folder or "".
*>
fn void App.play_load_score(&self, Score score, String path, String dir)
{
	self.play_stop_sound();
	PlayScreen* p = &self.play_screen;
	self.play_log_practice(); // a run dropped for another piece (files dropped on the window)
	p.free();
	p.practice_init();
	p.info_parts.init(mem);
	p.source = path.copy(mem);
	p.dir = dir.copy(mem);
	p.hash = "".copy(mem);
	foreach (&e : self.library.entries)
	{
		if (!dir.len || e.dir != dir) continue;
		free(p.hash);
		p.hash = e.hash.copy(mem);
	}
	p.hands = { WAIT, WAIT };
	p.tempo_pct = 100;
	p.score = score;
	p.loaded = true;
	engrave::engrave(&p.eng, &p.score, { .measure_numbers = true, .hide_fingering = !self.settings.show_fingering });
	p.score.pitch_range(&p.key_lo, &p.key_hi);
	// D18: the keyboard fits the piece, whole octaves from C to B, at least three.
	p.key_lo = math::max(21, p.key_lo / 12 * 12);
	p.key_hi = math::min(108, p.key_hi / 12 * 12 + 11);
	while (p.key_hi - p.key_lo < 35)
	{
		if (p.key_lo > 21) p.key_lo = math::max(21, p.key_lo - 12);
		if (p.key_hi - p.key_lo < 35 && p.key_hi < 108) p.key_hi = math::min(108, p.key_hi + 12);
		if (p.key_lo == 21 && p.key_hi == 108) break;
	}
	self.play_load_options();
	p.tl.build(&p.score, p.rubato);
	self.play_load_options(true);
	self.setup_reveal_bars();
	// D365: the parts played along take their instruments from a General MIDI SoundFont.
	if (self.audio && p.score.has_backing()) self.audio.want_gm();
}

<* D365: what each part of the piece loaded does as the switches show it: the parts it is being read again with, if so (temp memory). *>
fn PartMode[] App.shown_part_modes(&self)
{
	Part[] parts = self.play_screen.score.parts.array_view();
	PartMode[] modes = mem::temp_array(PartMode, parts.len);
	foreach (i, &q : parts) modes[i] = q.mode;
	if (self.songs.parts_gen)
	{
		PartMode[] pending = importer::parse_part_modes(self.songs.parts_pending);
		if (pending.len == parts.len) modes[..] = pending[..];
	}
	return modes;
}

<* D365: what the parts of a library piece do, as the profile's setup of it has them ("": the defaults). Temp memory. *>
fn String App.piece_parts_setup(&self, String hash)
{
	if (!hash.len || !self.profile_dir.len) return "";
	IniDoc doc = store::load_piece_doc(self.profile_dir, hash);
	defer doc.free();
	return (doc.get("parts", "modes") ?? "").tcopy();
}

<*
 D365: what a part of the piece does (in the setup). The piece is read again with it; the rest of the setup stays.
 One part is always played, and a drum part only in a file without other parts.
*>
fn void App.play_set_part(&self, int index, PartMode m)
{
	PlayScreen* p = &self.play_screen;
	SongSelect* ss = &self.songs;
	if (self.screen == PLAY || !p.loaded || index < 0 || index >= (int)p.score.parts.len()) return;
	Part[] parts = p.score.parts.array_view();
	// What the switches show: a change while the piece is still being read again goes on from there.
	PartMode[] modes = self.shown_part_modes();
	if (modes[index] == m) return;
	if (m == PLAY && !importer::part_playable(parts, index)) return;
	if (modes[index] == PLAY)
	{
		int played = 0;
		foreach (q : modes) if (q == PLAY) played++;
		if (played <= 1) return;
	}
	modes[index] = m;
	DString text;
	text.tinit();
	foreach (i, q : modes)
	{
		if (i) text.append(",");
		text.append(q.key);
	}
	String setup = text.str_view();
	// Read again in the background (switching must not stall the screen); at once without the loader.
	if (ss.loader.started)
	{
		ss.cancel_parts();
		ss.parts_pending = setup.copy(mem);
		ss.parts_gen = ss.loader.request(p.source, setup);
		return;
	}
	Score s;
	if (catch err = importer::import_file(&s, p.source, setup))
	{
		s.free();
		io::eprintfn("reading %s again failed: %s", p.source, err);
		return;
	}
	self.play_apply_parts(s);
}

<* D365: the piece read again with other parts takes the place of the one loaded; the rest of the setup stays. *>
fn void App.play_apply_parts(&self, Score s)
{
	PlayScreen* p = &self.play_screen;
	self.play_save_options(); // the hands, tempo and bars come back from it
	float preview_x = p.preview_x;
	bool manual = p.preview_manual;
	double at = self.songs.has_session ? self.songs.ses.pos : -1;
	self.songs_stop_preview();
	self.play_load_score(s, p.source.tcopy(), p.dir.tcopy());
	p.preview_x = preview_x;
	self.play_save_options(); // ... and now the parts
	self.songs_restart_preview(at);
	p.preview_manual = manual;
}

<* Reads and loads a piece (see play_load_score); false (with p.error set) if it can't be read. *>
fn bool App.play_load(&self, String path, String dir)
{
	PlayScreen* p = &self.play_screen;
	Score score;
	String hash = "";
	foreach (&e : self.library.entries) if (dir.len && e.dir == dir) hash = e.hash;
	if (catch err = importer::import_file(&score, path, self.piece_parts_setup(hash)))
	{
		score.free();
		p.free();
		p.error = string::format(mem, i18n::tr("common.read_failed"), path, err);
		return false;
	}
	self.play_load_score(score, path, dir);
	return true;
}

<* Loads a piece and plays it with its last setup (the Library's Play, --play). *>
fn void App.play_open(&self, String path, String dir)
{
	if (!self.play_load(path, dir))
	{
		self.screen = PLAY;
		return;
	}
	self.play_start_run();
}

<* D195: the session plays with the range of the keyboard played on (all keys when it has none). *>
fn void App.play_apply_range(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session) return;
	int lo = 0;
	int hi = 127;
	self.key_range(&lo, &hi);
	if (p.ses.range_lo == lo && p.ses.range_hi == hi) return;
	p.ses.set_range(lo, hi, self.play_now());
	self.play_flush();
}

<* The keys the strip shows: the keyboard's range (D198, widened to white keys at its ends), else the piece's (D18). *>
fn void App.strip_keys(&self, int* lo, int* hi)
{
	PlayScreen* p = &self.play_screen;
	*lo = p.key_lo;
	*hi = p.key_hi;
	if (!self.key_range(lo, hi)) return;
	if (is_black(*lo)) (*lo)--;
	if (is_black(*hi)) (*hi)++;
}

<* A fresh session, ready at song second `at`. *>
fn void App.play_new_session(&self, double at)
{
	PlayScreen* p = &self.play_screen;
	bool[128] down; // the keys held go on being held
	if (p.has_session)
	{
		down = p.ses.down;
		p.ses.free();
	}
	p.ses.init(&p.tl, p.hands[Hand.RIGHT.ordinal], p.hands[Hand.LEFT.ordinal], self.run_tempo() / 100.0, p.metronome);
	p.ses.down = down;
	p.has_session = true;
	int lo = 0;
	int hi = 127;
	self.key_range(&lo, &hi);
	p.ses.range_lo = (char)lo;
	p.ses.range_hi = (char)hi;
	p.ses.ready(self.play_now(), at);
	p.panel = NONE;
	self.play_flush();
}

<* The library piece open (its folder's name), "" for a file outside the library. *>
fn String App.play_hash(&self)
{
	String dir = self.play_screen.dir;
	if (!dir.len || !self.profile_dir.len) return "";
	if (try slash = dir.rindex_of_char('/')) return dir[slash + 1..];
	return dir;
}

<*
 D158 setup per piece ([play]); with segments: the saved segments (once the timeline is built). D311: both are the
 profile's, in profiles/<id>/pieces/<hash>.ini.
*>
fn void App.play_load_options(&self, bool segments = false)
{
	PlayScreen* p = &self.play_screen;
	String hash = self.play_hash();
	if (!hash.len) return;
	@pool()
	{
		IniDoc doc = store::load_piece_doc(self.profile_dir, hash);
		defer doc.free();
		if (segments)
		{
			self.play_load_segments(&doc);
			self.play_load_bars(&doc);
			return;
		}
		foreach (h : (Hand[2]){ RIGHT, LEFT })
		{
			String key = h == RIGHT ? "right" : "left";
			if (try m = doc.get("play", key))
			{
				foreach (hm : HandMode::values) if (hm.key == m) p.hands[h.ordinal] = hm;
			}
		}
		if (try t = doc.get_float("play", "tempo")) p.tempo_pct = (float)math::clamp(t, 20.0, 200.0);
		if (try b = doc.get_bool("play", "metronome")) p.metronome = b;
		if (try b = doc.get_bool("play", "rubato")) p.rubato = b;
	};
}

fn void App.play_save_options(&self)
{
	PlayScreen* p = &self.play_screen;
	String hash = self.play_hash();
	if (!hash.len) return;
	@pool()
	{
		IniDoc doc = store::load_piece_doc(self.profile_dir, hash);
		defer doc.free();
		doc.set("play", "right", p.hands[Hand.RIGHT.ordinal].key);
		doc.set("play", "left", p.hands[Hand.LEFT.ordinal].key);
		doc.set_float("play", "tempo", p.tempo_pct);
		doc.set_bool("play", "metronome", p.metronome);
		doc.set_bool("play", "rubato", p.rubato);
		doc.set_int("play", "from", p.seg_a); // the bars of the last setup (-1: the whole piece)
		doc.set_int("play", "to", p.seg_b);
		if (p.score.parts.len() > 1) doc.set("parts", "modes", p.score.parts_setup(tmem)); // D365
		IniDoc out = self.play_with_segments(&doc);
		defer out.free();
		if (catch err = store::save_piece_doc(self.profile_dir, hash, &out)) io::eprintfn("saving the setup of %s failed: %s", hash, err);
	};
}

<* Sends what the session wants to sound to the audio thread, sample-accurately (Audio.schedule). *>
fn void App.play_flush(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session) return;
	if (self.audio)
	{
		Audio* a = self.audio;
		foreach (&o : p.ses.out)
		{
			ulong frame = (ulong)math::max(o.at * a.sample_rate, 1.0);
			switch (o.kind)
			{
				case CLEAR: a.clear_scheduled();
				case SILENCE:
					a.clear_scheduled();
					silence_score(a);
				case CHANNEL_OFF: a.channel_notes_off(o.channel);
				case NOTE_ON: a.schedule({ .kind = NOTE_ON, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case NOTE_OFF: a.schedule({ .kind = NOTE_OFF, .channel = o.channel, .a = o.a }, frame);
				case PEDAL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = 64, .b = o.a ? (char)127 : (char)0 }, frame);
				case CONTROL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case PROGRAM: a.schedule({ .kind = PROGRAM, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case BEND: a.schedule({ .kind = PITCH_BEND, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case CLICK: a.schedule({ .kind = CLICK, .a = o.a }, frame);
			}
		}
	}
	p.ses.out.clear();
}

fn void App.play_stop_sound(&self)
{
	if (!self.audio) return;
	self.audio.clear_scheduled();
	silence_score(self.audio);
}

<* The notes of the score stop: both hands' channels and those of the parts played along (D365). *>
fn void silence_score(Audio* a)
{
	a.channel_notes_off(play::CHANNEL_RIGHT);
	a.channel_notes_off(play::CHANNEL_LEFT);
	for (char c = 0; c < 16; c++) a.channel_notes_off(play::BACKING_CHANNEL + c);
}

<* The run's start and end (song seconds): the marked bars, or the whole piece (D239). *>
fn double App.run_from(&self) => self.play_screen.seg_a >= 0 ? self.bar_sec(self.play_screen.seg_a) : 0;
fn double App.run_to(&self) => self.play_screen.seg_b >= 0 ? self.bar_sec(self.play_screen.seg_b + 1) : self.play_screen.tl.length;

<*
 D224: Play: the setup is locked in and the play screen plays its bars (or the whole piece) once, after a short
 silent lead-in (D242; waiting from the first chord when only waiting).
*>
fn void App.play_start_run(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.loaded) return;
	self.info_close();
	self.screen = PLAY;
	p.bar_keys = false;
	p.bar_until = 0;
	p.bar_open = 0;
	p.bar_touch = false;
	p.retry_held = false;
	self.ui.nav_focus = 0;
	self.play_save_options(); // the setup is remembered for next time (D137)
	// D246: a segment from the middle starts like a new line.
	if (p.has_head) p.head.free();
	p.has_head = p.seg_a > 0;
	if (p.has_head) engrave::engrave_line_start(&p.head, &p.score, &p.eng, p.tl.bars[p.seg_a].measure);
	self.play_new_session(self.run_from());
	p.ses.set_end(self.run_to());
	p.ses.offset = self.settings.audio_offset_ms / 1000.0; // D19
	self.play_map_heads();
	self.play_lead_in();
}

<* D242: the sheet stands still for LEAD_IN at the run's start, then the music starts (no lead-in when only waiting). *>
fn void App.play_lead_in(&self)
{
	PlayScreen* p = &self.play_screen;
	p.ses.ready(self.play_now(), self.run_from());
	p.practice_logged = false;
	p.panel = NONE;
	p.leading = p.ses.listening() || !p.ses.waiting();
	p.lead_until = gfx::time() + LEAD_IN;
	if (!p.leading) p.ses.start(self.play_now(), self.run_from());
	self.play_flush();
}

<* D226/D234: the same run again from its start. *>
fn void App.play_retry(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session) return;
	self.info_close();
	p.retry_held = false;
	self.play_log_practice();
	self.play_lead_in();
}

<* D227: Continue in the pause menu: the run goes on (and still counts); paused in the lead-in, the lead-in again. *>
fn void App.play_continue(&self)
{
	PlayScreen* p = &self.play_screen;
	self.info_close();
	p.panel = NONE;
	if (p.leading)
	{
		p.lead_until = gfx::time() + LEAD_IN;
	}
	else if (p.has_session)
	{
		p.ses.resume(self.play_now());
	}
	self.play_flush();
}

<* D234: R held long enough during the run retries; let go earlier, nothing happens. *>
fn void App.play_retry_hold(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.retry_held) return;
	if (p.panel != NONE || !self.bindings.is_held(RESTART))
	{
		p.retry_held = false;
		return;
	}
	if (gfx::time() - p.retry_since >= RETRY_HOLD) self.play_retry();
}

fn void App.play_pause_menu(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.has_session) p.ses.pause(self.play_now());
	self.play_flush();
	p.panel = PAUSE;
	p.bar_keys = false;
	self.ui.nav_focus = self.ui.id(i18n::tr("play.continue"));
	self.ui.nav_visible = true;
}

<* Back to song select, where the setup is (D231, D240). *>
fn void App.play_leave(&self)
{
	PlayScreen* p = &self.play_screen;
	self.info_close();
	self.play_log_practice();
	self.play_stop_sound();
	if (p.has_session) p.ses.ready(self.play_now(), self.run_from());
	p.panel = NONE;
	p.leading = false;
	self.play_save_options();
	self.screen = SONGS;
}

<* Esc (D58 PAUSE_BACK) on the play screen. *>
fn void App.play_back(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session)
	{
		self.play_leave();
		return;
	}
	if (p.info_open)
	{
		self.info_close(); // D179: Esc closes the symbol info first
		return;
	}
	switch (p.panel)
	{
		case PAUSE: self.play_continue();
		case FINISHED:
		case RESULTS: self.play_leave();
		case NONE:
			if (p.bar_keys)
			{
				self.play_bar_close(); // D215
			}
			else
			{
				self.play_pause_menu(); // D227
			}
	}
}

<* D157: a hand's mode (in the setup, D224: a run takes it when it starts). *>
fn void App.play_set_hand(&self, Hand h, HandMode m)
{
	PlayScreen* p = &self.play_screen;
	if (self.screen == PLAY) return;
	p.hands[h.ordinal] = m;
	// D252: Play and Wait never together.
	Hand o = h == RIGHT ? Hand.LEFT : Hand.RIGHT;
	if ((m == PLAY && p.hands[o.ordinal] == WAIT) || (m == WAIT && p.hands[o.ordinal] == PLAY)) p.hands[o.ordinal] = LISTEN;
	self.play_segment_follow();
}

<* A hand waits for the player: a Wait run (D252: never together with Play). *>
fn bool App.setup_waits(&self)
{
	PlayScreen* p = &self.play_screen;
	return p.hands[0] == WAIT || p.hands[1] == WAIT;
}

<* The tempo (%) a run with this setup has: 100 for a Wait run (D266), else the one set (kept for Play / Listen). *>
fn float App.run_tempo(&self) => self.setup_waits() ? 100.0f : self.play_screen.tempo_pct;

fn void App.play_set_tempo(&self, float pct)
{
	PlayScreen* p = &self.play_screen;
	if (self.screen == PLAY) return;
	p.tempo_pct = math::clamp(pct, 20.0f, 200.0f);
	self.play_segment_follow();
}

<* D228: the metronome can be switched during a run too. *>
fn void App.play_set_metronome(&self, bool on)
{
	PlayScreen* p = &self.play_screen;
	p.metronome = on;
	if (p.has_session) p.ses.set_metronome(on, self.play_now());
	self.play_flush();
}

<* Rubato on/off (in the setup): the timeline changes, and with it song select's preview. *>
fn void App.play_set_rubato(&self, bool on)
{
	PlayScreen* p = &self.play_screen;
	if (on == p.tl.rubato || self.screen == PLAY) return;
	p.rubato = on;
	self.songs_stop_preview();
	if (p.has_session)
	{
		p.ses.free();
		p.has_session = false;
	}
	p.tl.free();
	p.tl.build(&p.score, on);
	self.songs_restart_preview();
}

<* Play-context actions (D58): during a run only what D228 allows. *>
fn void App.play_action(&self, Action a)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session || p.panel != NONE) return;
	switch (a)
	{
		case CONTROL_BAR: self.play_bar_open();
		case METRONOME_TOGGLE: self.play_set_metronome(!p.metronome);
		case RESTART:
			// D234: retries once held long enough (play_retry_hold).
			p.retry_held = true;
			p.retry_since = gfx::time();
		default:
			break; // D224, D235: nothing else changes a run
	}
	self.play_flush();
}

<*
 A key on the player's keyboard (not bound to an action, D114). Which keys are down is always tracked (a key
 released while the pause menu is open must not stay lit); playing is judged only without a panel.
*>
fn void App.play_midi(&self, MidiEvent* ev)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session || ev.data1 >= 128) return;
	// The press's own time on the audio clock (judging, D46), not when this frame got to it.
	double now = self.play_now();
	if (self.audio && self.audio.clock.sample_rate > 0 && ev.time_ns > 0)
	{
		now = self.audio.clock.frames_at(ev.time_ns) / (double)self.audio.clock.sample_rate;
	}
	if (ev.is_note_on())
	{
		if (p.panel != NONE)
		{
			p.ses.down[ev.data1] = true;
			return;
		}
		p.ses.key_down(ev.data1, now);
	}
	if (ev.is_note_off()) p.ses.key_up(ev.data1, now);
	self.play_flush();
}

fn void App.draw_play(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	u.background();
	float w = self.r.view_w;
	float h = self.r.view_h;
	if (!p.loaded)
	{
		self.set_binding_context(MENU);
		u.push_layout({ 40, 40, w - 80, h - 80 });
		u.heading(i18n::tr("screen.play"), 30);
		u.label(p.error.len ? p.error : i18n::tr("play.pick"), p.error.len ? u.theme.bad : u.theme.text_dim);
		u.pop_layout();
		return;
	}
	// D214: with the run's bar opened by Enter, the menu keys go to it; play keys the menu doesn't use still work.
	bool menu_keys = p.panel == NONE && p.bar_keys;
	self.set_binding_context(p.panel == NONE && !menu_keys ? bind::Context.PLAY : bind::Context.MENU, menu_keys);
	self.play_apply_range();
	// D242: after the lead-in the music starts.
	if (p.leading && p.panel == NONE && gfx::time() >= p.lead_until)
	{
		p.leading = false;
		p.ses.start(self.play_now(), self.run_from());
	}
	if (self.opt.play_bot) self.play_bot_step();
	RunState before = p.ses.state;
	p.ses.update(self.play_now());
	self.play_flush();
	if (p.ses.state == FINISHED && before != FINISHED)
	{
		p.bar_keys = false;
		p.retry_held = false;
		if (p.ses.scored() || p.ses.waiting())
		{
			self.play_show_results(); // D79, D232
		}
		else
		{
			self.play_log_practice();
			p.panel = FINISHED;
			self.ui.nav_focus = self.ui.id(i18n::tr("play.retry"));
		}
	}
	if (p.panel == RESULTS)
	{
		self.draw_results(w, h);
		return;
	}
	self.play_retry_hold();

	// Layout: title line, sheet, keyboard strip (D130; can be hidden). (No minimap any more, D248.)
	float top = 8;
	float strip_h = self.settings.play_keyboard ? math::clamp(h * 0.12f, 56.0f, 120.0f) : 0;
	gfx::Rect strip = { 12, h - strip_h - 12, w - 24, strip_h };
	float sheet_bottom = self.settings.play_keyboard ? strip.y - 12 : h - 12;
	gfx::Rect area = { 12, top + 52, w - 24, sheet_bottom - top - 52 };
	self.draw_play_sheet(area);
	if (self.settings.play_keyboard) self.draw_keyboard_strip(strip);
	self.draw_play_header(w, top);
	self.draw_hit_error_bar(w / 2, self.settings.play_keyboard ? strip.y - 22 : h - 30);
	self.draw_score(area, w, top);
	switch (p.panel)
	{
		case NONE: self.draw_run_bar(w);
		case PAUSE: self.draw_play_pause(w, h);
		case FINISHED: self.draw_play_finished(w, h);
		case RESULTS: break; // drawn instead of all this
	}
	self.draw_info_panel(area); // D243: over the pause menu
	self.draw_retry_fade(w, h);
}

<* D234: the screen darkens while R is held, like osu!'s quick retry. *>
fn void App.draw_retry_fade(&self, float w, float h)
{
	PlayScreen* p = &self.play_screen;
	if (!p.retry_held) return;
	float k = (float)math::clamp((gfx::time() - p.retry_since) / RETRY_HOLD, 0.0, 1.0);
	self.r.rect({ 0, 0, w, h }, gfx::rgba(0, 0, 0).with_alpha(0.75f * k));
}

fn String hand_mode_label(HandMode m) => i18n::tr(string::tformat("play.hand_%s", m.key));

<* The title line (top: where it starts): title, the setup and position, and how far into the piece (D237, D238). *>
fn void App.draw_play_header(&self, float w, float top)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	// Without a title: the file's name, without its folder and extension.
	String title = p.score.title.len ? p.score.title : file_title(p.source);
	u.text_in(&self.fonts.bold, title, { 40, top + 4, w * 0.4f, 34 }, 24, u.theme.text);
	// D237: of the whole piece, by time.
	int pct = p.tl.length > 0 ? (int)math::clamp(math::floor(p.ses.pos / p.tl.length * 100), 0.0, 100.0) : 0;
	String percent = string::tformat("%d%%", pct);
	float pw = self.fonts.bold.measure("100%", 34) + 8;
	u.text_in(&self.fonts.bold, percent, { w - 40 - pw, top + 2, pw, 40 }, 34, u.theme.text, 1);
	String state;
	switch
	{
		case p.leading: state = i18n::tr("play.ready");
		case p.ses.state == PAUSED: state = i18n::tr("play.paused");
		case p.ses.state == FINISHED: state = i18n::tr("play.finished");
		default: state = "";
	}
	long tick = p.ses.tick();
	int bar = p.tl.bars.len() ? (int)p.tl.bar_at(tick) : 0;
	String number = p.tl.bars.len() ? p.score.measures[p.tl.bars[bar].measure].number : "";
	String info = string::tformat(i18n::tr("play.info"), hand_mode_label(p.hands[Hand.RIGHT.ordinal]),
	                              hand_mode_label(p.hands[Hand.LEFT.ordinal]), self.run_tempo(), number, state);
	String bars = p.seg_a >= 0 ? self.bars_label(p.seg_a, p.seg_b) : i18n::tr("play.whole_piece");
	info = string::tformat("%s · %s", string::tformat(i18n::tr("play.to_play"), bars), info);
	u.text_in(&self.fonts.regular, info, { w * 0.4f, top + 10, w * 0.6f - 64 - pw, 24 }, 16, u.theme.text_dim, 1);
	if (p.score.approximate_notation())
	{
		u.text_in(&self.fonts.regular, i18n::tr("sheet.approximate"), { 40, top + 32, w - 80, 18 }, 13, u.theme.bad);
	}
}

fn String file_title(String path)
{
	sz slash = 0;
	foreach (i, c : path) if (c == '/') slash = i + 1;
	String name = path[slash..];
	foreach_r (i, c : name)
	{
		if (c == '.')
		{
			if (i > 0) name = name[:i];
			break;
		}
	}
	return name;
}

fn Color hand_colour(Ui* u, Hand h) => h == RIGHT ? u.theme.accent : u.theme.accent2;

fn void App.draw_play_sheet(&self, gfx::Rect area)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	float h = self.r.view_h;
	float staff_h = e.staff_y[e.staves - 1] + 4;
	float nominal_h = 2 * 4 + engrave::STAFF_GAP;
	float sp = h / 3 / nominal_h * self.settings.sheet_zoom;
	float playhead = area.x + area.w / 3;
	float oy = area.y + area.h / 2 - staff_h / 2 * sp;
	double tick = p.tl.tick_pos_at(math::max(self.play_view_pos(), 0.0)); // D72: the visual offset
	// D183: with the symbol info open the view (playhead included) may be moved left.
	p.info_shift += (p.info_shift_target - p.info_shift) * (1 - math::exp(-12 * u.dt));
	if (math::abs(p.info_shift_target - p.info_shift) < 0.3f) p.info_shift = p.info_shift_target;
	float head_x = playhead - p.info_shift;
	gfx::Rect info_rect = self.info_panel_rect(area);
	bool over_info = p.info_anim > 0 && u.mouse_over(info_rect);
	// D243: while paused (and after the run) a click on a symbol (without dragging) explains it (D178).
	bool on_sheet = p.panel != NONE && !over_info && u.mouse_over(area) && !u.mouse_over(self.play_panel_rect());
	float ox_view = playhead - e.playhead_x(math::max(tick, 0.0)) * sp; // D392; without the glide
	if (p.info_open && p.info_place)
	{
		p.info_shift_target = self.info_shift_for(area, ox_view, sp);
		p.info_place = false;
	}
	float ox = ox_view - p.info_shift;
	// D184: the symbol under the mouse lights up.
	int hover = on_sheet ? self.play_item_at(u.in.mx, u.in.my, ox, oy, sp) : -1;
	if (on_sheet && u.in.pressed)
	{
		p.dragging = true;
		p.drag_moved = false;
		p.drag_mx = u.in.mx;
		p.drag_my = u.in.my;
		p.press_item = hover;
	}
	if (p.dragging)
	{
		if (math::abs(u.in.mx - p.drag_mx) > CLICK_SLOP || math::abs(u.in.my - p.drag_my) > CLICK_SLOP) p.drag_moved = true;
		if (!u.in.down)
		{
			p.dragging = false;
			if (!p.drag_moved && p.panel != NONE) self.play_sheet_click(p.press_item);
		}
	}
	float x0 = (area.x - ox) / sp;
	float x1 = (area.right() - ox) / sp;
	Color ink = u.theme.text;
	if (self.settings.sheet_paper)
	{
		self.r.rounded_rect(area, 12, u.theme.paper);
		ink = u.theme.paper_ink;
	}
	// D68: while a hand waits, the staves of the hands played for you (or muted) are dimmed; muted always. The dim
	// colour is opaque (ink mixed into the background), so overlapping symbols don't show through each other.
	Color behind = self.settings.sheet_paper ? u.theme.paper : u.theme.bg_top.mix(u.theme.bg_bottom, 0.5f);
	Color dim = ink.mix(behind, 0.62f);
	Color[5] inks = { ink, ink, ink, ink, ink };
	for (int st = 1; st <= 2; st++)
	{
		HandMode m = p.ses.hand(st == 1 ? Hand.RIGHT : Hand.LEFT);
		if (m == MUTED || (m == LISTEN && (p.ses.waiting() || p.ses.playing()))) inks[st] = dim;
	}
	// D242: only the run's bars; D246: a segment from the middle starts like a new line (drawn left of its first bar).
	gfx::Rect clip = area;
	int nm = (int)e.measures.len();
	if (p.seg_a > 0 && p.seg_a < nm)
	{
		float bx = ox + (e.measures[p.seg_a].x + 0.05f) * sp;
		if (p.has_head)
		{
			float hx = ox + (e.measures[p.seg_a].x - p.head.width) * sp;
			self.r.push_clip(area);
			draw_engraving_inks(&self.r, &self.fonts, &p.head, hx, oy, sp, 0, p.head.width, inks);
			self.r.pop_clip();
		}
		clip = clip_x(clip, bx, clip.right());
	}
	if (p.seg_b >= 0 && p.seg_b + 1 < nm)
	{
		MeasureBox* mb = &e.measures[p.seg_b];
		float end = math::min(e.measures[(sz)(p.seg_b + 1)].x, mb.x + mb.w + 1.0f);
		clip = clip_x(clip, clip.x, ox + end * sp);
	}
	self.r.push_clip(clip);
	WaitChord* c = p.panel != FINISHED ? p.ses.current_chord() : null;
	if (c)
	{
		float cx = ox + e.x_at(c.tick) * sp;
		self.r.rounded_rect({ cx - 1.2f * sp, oy + (e.top - 0.5f) * sp, 3.6f * sp, (e.bottom - e.top + 1) * sp }, sp,
		                    u.theme.accent.with_alpha(0.10f));
	}
	// D197: notes outside the player's keyboard in the faded ink.
	int lo;
	int hi;
	OutOfRange outside = { &p.score, 0, 127, dim };
	bool ranged = self.key_range(&lo, &hi);
	if (ranged) { outside.lo = lo; outside.hi = hi; }
	draw_engraving_inks(&self.r, &self.fonts, e, ox, oy, sp, x0, x1, inks, ranged ? &outside : null);
	self.draw_judgements(ox, oy, sp, x0, x1); // D219
	if (c)
	{
		foreach (&hd : e.heads)
		{
			if (hd.play_tick != c.tick) continue;
			for (int k = c.first; k < c.first + c.count; k++)
			{
				ChordKey* key = &p.tl.keys[k];
				if (key.note != hd.note || !p.ses.to_play(key)) continue;
				Color col = hand_colour(u, key.hand);
				if (p.ses.down[key.midi] && p.ses.fresh[key.midi]) col = col.mix(gfx::rgba(255, 255, 255), 0.45f);
				self.r.glyph(&self.fonts.music, hd.sym.cp, ox + hd.x * sp, oy + hd.y * sp, 4 * sp * hd.scale, col);
			}
		}
	}
	self.draw_info_highlights(ox, oy, sp, hover, ink);
	self.draw_ghosts(ox, oy, sp);
	self.r.pop_clip();
	self.r.push_clip(area);
	self.r.rect({ head_x - 1, oy + (e.top - 1) * sp, 2, (e.bottom - e.top + 2) * sp }, u.theme.accent.with_alpha(0.7f));
	self.r.pop_clip();
}

<* r narrowed to x0..x1 (screen). *>
fn gfx::Rect clip_x(gfx::Rect r, float x0, float x1)
{
	float a = math::clamp(x0, r.x, r.right());
	float b = math::clamp(x1, a, r.right());
	return { a, r.y, b - a, r.h };
}

<* The open panel (pause menu or end of the run); empty without one. *>
fn gfx::Rect App.play_panel_rect(&self)
{
	float w = self.r.view_w;
	float h = self.r.view_h;
	switch (self.play_screen.panel)
	{
		case PAUSE: return centred(w, h, 360, 232);
		case FINISHED: return centred(w, h, 360, self.play_finished_h());
		case RESULTS: return { 0, 0, w, h };
		default: return {};
	}
}

<* D131: wrong notes as red noteheads at the played pitch, fading. *>
fn void App.draw_ghosts(&self, float ox, float oy, float sp)
{
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	double now = p.ses.now;
	foreach (&g : p.ses.ghosts)
	{
		float alpha = (float)math::clamp(1 - (now - g.born) / play::GHOST_SECONDS, 0.0, 1.0);
		if (alpha <= 0) continue;
		Bar* bar = &p.tl.bars[p.tl.bar_at(g.tick)];
		Measure* m = &p.score.measures[bar.measure];
		long score_tick = m.tick + (g.tick - bar.tick);
		// The staff the note it was meant for is written on (a hand may read either clef, or cross over).
		int staff = g.note >= 0 ? (int)p.score.notes[g.note].staff : (g.hand == RIGHT ? 1 : 2);
		staff = math::clamp(staff, 1, math::max(e.staves, 1));
		Note n = { .midi = g.midi };
		score::spell(&n, m.key);
		ClefChange clef = p.score.clef_at(staff, score_tick);
		float y = e.staff_y[staff - 1] + engrave::clef_y(clef, n.step, n.octave);
		float x = e.x_at(g.tick) + 1.8f; // just right of the chord, so it doesn't hide it
		Color col = self.ui.theme.bad.with_alpha(alpha);
		float gx = ox + x * sp;
		float gy = oy + y * sp;
		float top = e.staff_y[staff - 1];
		for (float l = top - 1; l >= y - 0.01f; l -= 1) self.r.bar(gx - 0.3f * sp, oy + l * sp, gx + 1.6f * sp, oy + l * sp, 0.16f * sp, col);
		for (float l = top + 5; l <= y + 0.01f; l += 1) self.r.bar(gx - 0.3f * sp, oy + l * sp, gx + 1.6f * sp, oy + l * sp, 0.16f * sp, col);
		self.r.glyph(&self.fonts.music, Sym.NOTEHEAD_BLACK.cp, gx, gy, 4 * sp, col);
		// D52, D251: a wrong note in a scored run is a Miss.
		if (p.ses.scored() && now - g.born < POPUP_TIME)
		{
			self.draw_popup(i18n::tr("judge.miss"), gx + 0.6f * sp, gy, sp, now - g.born, self.judge_colour(MISS));
		}
		if (n.alter != key_alter(m.key, n.step))
		{
			Sym acc = n.alter > 0 ? Sym.ACCIDENTAL_SHARP : (n.alter < 0 ? Sym.ACCIDENTAL_FLAT : Sym.ACCIDENTAL_NATURAL);
			self.r.glyph(&self.fonts.music, acc.cp, gx - (acc.width() + 0.25f) * sp, gy, 4 * sp, col);
		}
	}
}

<* The alteration a key signature gives a step (0..6 = C..B). *>
fn int key_alter(KeySig k, int step)
{
	const char[7] SHARPS = { 3, 0, 4, 1, 5, 2, 6 }; // F C G D A E B
	const char[7] FLATS = { 6, 2, 5, 1, 4, 0, 3 };  // B E A D G C F
	for (int i = 0; i < math::abs((int)k.fifths) && i < 7; i++)
	{
		if (k.fifths > 0 && SHARPS[i] == step) return 1;
		if (k.fifths < 0 && FLATS[i] == step) return -1;
	}
	return 0;
}

fn bool is_black(int midi) => (0b010101001010 >> (midi % 12)) & 1 != 0;

<*
 D130/D159: a slim keyboard, each hand in its colour (pink right, blue left): a coloured band on the keys to
 play, keys sounding or pressed right filled; a wrong key red.
*>
fn void App.draw_keyboard_strip(&self, gfx::Rect r)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	int key_lo;
	int key_hi;
	self.strip_keys(&key_lo, &key_hi);
	int whites = 0;
	for (int k = key_lo; k <= key_hi; k++) if (!is_black(k)) whites++;
	float ww = r.w / (float)math::max(whites, 1);
	Color[128] fill;     // filled key
	bool[128] filled;
	Color[128] target;   // key to play: a band in the hand colour
	bool[128] targeted;
	WaitChord* c = p.ses.current_chord();
	if (c)
	{
		for (int k = c.first; k < c.first + c.count; k++)
		{
			ChordKey* key = &p.tl.keys[k];
			if (!p.ses.to_play(key)) continue;
			target[key.midi] = hand_colour(u, key.hand);
			targeted[key.midi] = true;
		}
	}
	if (p.ses.running()) self.play_sounding(&fill, &filled);
	// D208: in a scored run, the keys of the Play hands' notes coming up (about a third of a second ahead).
	if (p.ses.scored() && p.ses.hits.len() == p.tl.targets.len())
	{
		double pos = p.ses.pos;
		for (sz i = p.tl.target_at(pos - 0.05 * p.ses.tempo); i < p.tl.targets.len(); i++)
		{
			Target* t = &p.tl.targets[i];
			if (t.sec > pos + 0.35 * p.ses.tempo) break;
			if (p.ses.hits[i].j != NONE || !p.ses.judges(t)) continue;
			target[t.midi] = hand_colour(u, t.hand);
			targeted[t.midi] = true;
		}
	}
	for (int k = 0; k < 128; k++)
	{
		if (!p.ses.down[k]) continue;
		if (targeted[k])
		{
			fill[k] = target[k];
		}
		else if ((p.ses.waiting() && p.ses.running() && !p.ses.held_by_score((char)k)) || p.ses.wrong_down[k])
		{
			fill[k] = u.theme.bad;
		}
		else
		{
			fill[k] = hand_colour(u, k >= 60 ? Hand.RIGHT : Hand.LEFT).mix(gfx::rgba(255, 255, 255), 0.3f);
		}
		filled[k] = true;
	}
	self.r.rounded_rect(r.shrink(-4), 8, u.theme.well.fade(1.1f));
	int wi = 0;
	float[128] key_x;
	for (int k = key_lo; k <= key_hi; k++)
	{
		if (is_black(k))
		{
			key_x[k] = r.x + (float)wi * ww;
			continue;
		}
		gfx::Rect kr = { r.x + (float)wi * ww + 1, r.y, ww - 2, r.h };
		self.r.rounded_rect(kr, 3, u.theme.key_white);
		if (filled[k]) self.r.rounded_rect(kr, 3, fill[k]);
		if (targeted[k] && !p.ses.down[k]) // also over a note the other hand sounds there
		{
			self.r.rounded_rect({ kr.x, kr.bottom() - r.h * 0.38f, kr.w, r.h * 0.38f }, 3, target[k]);
		}
		if (k % 12 == 0) self.r.text(&self.fonts.regular, midi_name(k), kr.x + 2, kr.y + 4, 11, u.theme.key_black.mix(u.theme.key_white, 0.4f));
		wi++;
	}
	for (int k = key_lo; k <= key_hi; k++)
	{
		if (!is_black(k)) continue;
		gfx::Rect kr = { key_x[k] - ww * 0.32f, r.y, ww * 0.64f, r.h * 0.62f };
		self.r.rounded_rect(kr, 3, u.theme.key_black);
		if (filled[k]) self.r.rounded_rect(kr, 3, fill[k]);
		if (targeted[k] && !p.ses.down[k]) // also over a note the other hand sounds there
		{
			self.r.rounded_rect({ kr.x, kr.bottom() - kr.h * 0.45f, kr.w, kr.h * 0.45f }, 3, target[k]);
		}
	}
}

<* Notes of the hands played for you sounding at the playhead light their keys. *>
fn void App.play_sounding(&self, Color[128]* fill, bool[128]* has)
{
	PlayScreen* p = &self.play_screen;
	double pos = p.ses.pos;
	List{PlayNote}* notes = &p.tl.notes;
	sz lo = 0;
	sz hi = notes.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if ((*notes)[mid].on <= pos)
		{
			lo = mid + 1;
		}
		else
		{
			hi = mid;
		}
	}
	for (sz i = lo; i > 0 && lo - i < 400; i--)
	{
		PlayNote* n = &(*notes)[i - 1];
		if (n.off <= pos || p.ses.hand(n.hand) != LISTEN) continue;
		(*fill)[n.midi] = hand_colour(&self.ui, n.hand);
		(*has)[n.midi] = true;
	}
}

const float BAR_SCALE = 0.8f; // the bars' widgets are smaller than the menus'

fn float App.play_run_bar_height(&self) => 8 * 2 + math::round(self.ui.theme.widget_h * BAR_SCALE);

<* D212: Enter during a run opens its bar for the keyboard, focus on its first control; the music goes on (D213). *>
fn void App.play_bar_open(&self)
{
	PlayScreen* p = &self.play_screen;
	p.bar_keys = true;
	self.ui.nav_focus = self.ui.id(RUN_BAR_FIRST);
	self.ui.nav_visible = true;
}

<* D215: closes the keyboard-opened bar (it stays while the mouse is on it). *>
fn void App.play_bar_close(&self)
{
	PlayScreen* p = &self.play_screen;
	p.bar_keys = false;
	p.bar_until = 0;
	self.ui.nav_focus = 0;
}

<* Smaller widgets for the bars; returns the theme to restore. *>
fn Theme App.bar_theme(&self)
{
	Ui* u = &self.ui;
	Theme saved = u.theme;
	u.theme.widget_h = math::round(saved.widget_h * BAR_SCALE);
	u.theme.text_size = math::round(saved.text_size * 0.9f);
	return saved;
}

<*
 D229: during a run, a reduced bar slides down when the mouse goes to the top edge (or Enter opens it, D212): the
 keyboard strip, the piano volume, the metronome and its volume (D228). It stays while the mouse is on it.
*>
fn void App.draw_run_bar(&self, float w)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	float bar_h = self.play_run_bar_height();
	double t = gfx::time();
	bool near = u.in.my < BAR_TRIGGER || (p.bar_open > 0.5f && u.in.my < bar_h + 16);
	if (u.touch)
	{
		// No hovering on a touch screen: a tap at the top edge opens the bar, a tap below it closes it.
		if (u.in.pressed && u.in.my < BAR_TRIGGER) p.bar_touch = true;
		if (u.in.pressed && u.in.my > bar_h) p.bar_touch = false;
		near = false;
	}
	if (near) p.bar_until = t + BAR_LINGER;
	bool want = p.bar_keys || p.bar_touch || t < p.bar_until;
	p.bar_open += ((want ? 1.0f : 0.0f) - p.bar_open) * (1 - math::exp(-14 * u.dt));
	if (p.bar_open < 0.01f)
	{
		p.bar_open = 0;
		// Hidden: a small tab with a down arrow at the top edge shows that it comes down.
		float tw = 44;
		float th = 12;
		gfx::Rect tab = { (w - tw) / 2, 0, tw, th };
		self.r.rounded_rect({ tab.x, tab.y - 6, tab.w, tab.h + 6 }, 6, u.theme.bg_top.mix(gfx::rgba(0, 0, 0), 0.25f));
		Color ac = u.theme.text_dim;
		float cx = w / 2;
		float cy = tab.y + th / 2;
		self.r.line(cx - 6, cy - 2.5f, cx, cy + 2.5f, 2, ac);
		self.r.line(cx, cy + 2.5f, cx + 6, cy - 2.5f, 2, ac);
		return;
	}
	Theme saved = self.bar_theme();
	defer u.theme = saved;
	float row = u.theme.widget_h;
	// The bar slides down from the top edge.
	gfx::Rect r = { 0, -bar_h * (1 - p.bar_open), w, bar_h };
	self.r.push_clip({ 0, 0, w, bar_h });
	defer self.r.pop_clip();
	self.r.rect(r, u.theme.bg_top.mix(gfx::rgba(0, 0, 0), 0.25f));
	self.r.rect({ 0, r.bottom() - 1, w, 1 }, u.theme.border);
	u.push_layout({ r.x + 12, r.y + 8, r.w - 24, r.h - 16 });
	defer u.pop_layout();
	u.begin_row(row);
	u.toggle(string::tformat("%s%s", i18n::tr("play.keyboard"), RUN_BAR_FIRST), &self.settings.play_keyboard, 150);
	u.space(16);
	Layout* l = u.layout();
	u.push_layout({ l.x, l.y, 400, row });
	if (u.slider(i18n::tr("settings.piano_volume"), &self.settings.piano_volume, 0, 1.5f, "%.2f", 0.05f))
	{
		if (self.audio) self.audio.set_piano_volume(self.settings.piano_volume);
	}
	u.pop_layout();
	u.space(16);
	bool metro = p.metronome;
	if (u.toggle(i18n::tr("play.metronome"), &metro, 170)) self.play_set_metronome(metro);
	l = u.layout();
	u.push_layout({ l.x, l.y, 400, row });
	if (u.slider(i18n::tr("play.click_volume"), &self.settings.metronome_volume, 0, 1.5f, "%.2f", 0.05f))
	{
		if (self.audio) self.audio.set_metronome_volume(self.settings.metronome_volume);
	}
	u.pop_layout();
	u.end_row();
}

fn gfx::Rect centred(float w, float h, float pw, float ph) => { (w - pw) / 2, (h - ph) / 2, pw, ph };

<* Light, so the sheet stays readable for symbol info while paused (D243). *>
fn void App.play_dim(&self, float w, float h) => self.r.rect({ 0, 0, w, h }, self.ui.theme.overlay.fade(0.5f));

<* D227: Continue / Retry / Quit (Quit returns to song select and its setup, D231). *>
fn void App.draw_play_pause(&self, float w, float h)
{
	Ui* u = &self.ui;
	self.play_dim(w, h);
	u.begin_panel(centred(w, h, 360, 232), i18n::tr("play.paused"));
	if (u.button(i18n::tr("play.continue"), 0, true)) self.play_continue();
	if (u.button(i18n::tr("play.retry"))) self.play_retry();
	if (u.button(i18n::tr("play.quit"))) self.play_leave();
	u.end_panel();
}

fn float App.play_finished_h(&self) => self.play_screen.ses.scored() ? 214 : 182;

<* The end of a run (D231): Retry, or Back to song select. (The results screen comes with milestone 3 step 2.) *>
fn void App.draw_play_finished(&self, float w, float h)
{
	Ui* u = &self.ui;
	u.begin_panel(centred(w, h, 360, self.play_finished_h()), i18n::tr("play.finished"));
	Session* ses = &self.play_screen.ses;
	if (ses.scored())
	{
		u.label(string::tformat(i18n::tr("play.result"), ses.tally.accuracy() * 100, ses.tally.max_combo, ses.tally.wrong), u.theme.text_dim, 15);
	}
	if (u.button(i18n::tr("play.retry"), 0, true)) self.play_retry();
	if (u.button(i18n::tr("play.back"))) self.play_leave();
	u.end_panel();
}

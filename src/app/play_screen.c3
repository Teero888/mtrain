// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The play screen (milestone 2 step 2): the engraved piece scrolling under a fixed playhead (D129), each hand
 waited for, played for you or muted (D157; D28/D160 waiting, D140 in tempo after your chord), the chord to play
 highlighted pink/blue (D130), wrong notes as fading red ghosts (D131), a keyboard strip in the hand colours
 (D159), tempo % and metronome (D20; no count-in, D204).

 Controls (D158): a bar slides down from the top when the mouse goes to the top edge: play/pause, restart, each
 hand's mode, tempo, metronome, rubato; changes apply at once. Enter opens it for the keyboard (D212-D215): it stays
 open, the menu keys move through its controls while the music goes on and the other play keys still work; Esc
 closes it. A piece opens
 ready at bar 1; Space or Play starts. The bar shows only while hovered (a small arrow tab under the minimap
 hints at it). Esc: pause menu (D139). The position: drag the sheet,
 or click / drag the minimap along the top edge (the whole piece, notes per bar in the hand colours).
 Loops and saved segments (step 5): play_practice.c3. A click on a symbol explains it (D178): play_info.c3.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::score, mtrain::importer, mtrain::library, mtrain::i18n, mtrain::help;
import mtrain::play, mtrain::audio, mtrain::bind, mtrain::store, mtrain::store::paths, mtrain::midi;
import std::io, std::math, std::time::clock, std::collections::list;

enum PlayPanel : char
{
	NONE,
	PAUSE,    // D139
	FINISHED,
}

const float BAR_TRIGGER = 48;  // D158: the control bar opens when the mouse is this close to the top
const float BAR_LINGER = 0.6;  // seconds it stays after the mouse leaves

struct PlayScreen
{
	bool loaded;
	String source;   // file being played, owned
	String dir;      // its library folder ("" when not from the library), owned
	String error;    // owned
	Score score;
	Engraving eng;
	Timeline tl;
	Session ses;
	bool has_session;
	PlayPanel panel;
	// Setup, remembered per piece (D137/D158)
	HandMode[2] hands;
	float tempo_pct;
	bool metronome;
	bool rubato;
	int key_lo;      // keyboard strip range
	int key_hi;
	// D158 control bar
	float bar_open;      // 0 hidden .. 1 shown (animated)
	double bar_until;    // stays open until then (seconds, UI clock)
	bool bar_keys;       // D212: opened with Enter: stays open, its controls take the menu keys, until Esc (D215)
	// Seeking by dragging the sheet or the minimap
	bool dragging;       // the left button went down on the sheet (a drag once it moves, else a click, D178)
	bool drag_moved;
	bool mini_dragging;
	float drag_mx;
	float drag_my;
	float drag_x;        // engraving x at the playhead when the drag started
	bool drag_resume;    // it was running: go on when released
	int press_item;      // the symbol under the press (-1 none)
	// Symbol info (D178-D186, play_info.c3)
	SymbolInfo info;
	bool info_open;
	int info_item;       // the clicked item (index into eng.items)
	List{sz} info_parts; // the items of its symbol, highlighted
	bool info_resume;    // it was running when the info opened: go on when it closes (D179)
	bool info_place;     // work out the glide for a newly opened symbol
	float info_shift;    // D183: the view moved left by this much (logical px), animated
	float info_shift_target;
	float info_anim;     // the panel sliding in, 0..1
	float[] density_r;   // minimap: notes per bar, right / left hand (0..1), owned
	float[] density_l;
	// Practice (step 5, play_practice.c3)
	bool practice;       // the lists below are initialised
	bool loop_on;
	int loop_a;          // the loop's first and last bar in playing order (-1: none marked)
	int loop_b;
	List{Segment} segments;
	int segment;         // the active segment (-1 none)
	bool marking;        // D170: right-dragging across bars
	bool mark_moved;     // D193: it moved (a right click without moving clears the loop instead)
	float mark_mx;
	float mark_my;
	int mark_from;
	int mark_a;          // the range being marked or dragged
	int mark_b;
	int edge_drag;       // dragging the loop's start (1) or end (2) edge
	DString seg_name;    // the active segment's name being edited
}

fn void PlayScreen.free(&self)
{
	if (self.has_session) self.ses.free();
	if (self.loaded)
	{
		self.tl.free();
		self.eng.free();
		self.score.free();
	}
	foreach (s : (String[*]){ self.source, self.dir, self.error }) if (s.ptr) free(s);
	if (self.density_r.ptr) free(self.density_r);
	if (self.density_l.ptr) free(self.density_l);
	self.info.free();
	self.info_parts.free();
	self.practice_free();
	*self = {};
}

<* Audio-clock seconds (D46): the song's time base. *>
fn double App.play_now(&self) => self.audio ? self.audio.clock.seconds_now() : (double)(long)clock::now() / 1e9;

<* Opens a piece on the play screen, ready at bar 1 with the control bar shown (D158). dir: its library folder or "". *>
fn void App.play_open(&self, String path, String dir)
{
	self.play_stop_sound();
	PlayScreen* p = &self.play_screen;
	p.free();
	p.practice_init();
	p.info_parts.init(mem);
	p.source = path.copy(mem);
	p.dir = dir.copy(mem);
	p.hands = { WAIT, WAIT };
	p.tempo_pct = 100;
	self.screen = PLAY;
	if (catch err = importer::import_file(&p.score, path))
	{
		p.score.free();
		p.error = string::format(mem, "Could not read %s: %s", path, err);
		return;
	}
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
	self.play_density();
	self.play_new_session(0);
}

<* Minimap: notes per bar and hand, in playing order, relative to the busiest bar. *>
fn void App.play_density(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.density_r.ptr) free(p.density_r);
	if (p.density_l.ptr) free(p.density_l);
	sz nb = p.tl.bars.len();
	p.density_r = mem::new_array(float, math::max(nb, (sz)1));
	p.density_l = mem::new_array(float, math::max(nb, (sz)1));
	float[] per_measure_r = mem::new_array(float, math::max(p.score.measures.len(), (sz)1));
	float[] per_measure_l = mem::new_array(float, math::max(p.score.measures.len(), (sz)1));
	defer
	{
		free(per_measure_r);
		free(per_measure_l);
	}
	foreach (&n : p.score.notes)
	{
		if (n.tie_stop || n.measure < 0) continue;
		if (n.hand == RIGHT) { per_measure_r[n.measure] += 1; } else { per_measure_l[n.measure] += 1; }
	}
	float most = 1;
	foreach (i, &b : p.tl.bars)
	{
		p.density_r[i] = per_measure_r[b.measure];
		p.density_l[i] = per_measure_l[b.measure];
		most = math::max(most, math::max(p.density_r[i], p.density_l[i]));
	}
	foreach (i, &b : p.tl.bars)
	{
		p.density_r[i] /= most;
		p.density_l[i] /= most;
	}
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
	p.ses.init(&p.tl, p.hands[Hand.RIGHT.ordinal], p.hands[Hand.LEFT.ordinal], p.tempo_pct / 100.0, p.metronome);
	p.ses.down = down;
	p.has_session = true;
	int lo = 0;
	int hi = 127;
	self.key_range(&lo, &hi);
	p.ses.range_lo = (char)lo;
	p.ses.range_hi = (char)hi;
	if (p.loop_on) p.ses.set_loop(true, self.bar_sec(p.loop_a), self.bar_sec(p.loop_b + 1), self.play_now());
	p.ses.ready(self.play_now(), at);
	p.panel = NONE;
	self.play_flush();
}

<* D158 setup per piece in piece.ini [play]; with segments: the saved segments (once the timeline is built). *>
fn void App.play_load_options(&self, bool segments = false)
{
	PlayScreen* p = &self.play_screen;
	if (!p.dir.len) return;
	@pool()
	{
		IniDoc doc;
		if (catch doc.load(paths::join(tmem, p.dir, "piece.ini"))) return;
		defer doc.free();
		if (segments)
		{
			self.play_load_segments(&doc);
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
	if (!p.dir.len) return;
	@pool()
	{
		String path = paths::join(tmem, p.dir, "piece.ini");
		IniDoc doc;
		if (catch doc.load(path)) return;
		defer doc.free();
		doc.set("play", "right", p.hands[Hand.RIGHT.ordinal].key);
		doc.set("play", "left", p.hands[Hand.LEFT.ordinal].key);
		doc.set_float("play", "tempo", p.tempo_pct);
		doc.set_bool("play", "metronome", p.metronome);
		doc.set_bool("play", "rubato", p.rubato);
		IniDoc out = self.play_with_segments(&doc);
		defer out.free();
		if (catch err = store::write_atomic(path, out.to_string(tmem))) io::eprintfn("saving %s failed: %s", path, err);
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
					a.channel_notes_off(play::CHANNEL_RIGHT);
					a.channel_notes_off(play::CHANNEL_LEFT);
				case CHANNEL_OFF: a.channel_notes_off(o.channel);
				case NOTE_ON: a.schedule({ .kind = NOTE_ON, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case NOTE_OFF: a.schedule({ .kind = NOTE_OFF, .channel = o.channel, .a = o.a }, frame);
				case PEDAL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = 64, .b = o.a ? (char)127 : (char)0 }, frame);
				case CONTROL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = o.a, .b = o.b }, frame);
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
	self.audio.channel_notes_off(play::CHANNEL_RIGHT);
	self.audio.channel_notes_off(play::CHANNEL_LEFT);
}

<* After moving the position by hand: leaving the loop's bars ends the loop. *>
fn void App.play_loop_left(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.loop_on || !p.has_session) return;
	double pos = p.ses.pos;
	if (pos < self.bar_sec(p.loop_a) - 1e-6 || pos >= self.bar_sec(p.loop_b + 1) - 1e-6) self.play_set_loop(p.loop_a, p.loop_b, false);
}

<* Play / pause / start (Space, the bar's play button). *>
fn void App.play_toggle(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session) return;
	self.info_close(false); // D179: playing on closes the symbol info
	double now = self.play_now();
	switch (p.ses.state)
	{
		case READY: p.ses.start(now, p.ses.pos);
		case PAUSED: p.ses.resume(now);
		case FINISHED: p.ses.start(now, 0);
		default: p.ses.pause(now);
	}
	p.panel = NONE;
	self.play_flush();
}

<* D58 R: the run again from the start (of the loop, when one is on). *>
fn void App.play_restart(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session) return;
	self.info_close(false);
	p.ses.start(self.play_now(), p.loop_on ? self.bar_sec(p.loop_a) : 0);
	p.panel = NONE;
	self.play_flush();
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

fn void App.play_quit(&self)
{
	self.play_stop_sound();
	self.play_save_options();
	self.screen = SONGS; // D139: Quit goes to song select
}

<* Esc (D58 PAUSE_BACK) on the play screen. *>
fn void App.play_back(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session)
	{
		self.play_quit();
		return;
	}
	if (p.info_open)
	{
		self.info_close(); // D179: Esc closes the symbol info first
		return;
	}
	switch (p.panel)
	{
		case PAUSE:
			p.panel = NONE;
			p.ses.resume(self.play_now());
			self.play_flush();
		case FINISHED: self.play_quit();
		case NONE:
			if (p.bar_keys)
			{
				self.play_bar_close(); // D215: Esc closes the keyboard-opened control bar
			}
			else if (p.ses.state == READY)
			{
				self.play_quit();
			}
			else
			{
				self.play_pause_menu();
			}
	}
}

<* D157: a hand's mode, at once. *>
fn void App.play_set_hand(&self, Hand h, HandMode m)
{
	PlayScreen* p = &self.play_screen;
	p.hands[h.ordinal] = m;
	if (p.has_session) p.ses.set_hand(h, m, self.play_now());
	self.play_segment_follow();
	self.play_flush();
}

fn void App.play_set_tempo(&self, float pct)
{
	PlayScreen* p = &self.play_screen;
	p.tempo_pct = math::clamp(pct, 20.0f, 200.0f);
	if (p.has_session) p.ses.set_tempo(p.tempo_pct / 100.0, self.play_now());
	self.play_segment_follow();
	self.play_flush();
}

<* Rubato on/off: the timeline changes; the position is kept (as a play tick). *>
fn void App.play_set_rubato(&self, bool on)
{
	PlayScreen* p = &self.play_screen;
	if (on == p.tl.rubato) return;
	p.rubato = on;
	long tick = p.has_session ? p.ses.tick() : 0;
	RunState st = p.has_session ? p.ses.state : READY;
	p.tl.free();
	p.tl.build(&p.score, on);
	self.play_density();
	self.play_new_session(p.tl.sec_at(tick));
	if (st == RUNNING) self.play_toggle();
}

<* Play-context actions (D58). *>
fn void App.play_action(&self, Action a)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session || p.panel != NONE) return;
	switch (a)
	{
		case PLAY_PAUSE: self.play_toggle();
		case CONTROL_BAR: self.play_bar_open();
		case RESTART: self.play_restart();
		case TEMPO_UP: self.play_set_tempo(p.tempo_pct + 5);
		case TEMPO_DOWN: self.play_set_tempo(p.tempo_pct - 5);
		case METRONOME_TOGGLE:
			p.metronome = !p.metronome;
			p.ses.set_metronome(p.metronome, self.play_now());
		case CYCLE_HANDS:
			// D86: left alone -> right alone -> both (the other hand played for you, D68).
			HandMode r = p.hands[Hand.RIGHT.ordinal];
			HandMode l = p.hands[Hand.LEFT.ordinal];
			if (l == WAIT && r != WAIT)
			{
				self.play_set_hand(RIGHT, WAIT);
				self.play_set_hand(LEFT, LISTEN);
			}
			else if (r == WAIT && l != WAIT)
			{
				self.play_set_hand(LEFT, WAIT);
			}
			else
			{
				self.play_set_hand(LEFT, WAIT);
				self.play_set_hand(RIGHT, LISTEN);
			}
		default:
			self.play_practice_action(a); // loops, bars and segments (step 5)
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
	double now = self.play_now();
	if (ev.is_note_on())
	{
		if (p.panel != NONE)
		{
			p.ses.down[ev.data1] = true;
			return;
		}
		// Waiting at the start: playing the first chord starts the run.
		if (p.ses.state == READY && p.ses.waiting() && !p.ses.in_tempo()) p.ses.start(now, p.ses.pos);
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
	// D214: with the control bar open from the keyboard, the menu keys go to it and the other play keys still work.
	bool bar_keys = p.panel == NONE && p.bar_keys;
	self.set_binding_context(p.panel == NONE && !bar_keys ? bind::Context.PLAY : bind::Context.MENU, bar_keys);
	self.play_apply_range();
	RunState before = p.ses.state;
	p.ses.update(self.play_now());
	self.play_flush();
	if (p.ses.state == FINISHED && before != FINISHED)
	{
		self.info_close(false);
		p.panel = FINISHED;
		p.bar_keys = false;
		self.ui.nav_focus = self.ui.id(i18n::tr("play.restart"));
	}

	// Layout: minimap, title line, sheet, keyboard strip (D130; can be hidden in Settings).
	float strip_h = self.settings.play_keyboard ? math::clamp(h * 0.12f, 56.0f, 120.0f) : 0;
	gfx::Rect strip = { 12, h - strip_h - 12, w - 24, strip_h };
	float sheet_bottom = self.settings.play_keyboard ? strip.y - 12 : h - 12;
	gfx::Rect area = { 12, 64, w - 24, sheet_bottom - 64 };
	self.draw_play_sheet(area);
	if (self.settings.play_keyboard) self.draw_keyboard_strip(strip);
	self.draw_info_panel(area);
	self.draw_play_header(w);
	switch (p.panel)
	{
		case NONE: self.draw_play_bar(w);
		case PAUSE: self.draw_play_pause(w, h);
		case FINISHED: self.draw_play_finished(w, h);
	}
	self.draw_minimap(w);
}

const float MINIMAP_H = 12;

<* The whole piece along the top edge: notes per bar (pink right hand above, blue left below), the part played,
   the playhead. Click or drag to jump. *>
fn void App.draw_minimap(&self, float w)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	if (p.tl.length <= 0) return;
	bool over = u.in.my < MINIMAP_H && p.panel == NONE;
	float mh = MINIMAP_H;
	gfx::Rect r = { 0, 0, w, mh };
	self.r.rect(r, u.theme.well.fade(1.15f));
	double len = p.tl.length;
	foreach (i, &b : p.tl.bars)
	{
		double end = i + 1 < p.tl.bars.len() ? p.tl.bars[i + 1].sec : len;
		float x0 = (float)(b.sec / len) * w;
		float x1 = math::max((float)(end / len) * w, x0 + 1);
		float hr = p.density_r[i] * mh / 2;
		float hl = p.density_l[i] * mh / 2;
		if (hr > 0) self.r.rect({ x0, mh / 2 - hr, x1 - x0, hr }, u.theme.accent.with_alpha(0.75f));
		if (hl > 0) self.r.rect({ x0, mh / 2, x1 - x0, hl }, u.theme.accent2.with_alpha(0.75f));
	}
	self.draw_minimap_practice(w, mh);
	float px = (float)(math::clamp(p.ses.pos, 0.0, len) / len) * w;
	self.r.rect({ 0, 0, px, mh }, u.theme.text.fade(0.16f));
	self.r.rect({ px - 1, 0, 2, mh }, u.theme.text);
	// Seeking.
	if (over && u.in.pressed)
	{
		p.mini_dragging = true;
		p.drag_resume = p.ses.running();
		if (p.drag_resume) p.ses.pause(self.play_now());
	}
	if (p.mini_dragging)
	{
		p.ses.seek(math::clamp((double)(u.in.mx / w) * len, 0.0, len), self.play_now());
		if (!u.in.down)
		{
			p.mini_dragging = false;
			self.play_loop_left();
			if (p.drag_resume) p.ses.resume(self.play_now());
		}
		self.play_flush();
	}
}

fn String hand_mode_label(HandMode m) => i18n::tr(string::tformat("play.hand_%s", m.key));

fn void App.draw_play_header(&self, float w)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	// Without a title: the file's name, without its folder and extension.
	String title = p.score.title.len ? p.score.title : file_title(p.source);
	u.text_in(&self.fonts.bold, title, { 40, 16, w * 0.45f, 34 }, 24, u.theme.text);
	String state;
	switch (p.ses.state)
	{
		case READY: state = i18n::tr("play.ready");
		case PAUSED: state = i18n::tr("play.paused");
		case FINISHED: state = i18n::tr("play.finished");
		default: state = "";
	}
	long tick = p.ses.tick();
	int bar = p.tl.bars.len() ? (int)p.tl.bar_at(tick) : 0;
	String number = p.tl.bars.len() ? p.score.measures[p.tl.bars[bar].measure].number : "";
	String info = string::tformat(i18n::tr("play.info"), hand_mode_label(p.hands[Hand.RIGHT.ordinal]),
	                              hand_mode_label(p.hands[Hand.LEFT.ordinal]), p.tempo_pct, number, state);
	if (p.loop_on && p.loop_a >= 0) info = string::tformat("%s · %s %s", info, i18n::tr("play.loop"), self.bars_label(p.loop_a, p.loop_b));
	u.text_in(&self.fonts.regular, info, { w * 0.45f, 22, w * 0.55f - 40, 24 }, 16, u.theme.text_dim, 1);
	if (p.score.approximate_notation())
	{
		u.text_in(&self.fonts.regular, i18n::tr("sheet.approximate"), { 40, 44, w - 80, 18 }, 13, u.theme.bad);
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
	long tick = p.ses.tick();
	// D183: with the symbol info open the view (playhead included) may be moved left.
	p.info_shift += (p.info_shift_target - p.info_shift) * (1 - math::exp(-12 * u.dt));
	if (math::abs(p.info_shift_target - p.info_shift) < 0.3f) p.info_shift = p.info_shift_target;
	float head_x = playhead - p.info_shift;
	gfx::Rect info_rect = self.info_panel_rect(area);
	bool over_info = p.info_anim > 0 && u.mouse_over(info_rect);
	// Dragging the sheet moves the position (paused while dragging, going on when released); a press let go without
	// moving is a click on a symbol (D178). Right-dragging marks a loop (D170), dragging the loop's edges moves them
	// (D141).
	float bar_bottom = MINIMAP_H + (p.bar_open > 0.01f ? self.play_bar_height() * p.bar_open : 0);
	bool loop_took = !p.dragging && !over_info && self.play_loop_mouse(area, bar_bottom, head_x - e.x_at(math::max(tick, 0L)) * sp, sp);
	if (!loop_took && !over_info && p.panel == NONE && !p.mini_dragging && u.in.pressed && u.mouse_over(area) && u.in.my > bar_bottom)
	{
		p.dragging = true;
		p.drag_moved = false;
		p.drag_mx = u.in.mx;
		p.drag_my = u.in.my;
		p.drag_x = e.x_at(math::max(tick, 0L));
		p.press_item = self.play_item_at(u.in.mx, u.in.my, head_x - p.drag_x * sp, oy, sp);
		p.drag_resume = p.ses.running();
		if (p.drag_resume) p.ses.pause(self.play_now());
	}
	if (p.dragging)
	{
		if (math::abs(u.in.mx - p.drag_mx) > CLICK_SLOP || math::abs(u.in.my - p.drag_my) > CLICK_SLOP) p.drag_moved = true;
		if (p.drag_moved)
		{
			float x = p.drag_x - (u.in.mx - p.drag_mx) / sp;
			p.ses.seek(p.tl.sec_at(e.tick_at_x(math::clamp(x, 0.0f, e.width))), self.play_now());
		}
		if (!u.in.down)
		{
			p.dragging = false;
			if (p.drag_moved)
			{
				self.play_loop_left();
				if (p.drag_resume) p.ses.resume(self.play_now());
			}
			else
			{
				self.play_sheet_click(p.press_item, p.drag_resume);
			}
		}
		self.play_flush();
		tick = p.ses.tick();
	}
	float ox_view = playhead - e.x_at(math::max(tick, 0L)) * sp; // without the glide
	if (p.info_open && p.info_place)
	{
		p.info_shift_target = self.info_shift_for(area, ox_view, sp);
		p.info_place = false;
	}
	float ox = ox_view - p.info_shift;
	// D184: while paused, the symbol under the mouse lights up.
	int hover = -1;
	if ((p.info_open || !p.ses.running()) && p.panel == NONE && !p.dragging && !p.mini_dragging && !p.marking
	    && p.edge_drag == 0 && !over_info && u.mouse_over(area) && u.in.my > bar_bottom)
	{
		hover = self.play_item_at(u.in.mx, u.in.my, ox, oy, sp);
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
		if (m == MUTED || (m == LISTEN && p.ses.waiting())) inks[st] = dim;
	}
	self.r.push_clip(area);
	WaitChord* c = p.panel != FINISHED ? p.ses.current_chord() : null;
	if (c)
	{
		float cx = ox + e.x_at(c.tick) * sp;
		self.r.rounded_rect({ cx - 1.2f * sp, oy + (e.top - 0.5f) * sp, 3.6f * sp, (e.bottom - e.top + 1) * sp }, sp,
		                    u.theme.accent.with_alpha(0.10f));
	}
	self.draw_loop_range(ox, oy, sp);
	// D197: notes outside the player's keyboard in the faded ink.
	int lo;
	int hi;
	OutOfRange outside = { &p.score, 0, 127, dim };
	bool ranged = self.key_range(&lo, &hi);
	if (ranged) { outside.lo = lo; outside.hi = hi; }
	draw_engraving_inks(&self.r, &self.fonts, e, ox, oy, sp, x0, x1, inks, ranged ? &outside : null);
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
	self.r.rect({ head_x - 1, oy + (e.top - 1) * sp, 2, (e.bottom - e.top + 2) * sp }, u.theme.accent.with_alpha(0.7f));
	self.r.pop_clip();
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
		int staff = g.hand == RIGHT || e.staves < 2 ? 1 : 2;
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
	for (int k = 0; k < 128; k++)
	{
		if (!p.ses.down[k]) continue;
		if (targeted[k])
		{
			fill[k] = target[k];
		}
		else if (p.ses.waiting() && p.ses.running() && !p.ses.held_by_score((char)k))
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

fn bool App.play_bar_one_row(&self) => self.r.view_w >= 1760; // one row only where the tempo slider and all switches fit

<* Height of the control bar's controls (it hangs below the minimap): the controls, then loop and segments (D171). *>
fn float App.play_bar_height(&self)
{
	float row = math::round(self.ui.theme.widget_h * BAR_SCALE);
	float rows = self.play_bar_one_row() ? 2 : 3;
	return 8 * 2 + row * rows + self.ui.theme.spacing * (rows - 1);
}

const float BAR_SCALE = 0.8f; // the control bar's widgets are smaller than the menus'
const String BAR_TOGGLE_ID = "###play-toggle";

<* D212: Enter while playing opens the control bar for the keyboard, focus on Play/Pause; the music goes on (D213). *>
fn void App.play_bar_open(&self)
{
	PlayScreen* p = &self.play_screen;
	p.bar_keys = true;
	self.ui.nav_focus = self.ui.id(BAR_TOGGLE_ID);
	self.ui.nav_visible = true;
}

<* D215: closes the keyboard-opened control bar (it stays while the mouse is on it, as before). *>
fn void App.play_bar_close(&self)
{
	PlayScreen* p = &self.play_screen;
	p.bar_keys = false;
	p.bar_until = 0;
	self.ui.nav_focus = 0;
}

<*
 D158: the control bar (compact: one row on wide windows, two otherwise). It slides down when the mouse is near
 the top edge and stays while the mouse is on it (and a moment after).
*>
fn void App.draw_play_bar(&self, float w)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	float bar_h = self.play_bar_height();
	double t = gfx::time();
	bool near = u.in.my < BAR_TRIGGER || (p.bar_open > 0.5f && u.in.my < MINIMAP_H + bar_h + 16);
	if (near && !p.dragging) p.bar_until = t + BAR_LINGER;
	bool want = p.bar_keys || t < p.bar_until; // owner: only while hovered (or opened with Enter, D212)
	float k = 1 - math::exp(-14 * u.dt);
	p.bar_open += ((want ? 1.0f : 0.0f) - p.bar_open) * k;
	if (p.bar_open < 0.01f)
	{
		p.bar_open = 0;
		// Hidden: a small tab with a down arrow under the minimap shows that it comes down.
		float tw = 44;
		float th = 12;
		gfx::Rect tab = { (w - tw) / 2, MINIMAP_H, tw, th };
		self.r.rounded_rect({ tab.x, tab.y - 6, tab.w, tab.h + 6 }, 6, u.theme.bg_top.mix(gfx::rgba(0, 0, 0), 0.25f));
		Color ac = u.theme.text_dim;
		float cx = w / 2;
		float cy = tab.y + th / 2;
		self.r.line(cx - 6, cy - 2.5f, cx, cy + 2.5f, 2, ac);
		self.r.line(cx, cy + 2.5f, cx + 6, cy - 2.5f, 2, ac);
		return;
	}
	// Smaller widgets for this bar only.
	Theme saved = u.theme;
	defer u.theme = saved;
	u.theme.widget_h = math::round(saved.widget_h * BAR_SCALE);
	u.theme.text_size = math::round(saved.text_size * 0.9f);
	float row = u.theme.widget_h;
	// The bar slides out from under the minimap (which stays on top of it).
	gfx::Rect r = { 0, MINIMAP_H - bar_h * (1 - p.bar_open), w, bar_h };
	self.r.push_clip({ 0, MINIMAP_H, w, bar_h });
	defer self.r.pop_clip();
	self.r.rect(r, u.theme.bg_top.mix(gfx::rgba(0, 0, 0), 0.25f));
	self.r.rect({ 0, r.bottom() - 1, w, 1 }, u.theme.border);
	u.push_layout({ r.x + 12, r.y + 8, r.w - 24, r.h - 16 });
	bool one_row = self.play_bar_one_row();

	u.begin_row(row);
	bool running = p.ses.running();
	// A stable id (###) so the keyboard focus stays on it when Play turns into Pause.
	String toggle = string::tformat("%s%s", i18n::tr(running ? "play.pause" : "play.play"), BAR_TOGGLE_ID);
	if (u.button(toggle, 100, true)) self.play_toggle();
	if (u.button(i18n::tr("play.restart"), 100)) self.play_restart();
	u.space(16);
	// Each hand (D157).
	foreach (hand : (Hand[2]){ RIGHT, LEFT })
	{
		String name = i18n::tr(hand == RIGHT ? "play.right_hand" : "play.left_hand");
		gfx::Rect lr = u.next_rect(self.fonts.regular.measure(name, u.theme.text_size) + 4, row);
		u.text_in(u.font, name, lr, u.theme.text_size, hand_colour(u, hand), 0);
		foreach (m : HandMode::values)
		{
			String label = string::tformat("%s##%s-%s", hand_mode_label(m), hand == RIGHT ? "rh" : "lh", m.key);
			if (u.button(label, 0, p.hands[hand.ordinal] == m)) self.play_set_hand(hand, m);
		}
		u.space(16);
	}
	if (!one_row)
	{
		u.end_row();
		u.begin_row(row);
	}
	Layout* l = u.layout();
	float tempo_w = math::clamp(l.area.right() - l.x - 490, 220.0f, 340.0f);
	u.push_layout({ l.x, l.y, tempo_w, row });
	float tempo = p.tempo_pct;
	if (u.slider(i18n::tr("play.tempo"), &tempo, 20, 200, "%.0f %%", 5)) self.play_set_tempo(tempo);
	u.pop_layout();
	bool metro = p.metronome;
	if (u.toggle(i18n::tr("play.metronome"), &metro, 170))
	{
		p.metronome = metro;
		p.ses.set_metronome(metro, self.play_now());
		self.play_flush();
	}
	bool rubato = p.rubato;
	if (u.toggle(i18n::tr("play.rubato"), &rubato, 140)) self.play_set_rubato(rubato);
	// D194: the keyboard strip, the same setting as in Settings.
	u.toggle(i18n::tr("play.keyboard"), &self.settings.play_keyboard, 150);
	u.end_row();
	self.draw_practice_row(row);
	u.pop_layout();
}

fn gfx::Rect centred(float w, float h, float pw, float ph) => { (w - pw) / 2, (h - ph) / 2, pw, ph };

fn void App.play_dim(&self, float w, float h) => self.r.rect({ 0, 0, w, h }, self.ui.theme.overlay);

<* D139/D161: Continue / Restart / Quit (the settings are in the control bar, D158). *>
fn void App.draw_play_pause(&self, float w, float h)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	self.play_dim(w, h);
	u.begin_panel(centred(w, h, 360, 210), i18n::tr("play.paused"));
	if (u.button(i18n::tr("play.continue"), 0, true))
	{
		p.panel = NONE;
		p.ses.resume(self.play_now());
		self.play_flush();
	}
	if (u.button(i18n::tr("play.restart"))) self.play_restart();
	if (u.button(i18n::tr("play.quit"))) self.play_quit();
	u.end_panel();
}

fn void App.draw_play_finished(&self, float w, float h)
{
	Ui* u = &self.ui;
	u.begin_panel(centred(w, h, 360, 170), i18n::tr("play.finished"));
	if (u.button(i18n::tr("play.restart"), 0, true)) self.play_restart();
	if (u.button(i18n::tr("play.quit"))) self.play_quit();
	u.end_panel();
}

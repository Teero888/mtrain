// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Song select (D80, D122, D175-D177): an osu!-style carousel of the library on the right (search, sort by title,
 composer or last played), the selected piece on the left in a panel half the screen wide (D244): what it is, Play
 and Remove (with a confirm), and its setup for the run (D240, song_setup.c3: hands, tempo, metronome, rubato, the
 bars to play on a sheet music preview, saved segments). The selected piece is loaded in the background like the
 file browser's preview, into the play screen's state (so Play starts at once), and plays softly as a preview,
 fading in (D176): the marked bars, or from the start (D247).

 Keys (the search field always takes letters, so the screen handles its own keys like the file browser, D102):
 up / down (and Ctrl+P / Ctrl+N) pick a piece, Page Up / Page Down jump, Enter plays, Delete (with an empty search)
 removes, Esc clears the search or goes back to the main menu.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::library, mtrain::score, mtrain::i18n, mtrain::play, mtrain::audio, mtrain::store, mtrain::store::paths, mtrain::stats;
import glfw, std::io, std::math, std::sort, std::time, std::collections::list;

const String SONGS_SEARCH = "##songs-search";
const String SONGS_LIST = "##songs-list";
const double PREVIEW_DELAY = 0.35;  // a selection must stay this long before its preview loads
const double PREVIEW_FADE = 1.5;    // seconds of fade-in
const double PREVIEW_GAIN = 0.55;   // "softly": velocities scaled by this
const float CARD_H = 72;

enum SongSort : char (String key)
{
	TITLE { "songs.sort_title" },
	COMPOSER { "songs.sort_composer" },
	LAST_PLAYED { "songs.sort_last_played" },
}

struct SongSelect
{
	DString search;
	SongSort sort;
	List{int} shown;       // indices into Library.entries: filtered and sorted
	String selected;       // hash ("" = none), owned
	float scroll;          // carousel position in cards (glides to the selected one)
	bool entered;          // shown last frame
	bool confirm_remove;
	String status;         // owned
	bool status_bad;
	// Loading the selected piece (into the play screen's state) and the D176 preview
	PreviewLoader loader;
	ulong gen;
	String loading;        // hash requested ("" = none), owned
	double changed_at;     // UI time the selection changed
	Session ses;           // the preview, on the play screen's timeline
	bool has_session;
	double started;        // audio clock when it started
}

fn void SongSelect.init(&self)
{
	*self = {};
	self.search.init(mem);
	self.shown.init(mem);
	self.selected = "".copy(mem);
	self.loading = "".copy(mem);
	self.status = "".copy(mem);
}

fn void SongSelect.drop_preview(&self)
{
	if (self.has_session) self.ses.free();
	self.has_session = false;
}

fn void SongSelect.free(&self)
{
	self.loader.stop();
	self.drop_preview();
	self.search.free();
	self.shown.free();
	foreach (s : (String[*]){ self.selected, self.loading, self.status }) free(s);
}

fn void SongSelect.set_status(&self, String s, bool bad)
{
	free(self.status);
	self.status = s.copy(mem);
	self.status_bad = bad;
}

<* After an import: the piece is selected in song select, with the outcome as its status line. *>
fn void App.songs_imported(&self, String hash, String status, bool bad)
{
	SongSelect* ss = &self.songs;
	ss.set_status(status, bad);
	ss.search.clear();
	self.songs_refresh();
	self.songs_select(hash);
	ss.scroll = (float)math::max(self.songs_index(), 0);
}

<* Opens song select (the main menu's Play). *>
fn void App.songs_open(&self)
{
	self.screen = SONGS;
}

<* The first frame on the screen: the list, the search field takes letters, the carousel takes up / down. *>
fn void App.songs_enter(&self)
{
	SongSelect* ss = &self.songs;
	ss.loader.start();
	self.songs_refresh();
	ss.scroll = (float)self.songs_index();
	self.ui.focus = self.ui.id(SONGS_SEARCH);
	self.ui.nav_focus = self.ui.id(SONGS_LIST);
	ss.changed_at = gfx::time() - PREVIEW_DELAY; // the preview starts at once
	free(ss.loading);
	ss.loading = "".copy(mem);
}

<* Leaving the screen: the preview stops, the setup is saved. *>
fn void App.songs_leave(&self)
{
	SongSelect* ss = &self.songs;
	self.songs_stop_preview();
	if (self.play_screen.loaded) self.play_save_options();
	ss.confirm_remove = false;
	if (self.ui.focus == self.ui.id(SONGS_SEARCH)) self.ui.focus = 0;
}

fn String song_sub(library::Entry* e)
{
	int secs = (int)e.duration_s;
	String fmt = e.format == "musicxml" ? "MusicXML" : "MIDI";
	if (e.composer.len) return string::tformat("%s  ·  %s  ·  %d:%02d", e.composer, fmt, secs / 60, secs % 60);
	return string::tformat("%s  ·  %d:%02d", fmt, secs / 60, secs % 60);
}

<* The carousel's pieces: those matching the search (title or composer), in the chosen order (D175). *>
fn void App.songs_refresh(&self)
{
	SongSelect* ss = &self.songs;
	ss.shown.clear();
	String q = ss.search.str_view().trim();
	foreach (i, &e : self.library.entries)
	{
		if (q.len && !ui::contains_nocase(e.title, q) && !ui::contains_nocase(e.composer, q)) continue;
		ss.shown.push((int)i);
	}
	library::Entry[] es = self.library.entries.array_view();
	// Insertion sort (libraries are small) with the entries at hand.
	int[] v = ss.shown.array_view();
	for (sz a = 1; a < v.len; a++)
	{
		int x = v[a];
		sz b = a;
		while (b > 0 && song_before(&es[x], &es[v[b - 1]], ss.sort))
		{
			v[b] = v[b - 1];
			b--;
		}
		v[b] = x;
	}
	if (self.songs_index() < 0)
	{
		self.songs_select(v.len ? es[v[0]].hash : "");
	}
}

fn bool song_before(library::Entry* a, library::Entry* b, SongSort sort)
{
	switch (sort)
	{
		case COMPOSER:
			int c = compare_nocase(a.composer, b.composer);
			if (c != 0) return c < 0;
		case LAST_PLAYED:
			if (a.last_played != b.last_played) return a.last_played > b.last_played; // recent first, never last
		default:
			break;
	}
	return compare_nocase(a.title, b.title) < 0;
}

fn int compare_nocase(String a, String b)
{
	for (sz i = 0; i < math::min(a.len, b.len); i++)
	{
		char x = a[i] >= 'A' && a[i] <= 'Z' ? a[i] + 32 : a[i];
		char y = b[i] >= 'A' && b[i] <= 'Z' ? b[i] + 32 : b[i];
		if (x != y) return (int)x - (int)y;
	}
	return (int)a.len - (int)b.len;
}

<* The selected piece's position in the carousel (-1 = not shown). *>
fn int App.songs_index(&self)
{
	SongSelect* ss = &self.songs;
	foreach (i, k : ss.shown) if (self.library.entries[k].hash == ss.selected) return (int)i;
	return -1;
}

fn void App.songs_select(&self, String hash)
{
	SongSelect* ss = &self.songs;
	if (ss.selected == hash) return;
	free(ss.selected);
	ss.selected = hash.copy(mem);
	ss.changed_at = gfx::time();
	ss.confirm_remove = false;
	// The preview of the old one stops at once; its setup is kept.
	self.songs_stop_preview();
	if (self.play_screen.loaded) self.play_save_options();
	free(ss.loading);
	ss.loading = "".copy(mem);
}

fn void App.songs_move(&self, int by)
{
	SongSelect* ss = &self.songs;
	int n = (int)ss.shown.len();
	if (n == 0) return;
	int i = math::clamp(math::max(self.songs_index(), 0) + by, 0, n - 1);
	self.songs_select(self.library.entries[ss.shown[i]].hash);
}

<* Play: the run with the setup (D224, D240); the piece is read now if it isn't loaded yet. *>
fn void App.songs_play(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = self.library.find(ss.selected);
	if (!e) return;
	if (!self.songs_loaded() && !self.play_load(e.file, e.dir))
	{
		ss.set_status(self.play_screen.error, true);
		return;
	}
	self.songs_leave();
	self.library.touch_played(e.hash);
	self.play_start_run();
}

fn void App.songs_remove(&self)
{
	SongSelect* ss = &self.songs;
	library::Entry* e = self.library.find(ss.selected);
	ss.confirm_remove = false;
	if (!e) return;
	int at = self.songs_index();
	String title = e.title.tcopy();
	self.songs_stop_preview();
	if (self.songs_loaded()) self.play_screen.free(); // its folder goes
	if (catch err = self.library.remove(ss.selected))
	{
		ss.set_status(string::tformat(i18n::tr("songs.remove_failed"), title, err), true);
		return;
	}
	ss.set_status(string::tformat(i18n::tr("songs.removed"), title), false);
	free(ss.selected);
	ss.selected = "".copy(mem);
	self.songs_refresh();
	// The next piece takes its place.
	if (ss.shown.len()) self.songs_select(self.library.entries[ss.shown[math::clamp(at, 0, (int)ss.shown.len() - 1)]].hash);
}

// ---------------------------------------------------------------------------------------------
// D176 preview

<* The selected piece is the one loaded on the play screen. *>
fn bool App.songs_loaded(&self)
{
	SongSelect* ss = &self.songs;
	PlayScreen* p = &self.play_screen;
	if (!p.loaded || !ss.selected.len) return false;
	library::Entry* e = self.library.find(ss.selected);
	return e && p.source == e.file;
}

<* Loads the selection once it has settled (in the background), then plays its preview. *>
fn void App.songs_preview(&self)
{
	SongSelect* ss = &self.songs;
	double t = gfx::time();
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	if (e && ss.loading != ss.selected && t - ss.changed_at >= PREVIEW_DELAY)
	{
		free(ss.loading);
		ss.loading = ss.selected.copy(mem);
		if (self.songs_loaded())
		{
			self.songs_restart_preview();
		}
		else
		{
			ss.gen = ss.loader.request(e.file);
		}
	}
	if (e && ss.loading == ss.selected && !self.songs_loaded())
	{
		bool ok;
		fault err;
		Score s;
		if (ss.loader.take(ss.gen, &s, &ok, &err))
		{
			if (ok)
			{
				self.play_load_score(s, e.file, e.dir);
				self.songs_restart_preview();
			}
			else
			{
				ss.set_status(string::tformat(i18n::tr("common.read_failed"), e.file, err), true);
			}
		}
	}
	if (!ss.has_session) return;
	ss.ses.update(self.play_now());
	self.songs_flush();
}

<* D247: the preview plays the marked bars once (or the piece from its start), softly. *>
fn void App.songs_restart_preview(&self)
{
	SongSelect* ss = &self.songs;
	PlayScreen* p = &self.play_screen;
	self.songs_stop_preview();
	if (!p.loaded || self.screen != SONGS) return;
	ss.ses.init(&p.tl, LISTEN, LISTEN, 1, false);
	ss.has_session = true;
	ss.ses.set_end(self.run_to());
	double now = self.play_now();
	ss.ses.start(now, self.run_from());
	ss.started = now;
	self.songs_flush();
}

fn void App.songs_stop_preview(&self)
{
	SongSelect* ss = &self.songs;
	if (!ss.has_session) return;
	self.play_stop_sound();
	ss.drop_preview();
}

<* What the preview wants to sound, softer and fading in, without clicks. *>
fn void App.songs_flush(&self)
{
	SongSelect* ss = &self.songs;
	if (self.audio)
	{
		Audio* a = self.audio;
		foreach (&o : ss.ses.out)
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
				case NOTE_ON:
					double fade = math::clamp((o.at - ss.started) / PREVIEW_FADE, 0.15, 1.0);
					char v = (char)math::clamp((double)o.b * PREVIEW_GAIN * fade, 1.0, 127.0);
					a.schedule({ .kind = NOTE_ON, .channel = o.channel, .a = o.a, .b = v }, frame);
				case NOTE_OFF: a.schedule({ .kind = NOTE_OFF, .channel = o.channel, .a = o.a }, frame);
				case PEDAL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = 64, .b = o.a ? (char)127 : (char)0 }, frame);
				case CONTROL: a.schedule({ .kind = CONTROL, .channel = o.channel, .a = o.a, .b = o.b }, frame);
				case CLICK: break;
			}
		}
	}
	ss.ses.out.clear();
}

// ---------------------------------------------------------------------------------------------
// Drawing

fn void App.draw_song_select(&self)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	// The key that brought us here must not act here too.
	bool fresh = !ss.entered;
	if (fresh) self.songs_enter();
	ss.entered = true;
	u.background();
	float w = self.r.view_w;
	float h = self.r.view_h;
	ulong search_id = u.id(SONGS_SEARCH);
	ulong list_id = u.id(SONGS_LIST);
	// Letters always search (and the field keeps the keys from the bindings, also under the remove dialog).
	if (u.focus == 0) u.focus = search_id;
	if (!fresh) self.songs_keys(list_id);
	if (self.screen != SONGS) return; // left by a key
	self.songs_preview();
	// D177: under the remove dialog the screen gets no input.
	bool modal = ss.confirm_remove;
	UiInput saved;
	if (modal) saved = u.suspend_input();

	String heading = i18n::tr("screen.songs");
	u.text_in(&self.fonts.bold, heading, { 40, 16, 400, 34 }, 26, u.theme.text);
	// D276: everything played, beside the heading.
	Totals all = self.history.totals();
	float after = 40 + self.fonts.bold.measure(heading, 26) + 24;
	u.text_in(&self.fonts.regular, string::tformat(i18n::tr("songs.all_totals"), played_time(all.seconds), all.attempts),
	          { after, 20, math::max(w * 0.55f - after - 16, 0.0f), 28 }, 15, u.theme.text_dim);
	// Search and sort (top right); D244: the panel takes about half the screen.
	float right_x = w * 0.55f;
	u.push_layout({ right_x, 18, w - right_x - 40, u.theme.widget_h });
	u.begin_row(u.theme.widget_h);
	Layout* l = u.layout();
	u.push_layout({ l.x, l.y, math::max(200.0f, l.area.w - 470), u.theme.widget_h });
	if (u.text_input(SONGS_SEARCH, &ss.search, i18n::tr("songs.search"), keep_focus: true, nav: false)) self.songs_refresh();
	u.pop_layout();
	foreach (srt : SongSort::values)
	{
		String label = string::tformat("%s##sort-%s", i18n::tr(srt.key), srt.key);
		if (u.button(label, 0, ss.sort == srt))
		{
			ss.sort = srt;
			self.songs_refresh();
		}
	}
	u.end_row();
	u.pop_layout();

	gfx::Rect details = { 40, 72, right_x - 64, h - 112 };
	gfx::Rect carousel = { right_x, 72, w - right_x - 24, h - 112 };
	self.draw_song_carousel(carousel, list_id);
	self.draw_song_details(details);
	if (ss.status.len)
	{
		u.text_in(&self.fonts.regular, ss.status, { 40, h - 36, w - 260, 22 }, 15, ss.status_bad ? u.theme.bad : u.theme.good);
	}
	if (modal)
	{
		u.resume_input(saved);
		self.draw_remove_confirm(w, h);
	}
}

<* Pause/back: cancels the remove dialog, else stops editing a setup field (D101), else clears the search, else goes
   to the main menu. *>
fn void App.songs_back(&self)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	if (ss.confirm_remove)
	{
		ss.confirm_remove = false;
	}
	else if (u.focus != 0 && u.focus != u.id(SONGS_SEARCH))
	{
		u.focus = 0;
	}
	else if (ss.search.len())
	{
		ss.search.clear();
		self.songs_refresh();
	}
	else
	{
		self.songs_leave();
		self.screen = MENU;
		u.nav_focus = u.id(i18n::tr("menu.play"));
	}
}

<* Keys of the screen (bindings are off while the search field has the letters, as in the file browser; only
   Pause/back gets through, handle_global_keys). *>
fn void App.songs_keys(&self, ulong list_id)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	if (ss.confirm_remove)
	{
		// The dialog: Enter removes (Pause/back cancels, songs_back).
		if (u.key_pressed(glfw::KEY_ENTER) || u.key_pressed(glfw::KEY_KP_ENTER)) self.songs_remove();
		return;
	}
	foreach (k : u.in.keys[:u.in.key_count])
	{
		bool ctrl = k.mods == glfw::MOD_CONTROL;
		switch (k.key)
		{
			case glfw::KEY_UP: if (k.mods == 0) self.songs_move(-1);
			case glfw::KEY_DOWN: if (k.mods == 0) self.songs_move(1);
			case glfw::KEY_P: if (ctrl) self.songs_move(-1);
			case glfw::KEY_N: if (ctrl) self.songs_move(1);
			case glfw::KEY_PAGE_UP: self.songs_move(-6);
			case glfw::KEY_PAGE_DOWN: self.songs_move(6);
			case glfw::KEY_TAB: if (k.mods == 0) { u.nav(NEXT); } else if (k.mods == glfw::MOD_SHIFT) { u.nav(PREV); }
			case glfw::KEY_ENTER:
			case glfw::KEY_KP_ENTER:
				if (k.mods != 0) break;
				if (u.nav_focus == list_id || u.nav_focus == 0) { self.songs_play(); } else { u.nav_confirm(); }
				return;
			case glfw::KEY_DELETE:
				if (k.mods == 0 && ss.search.len() == 0 && ss.selected.len) ss.confirm_remove = true;
			default: break;
		}
	}
}

fn void App.draw_song_carousel(&self, gfx::Rect area, ulong list_id)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	u.nav_item(list_id, area);
	if (u.nav_take(list_id, UP)) self.songs_move(-1);
	if (u.nav_take(list_id, DOWN)) self.songs_move(1);
	if (u.nav_activated(list_id)) self.songs_play();
	int n = (int)ss.shown.len();
	if (n == 0)
	{
		String msg = self.library.entries.len() ? i18n::tr("songs.no_match") : i18n::tr("songs.empty");
		u.text_in(&self.fonts.regular, msg, { area.x, area.y + area.h / 2 - 20, area.w, 40 }, 18, u.theme.text_dim, 1);
		return;
	}
	if (u.mouse_over(area) && u.in.scroll != 0 && !ss.confirm_remove) self.songs_move(u.in.scroll > 0 ? -1 : 1);
	int sel = math::max(self.songs_index(), 0);
	float k = 1 - math::exp(-12 * u.dt);
	ss.scroll += ((float)sel - ss.scroll) * k;
	if (math::abs((float)sel - ss.scroll) < 0.001f) ss.scroll = (float)sel;
	float pitch = CARD_H + 10;
	float centre = area.y + area.h / 2 - CARD_H / 2;
	self.r.push_clip(area);
	int first = math::max(0, (int)math::floor(ss.scroll - area.h / pitch / 2) - 1);
	int last = math::min(n - 1, (int)math::ceil(ss.scroll + area.h / pitch / 2) + 1);
	for (int i = first; i <= last; i++)
	{
		library::Entry* e = &self.library.entries[ss.shown[i]];
		float d = (float)i - ss.scroll;
		float y = centre + d * pitch;
		// osu!-like: the selected card stands out to the left, the others curve away to the right.
		float inset = 40 + math::min(math::abs(d), 5.0f) * math::min(math::abs(d), 5.0f) * 6;
		bool selected = i == sel;
		gfx::Rect card = { area.x + inset - (selected ? 30 : 0), y, area.w - inset + (selected ? 30 : 0), CARD_H };
		bool over = u.mouse_over(card) && u.mouse_over(area) && !ss.confirm_remove;
		Color bg = selected ? u.theme.accent.mix(u.theme.bg_top, 0.55f) : u.theme.panel.mix(u.theme.bg_top, over ? 0.0f : 0.25f);
		self.r.rounded_rect(card, 12, bg);
		if (selected) self.r.rounded_rect({ card.x, card.y, 6, card.h }, 3, u.theme.accent);
		u.text_in(&self.fonts.bold, e.title, { card.x + 22, card.y + 10, card.w - 40, 28 }, 20, u.theme.text);
		u.text_in(&self.fonts.regular, song_sub(e), { card.x + 22, card.y + 40, card.w - 40, 22 }, 15, u.theme.text_dim);
		if (over && u.in.pressed)
		{
			if (selected)
			{
				self.songs_play();
				self.r.pop_clip();
				return;
			}
			self.songs_select(e.hash);
		}
	}
	self.r.pop_clip();
	u.nav_ring(list_id, area, 12);
}

fn void App.draw_song_details(&self, gfx::Rect area)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	library::Entry* e = ss.selected.len ? self.library.find(ss.selected) : null;
	u.begin_panel(area, i18n::tr("songs.details"));
	if (!e)
	{
		u.label(i18n::tr("songs.import_hint"), u.theme.text_dim);
		if (u.button(i18n::tr("menu.import"), 0, true)) self.open_file_browser();
		u.end_panel();
		return;
	}
	u.label(e.title, u.theme.text, 24);
	if (e.composer.len) u.label(e.composer, u.theme.text_dim, 17);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("songs.play"), 160, true)) self.songs_play();
	if (self.songs_loaded() && u.button(i18n::tr("history.open"), 0)) self.history_open(SONGS); // D260
	if (u.button(i18n::tr("songs.remove"), 0)) ss.confirm_remove = true;
	u.end_row();
	int secs = (int)e.duration_s;
	String facts = string::tformat(i18n::tr("songs.facts"), e.format == "musicxml" ? "MusicXML" : "MIDI", e.measures,
	                               secs / 60, secs % 60, e.right_notes, e.left_notes);
	String played = i18n::tr("songs.never_played");
	if (e.last_played > 0)
	{
		long ago = (long)time::now().to_seconds() - e.last_played;
		if (ago < 3600) { played = string::tformat(i18n::tr("songs.played_minutes"), math::max(ago / 60, 1L)); }
		else if (ago < 86400) { played = string::tformat(i18n::tr("songs.played_hours"), ago / 3600); }
		else { played = string::tformat(i18n::tr("songs.played_days"), ago / 86400); }
	}
	u.label(string::tformat("%s  ·  %s", facts, played), u.theme.text_dim, 15);
	if (self.songs_loaded()) self.draw_song_history();
	u.space(4);
	// D240: the setup for the run.
	if (self.songs_loaded())
	{
		self.draw_song_setup();
	}
	else
	{
		gfx::Rect rest = u.next_rect(0, math::max(100.0f, u.layout().area.bottom() - u.layout().y));
		self.r.rounded_rect(rest, 10, u.theme.well);
		u.text_in(&self.fonts.regular, i18n::tr("songs.loading"), rest, 16, u.theme.text_dim, 0.5f);
	}
	u.end_panel();
}

<* D177: removing asks first. *>
fn void App.draw_remove_confirm(&self, float w, float h)
{
	Ui* u = &self.ui;
	SongSelect* ss = &self.songs;
	library::Entry* e = self.library.find(ss.selected);
	if (!e)
	{
		ss.confirm_remove = false;
		return;
	}
	self.r.rect({ 0, 0, w, h }, u.theme.overlay);
	u.begin_panel(centred(w, h, 520, 230), i18n::tr("songs.remove_title"));
	u.label(string::tformat(i18n::tr("songs.remove_question"), e.title), u.theme.text);
	u.label(i18n::tr("songs.remove_note"), u.theme.text_dim, 15);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("songs.remove"), 160, true)) self.songs_remove();
	if (u.button(i18n::tr("songs.cancel"), 160)) ss.confirm_remove = false;
	u.end_row();
	u.end_panel();
}

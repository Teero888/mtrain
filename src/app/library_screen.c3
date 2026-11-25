// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::library, mtrain::score, mtrain::i18n;
import std::io, std::math;

<* Library test screen (step h): import by path or drag & drop, list, details with a piano-roll preview. *>
struct LibraryScreenState
{
	DString path;
	String status;
	bool status_bad;
	String selected;   // hash of the selected piece ("" = none), owned
	Score preview;
	bool preview_loaded;
	float view_seconds; // preview window length
	float view_offset;  // 0..1 position of the window in the piece
}

fn void LibraryScreenState.init(&self)
{
	*self = { .view_seconds = 20 };
	self.path.init(mem);
}

fn void LibraryScreenState.free(&self)
{
	self.path.free();
	if (self.status.len) free(self.status);
	if (self.selected.len) free(self.selected);
	if (self.preview_loaded) self.preview.free();
}

fn void LibraryScreenState.set_status(&self, String s, bool bad)
{
	if (self.status.len) free(self.status);
	self.status = s.copy(mem);
	self.status_bad = bad;
}

fn void App.import_path(&self, String p)
{
	LibraryScreenState* st = &self.library_screen;
	sz before = self.library.entries.len();
	String? hash = self.library.add_file(p);
	if (catch err = hash)
	{
		st.set_status(string::tformat(i18n::tr("library.failed"), p, err), true);
		self.songs.set_status(st.status, true);
		if (self.audio) self.audio.ui_sound(COMBO_BREAK);
		return;
	}
	defer free(hash);
	bool dup = self.library.entries.len() == before;
	library::Entry* e = self.library.find(hash);
	st.set_status(string::tformat(i18n::tr(dup ? "library.duplicate" : "library.imported"), e ? e.title : p), false);
	if (self.audio && !dup) self.audio.ui_sound(CONFIRM);
	self.select_piece(hash);
	self.songs_imported(hash, st.status, false);
}

<* D15: files dropped onto the window are imported into the library. *>
fn void App.handle_dropped_files(&self)
{
	if (self.win.dropped.len() == 0) return;
	String[] paths = self.win.take_dropped(tmem);
	foreach (p : paths)
	{
		self.import_path(p);
		free(p);
	}
	if (self.screen != LIBRARY) self.screen = SONGS; // the developer's library screen stays
}

fn void App.select_piece(&self, String hash)
{
	LibraryScreenState* st = &self.library_screen;
	if (st.selected == hash) return;
	if (st.selected.len) free(st.selected);
	st.selected = hash.copy(mem);
	if (st.preview_loaded) st.preview.free();
	st.preview_loaded = false;
	st.view_offset = 0;
	library::Entry* e = self.library.find(hash);
	if (!e) return;
	if (catch err = self.library.load_score(e, &st.preview))
	{
		st.set_status(string::tformat(i18n::tr("library.failed"), e.title, err), true);
		return;
	}
	st.preview_loaded = true;
}

fn void App.draw_library(&self)
{
	Ui* u = &self.ui;
	LibraryScreenState* st = &self.library_screen;
	u.background();
	float w = math::min(self.r.view_w - 80, 1400.0f);
	float x = (self.r.view_w - w) / 2;
	float left_w = w * 0.36f;
	float h = self.r.view_h - 100;

	u.begin_panel({ x, 40, left_w, h }, i18n::tr("library.title"));
	bool submitted;
	u.text_input("##import-path", &st.path, i18n::tr("library.path_placeholder"), &submitted);
	if (submitted && st.path.len() > 0) self.import_path(st.path.str_view().trim());
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("library.browse"), 0, true)) self.open_file_browser();
	if (u.button(i18n::tr("library.import"), 0, false, st.path.len() == 0)) self.import_path(st.path.str_view().trim());
	u.end_row();
	u.label(i18n::tr("library.drop_hint"), u.theme.text_dim, 14);
	if (st.status.len) u.label(st.status, st.status_bad ? u.theme.bad : u.theme.good, 14);
	gfx::Rect list = u.next_rect(0, math::max(100.0f, u.layout().area.bottom() - u.layout().y));
	u.begin_scroll("library-list", list);
	if (self.library.entries.len() == 0) u.label(i18n::tr("library.empty"), u.theme.text_dim);
	foreach (&e : self.library.entries)
	{
		String label = string::tformat("%s##%s", e.title, e.hash);
		if (u.selectable(label, st.selected == e.hash, 52)) self.select_piece(e.hash);
	}
	u.end_scroll(list);
	u.end_panel();

	gfx::Rect right = { x + left_w + 24, 40, w - left_w - 24, h };
	u.begin_panel(right, i18n::tr("library.details"));
	library::Entry* e = st.selected.len ? self.library.find(st.selected) : null;
	if (!e)
	{
		u.label(i18n::tr("library.select"), u.theme.text_dim);
		u.end_panel();
		return;
	}
	u.label(e.title, u.theme.text, 22);
	if (e.composer.len) u.label(e.composer, u.theme.text_dim, 16);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("library.play"), 0, true)) self.play_open(e.file, e.dir);
	u.end_row();
	u.label(string::tformat("%s  ·  %d notes (right %d, left %d)  ·  %d measures  ·  %d:%02d",
	        e.format, e.notes, e.right_notes, e.left_notes, e.measures, (int)e.duration_s / 60, (int)e.duration_s % 60),
	        u.theme.text_dim, 15);
	u.label(string::tformat("range %s - %s  ·  %s", midi_name(e.range_lo), midi_name(e.range_hi), e.hash[:16]),
	        u.theme.text_dim, 15);
	if (st.preview_loaded)
	{
		double total = st.preview.duration_seconds();
		u.slider("Position##lib-pos", &st.view_offset, 0, 1, "%.2f");
		gfx::Rect roll = u.next_rect(0, math::max(120.0f, u.layout().area.bottom() - u.layout().y));
		draw_piano_roll(&self.r, u, &st.preview, roll, st.view_offset * math::max(0.0, total - st.view_seconds), st.view_seconds);
	}
	u.end_panel();
}

fn String midi_name(int n)
{
	const String[12] NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
	return string::tformat("%s%d", NAMES[math::clamp(n, 0, 127) % 12], n / 12 - 1);
}

<* Notes as blocks over time (x) and pitch (y): right hand pink, left hand blue (checks the hand split, D23). *>
fn void draw_piano_roll(Renderer* r, Ui* u, Score* s, gfx::Rect area, double t0, double seconds)
{
	r.rounded_rect(area, 10, gfx::rgba(10, 10, 18, 200));
	int lo, hi;
	s.pitch_range(&lo, &hi);
	lo -= 2;
	hi += 2;
	float row_h = area.h / (float)(hi - lo + 1);
	r.push_clip(area);
	// Octave lines at every C.
	for (int p = lo; p <= hi; p++)
	{
		if (p % 12 != 0) continue;
		float y = area.bottom() - (float)(p - lo + 1) * row_h;
		r.rect({ area.x, y + row_h, area.w, 1 }, u.theme.border);
		r.text(u.font, midi_name(p), area.x + 4, y, 12, u.theme.text_dim);
	}
	double t1 = t0 + seconds;
	// As played (D151): the file's own timing; continuations of tied notes are part of their first piece.
	foreach (&n : s.notes)
	{
		if (n.is_continuation()) continue;
		double ns = s.tick_to_seconds(n.perf_tick);
		if (s.tick_to_seconds(n.tick) > t1 + 1) break; // notes are sorted by written tick, close to the played one
		if (ns > t1) continue;
		double ne = s.tick_to_seconds(n.perf_tick + math::max(n.perf_duration, (long)s.ppq / 16));
		if (ne < t0) continue;
		float x0 = area.x + (float)((ns - t0) / seconds) * area.w;
		float x1 = area.x + (float)((ne - t0) / seconds) * area.w;
		float y = area.bottom() - (float)(n.midi - lo + 1) * row_h;
		Color c = n.hand == RIGHT ? u.theme.accent : u.theme.accent2;
		r.rounded_rect({ x0, y, math::max(x1 - x0, 2.0f), math::max(row_h - 1, 2.0f) }, math::min(3.0f, row_h / 2), c);
	}
	r.pop_clip();
	r.text(u.font, string::tformat("%.1f s - %.1f s", t0, t1), area.right() - 110, area.y + 6, 13, u.theme.text_dim);
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::store, mtrain::store::dirs, mtrain::i18n;
import std::io, std::math, std::collections::list;

<* Settings test screen (step f): folders, live-editable settings, Save / Reload / Defaults. *>
struct SettingsScreenState
{
	String status;       // owned
	bool status_bad;
	double status_time;
	DString[ui::THEME_COLORS] color_text; // theme colour hex fields
	bool color_text_init;
	// D188: the colour picker popup
	bool picker_open;
	int pick_index;      // the colour being picked (store::THEME_KEYS)
	float pick_h, pick_s, pick_v, pick_a;
	Color pick_old;      // its colour when the picker opened (click "Before" to go back)
	float ui_scale_edit; // D97: the slider's value; applied when the mouse lets go
	float ui_scale_seen; // settings.ui_scale as last seen here (detects changes from elsewhere)
}

// D106: the FPS cap slider runs from 30 to 1000 in steps of 10; one more step to the right is "Unlimited".
const float FPS_MIN = 30;
const float FPS_MAX = 1000;
const float FPS_UNLIMITED = 1010;

<* Slider position for a cap setting (-1 = auto = refresh + 100, D107; 0 = unlimited). *>
fn float fps_slider_value(int cap, int refresh)
{
	if (cap == 0) return FPS_UNLIMITED;
	int v = cap < 0 ? refresh + 100 : cap;
	return math::clamp((float)v, FPS_MIN, FPS_MAX);
}

<* Cap setting for a slider position: multiples of 10, or 0 (unlimited) at the right end. *>
fn int fps_cap_from_slider(float v)
{
	if (v > FPS_MAX + 5) return 0;
	return (int)math::clamp(math::round(v / 10) * 10, FPS_MIN, FPS_MAX);
}

<* FPS cap and vsync from the settings (D30). *>
fn void App.apply_display_settings(&self)
{
	int cap = self.settings.fps_cap;
	if (cap < 0) cap = self.win.refresh_rate() + 100;
	self.fps_cap = cap;
	// With vsync the display paces the frames; the cap's sleep would only make frames miss their refresh.
	self.limiter.set_fps(self.settings.vsync ? 0 : cap);
	self.win.set_vsync(self.settings.vsync);
	self.ui_scale_mult = self.settings.ui_scale;
}

<* Copies the theme colours (D17, D187) from the settings into the UI theme. *>
fn void App.apply_theme(&self)
{
	$assert store::THEME_KEYS.len == ui::THEME_COLORS;
	for (sz i = 0; i < ui::THEME_COLORS; i++) *self.ui.theme.color(i) = *self.settings.colors.at(i);
}

<* D284: loads the settings' language if another is loaded; takes effect at once. *>
fn void App.apply_language(&self)
{
	if (i18n::language() == self.settings.language) return;
	i18n::load(self.resource_dir, self.settings.language);
	// The strings the UI keeps (the old table's are gone).
	self.ui.search_label = i18n::tr("ui.search");
	self.ui.search_failed_label = i18n::tr("ui.search_failed");
}

fn void App.settings_changed(&self)
{
	self.apply_language();
	self.apply_display_settings();
	self.apply_theme();
	self.apply_audio_settings();
}

fn void App.set_status(&self, String s, bool bad = false)
{
	SettingsScreenState* st = &self.settings_screen;
	if (st.status.ptr) free(st.status);
	st.status = s.copy(mem);
	st.status_bad = bad;
	st.status_time = gfx::time();
}

fn void App.reset_color_fields(&self)
{
	SettingsScreenState* st = &self.settings_screen;
	for (int i = 0; i < ui::THEME_COLORS; i++)
	{
		if (!st.color_text_init) st.color_text[i].init(mem);
		st.color_text[i].clear();
		st.color_text[i].append(self.settings.colors.at(i).to_hex(tmem));
	}
	st.color_text_init = true;
	st.ui_scale_edit = st.ui_scale_seen = self.settings.ui_scale;
}

fn void App.draw_settings(&self)
{
	Ui* u = &self.ui;
	SettingsScreenState* st = &self.settings_screen;
	if (!st.color_text_init) self.reset_color_fields();
	u.background();
	float w = math::min(self.r.view_w - 80, 1200.0f);
	float x = (self.r.view_w - w) / 2;
	float col_w = (w - 24) / 2;
	float h = self.r.view_h - 100;
	Settings* s = &self.settings;
	bool changed = false;
	// D188: under the colour picker the panels get no input.
	bool modal = st.picker_open;
	UiInput saved;
	if (modal) saved = u.suspend_input();

	u.begin_panel({ x, 40, col_w, h }, i18n::tr("settings.title"));
	// Below the list: the button row (with the status message beside the buttons), ending at the panel padding.
	gfx::Rect scroll = u.next_rect(0, u.fill_h(u.theme.spacing + u.theme.widget_h));
	u.begin_scroll("settings-left", scroll);
	// D284: the interface's language, each named in itself; a click switches at once.
	u.label(i18n::tr("settings.language"), u.theme.text_dim, 15);
	foreach (lang : self.languages)
	{
		if (u.selectable(string::tformat("%s##lang-%s", lang.name, lang.code), s.language == lang.code) && s.language != lang.code)
		{
			free(s.language);
			s.language = lang.code.copy(mem);
			changed = true;
		}
	}
	u.space(8);
	u.label(i18n::tr("settings.paths"), u.theme.text_dim, 15);
	// D189: a click opens the folder in the file manager.
	self.folder_row("config", self.config_dir);
	self.folder_row("data", self.data_dir);
	self.folder_row("cache", self.fonts.cache_dir);
	self.folder_row("res", self.resource_dir);
	u.space(8);
	u.label(i18n::tr("settings.display"), u.theme.text_dim, 15);
	// D97: rescaling while dragging would move the slider away from the mouse, so apply on release.
	if (s.ui_scale != st.ui_scale_seen) st.ui_scale_edit = s.ui_scale; // changed elsewhere (overlay, reload)
	u.slider(i18n::tr("settings.ui_scale"), &st.ui_scale_edit, 0.5f, 2.0f, "%.2f", 0.05f);
	bool dragging_scale = u.active == u.id(i18n::tr("settings.ui_scale")) && u.in.down;
	if (!dragging_scale && st.ui_scale_edit != s.ui_scale)
	{
		s.ui_scale = st.ui_scale_edit;
		changed = true;
	}
	st.ui_scale_seen = s.ui_scale;
	// D106/D107: one slider; "auto" (refresh + 100) stays in the settings until the slider is moved.
	int refresh = self.win.refresh_rate();
	float fps = fps_slider_value(s.fps_cap, refresh);
	String fps_text = s.fps_cap == 0 ? i18n::tr("settings.unlimited")
	                : s.fps_cap < 0 ? string::tformat(i18n::tr("settings.fps_auto_value"), refresh + 100)
	                : string::tformat("%d", s.fps_cap);
	if (u.slider(i18n::tr("settings.fps_cap"), &fps, FPS_MIN, FPS_UNLIMITED, "", 10, fps_text))
	{
		s.fps_cap = fps_cap_from_slider(fps);
		changed = true;
	}
	u.toggle(i18n::tr("settings.show_fps"), &s.show_fps);
	u.slider(i18n::tr("settings.sheet_zoom"), &s.sheet_zoom, store::SHEET_ZOOM_MIN, store::SHEET_ZOOM_MAX, "%.2f", 0.1f);
	u.toggle(i18n::tr("settings.sheet_paper"), &s.sheet_paper);
	u.toggle(i18n::tr("settings.play_keyboard"), &s.play_keyboard);
	u.toggle(i18n::tr("settings.show_fingering"), &s.show_fingering);
	if (u.toggle(i18n::tr("settings.vsync"), &s.vsync)) changed = true;
	bool borderless = self.win.borderless;
	if (gfx::WINDOWED && u.toggle(i18n::tr("settings.borderless"), &borderless))
	{
		self.win.set_borderless(borderless);
		s.window_mode = borderless ? BORDERLESS : WINDOWED;
	}
	u.space(8);
	u.label(i18n::tr("settings.audio"), u.theme.text_dim, 15);
	if (u.slider(i18n::tr("settings.master_volume"), &s.master_volume, 0, 1.5f, "%.2f", 0.05f)) changed = true;
	if (u.toggle(i18n::tr("settings.ui_sounds"), &s.ui_sounds)) changed = true;
	if (u.slider(i18n::tr("settings.ui_volume"), &s.ui_volume, 0, 1.5f, "%.2f", 0.05f)) changed = true;
	if (u.slider(i18n::tr("settings.piano_volume"), &s.piano_volume, 0, 1.5f, "%.2f", 0.05f)) changed = true;
	if (u.slider(i18n::tr("settings.metronome_volume"), &s.metronome_volume, 0, 1.5f, "%.2f", 0.05f)) changed = true;
	u.label(string::tformat(i18n::tr("settings.audio_info"), s.audio_backend, s.soundfont), u.theme.text_dim, 14);
	// No SoundFont comes with mtrain (D57); the player can pick one (D355, D358; Android: the system's picker).
	if (u.button(i18n::tr("settings.choose_soundfont"), 0, false, self.sf_copy.busy())) self.open_soundfont_browser();
	u.label(i18n::tr("settings.restart_note"), u.theme.text_dim, 14);
	u.space(8);
	u.label(i18n::tr("settings.timing"), u.theme.text_dim, 15);
	u.slider(i18n::tr("settings.audio_offset"), &s.audio_offset_ms, -200, 200, "%.0f", 1);
	u.slider(i18n::tr("settings.visual_offset"), &s.visual_offset_ms, -200, 200, "%.0f", 1);
	if (u.button(i18n::tr("settings.calibrate"), 0)) self.cal_open(); // D262
	self.draw_keyboards_section(); // D199
	// D124: Diagnostics for everyone.
	u.space(8);
	u.label(i18n::tr("settings.diagnostics"), u.theme.text_dim, 15);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("screen.midi"), 0)) self.screen = MIDI_MONITOR;
	if (u.button(i18n::tr("screen.audio"), 0)) self.screen = AUDIO_TEST;
	u.end_row();
	u.end_scroll(scroll);
	self.r.rect({ scroll.x, scroll.bottom() + u.theme.spacing / 2 - 0.5f, scroll.w, 1 }, u.theme.border);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("settings.save"), 0, true))
	{
		if (catch err = s.save(self.config_dir, self.profile_dir))
		{
			self.set_status(string::tformat(i18n::tr("settings.save_failed"), err), true);
		}
		else
		{
			self.set_status(i18n::tr("settings.saved"));
		}
	}
	if (u.button(i18n::tr("settings.reload")))
	{
		s.load(self.config_dir, self.profile_dir);
		self.reset_color_fields();
		changed = true;
	}
	if (u.button(i18n::tr("settings.defaults")))
	{
		s.set_defaults();
		self.reset_color_fields();
		changed = true;
	}
	if (st.status.len && gfx::time() - st.status_time < 3)
	{
		gfx::Rect rest = u.next_rect(0, u.theme.widget_h);
		u.text_in(u.font, st.status, { rest.x + 8, rest.y, rest.w - 8, rest.h }, 15, st.status_bad ? u.theme.bad : u.theme.good);
	}
	u.end_row();
	u.end_panel();

	u.begin_panel({ x + col_w + 24, 40, col_w, h }, i18n::tr("settings.theme"));
	gfx::Rect cscroll = u.next_rect(0, u.fill_h());
	u.begin_scroll("settings-colors", cscroll);
	foreach (i, key : store::THEME_KEYS)
	{
		u.begin_row(u.theme.widget_h);
		// D188: the swatch opens the picker.
		String name = i18n::tr(string::tformat("settings.color.%s", key));
		gfx::Rect sw = u.next_rect(u.theme.widget_h, u.theme.widget_h);
		ulong sw_id = u.id(string::tformat("##swatch-%s", key));
		if (u.clickable(sw_id, sw, name)) self.picker_start((int)i);
		float hover = u.animate(sw_id, u.mouse_over(sw) ? 1 : 0);
		gfx::Rect chip = sw.shrink(4 - 2 * hover);
		u.checkerboard(chip.shrink(2), 5, 6); // the chip's corners (8), 2 in
		self.r.rounded_rect(chip, 8, *s.colors.at(i));
		self.r.rounded_rect(chip, 8, u.theme.border.mix(u.theme.text, hover * 0.5f), 1 + hover);
		u.nav_ring(sw_id, sw, 10);
		gfx::Rect label = u.next_rect(190, u.theme.widget_h);
		u.text_in(&self.fonts.regular, name, label, 16, u.theme.text);
		if (u.text_input(string::tformat("##color-%s", key), &st.color_text[i], key))
		{
			if (try c = gfx::parse_hex(st.color_text[i].str_view()))
			{
				*s.colors.at(i) = c;
				changed = true;
			}
		}
		u.end_row();
	}
	u.end_scroll(cscroll);
	u.end_panel();

	if (modal)
	{
		u.resume_input(saved);
		if (self.draw_color_picker()) changed = true;
	}
	if (changed) self.settings_changed();
}

<* D189: a folder as a link: its name and path; a click opens it in the file manager. *>
fn void App.folder_row(&self, String name, String folder)
{
	Ui* u = &self.ui;
	String path = dirs::display(folder); // Windows: with "\\"
	gfx::Rect r = u.next_rect(0, 26);
	ulong id = u.id(string::tformat("##folder-%s", name));
	if (gfx::CAN_OPEN_FOLDERS && u.clickable(id, r, string::tformat("%s %s", name, path)))
	{
		if (self.open_folder(path)) self.set_status(string::tformat(i18n::tr("settings.opening"), path));
	}
	float hover = u.animate(id, u.mouse_over(r) ? 1 : 0);
	if (hover > 0.01f) self.r.rounded_rect(r.shrink(-2), 6, u.theme.panel_hover.fade(0.8f * hover));
	u.text_in(&self.fonts.regular, name, { r.x + 6, r.y, 64, r.h }, 14, u.theme.text_dim);
	gfx::Rect pr = { r.x + 70, r.y, r.w - 76, r.h };
	Color link = u.theme.accent2.mix(u.theme.text, hover * 0.4f);
	String shown = fit_left(&self.fonts.regular, path, 14, pr.w);
	u.text_in(&self.fonts.regular, shown, pr, 14, link);
	if (hover > 0.01f)
	{
		float tw = math::min(self.fonts.regular.measure(shown, 14), pr.w);
		self.r.rect({ pr.x, r.y + r.h / 2 + 9, tw, 1 }, link.fade(hover));
	}
	u.nav_ring(id, r, 6);
}

<* A path that fits width: its end kept, the start replaced by "…" when too long. *>
fn String fit_left(Font* f, String s, float size, float width)
{
	if (f.measure(s, size) <= width) return s;
	// Where characters start (after the first); the later the text starts, the narrower: a binary search for the
	// earliest start that fits.
	List{sz} starts;
	starts.tinit();
	for (sz i = 1; i < s.len; i++) if ((s[i] & 0xC0) != 0x80) starts.push(i);
	sz lo = 0;
	sz hi = starts.len(); // starts.len(): only "…"
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (f.measure(string::tformat("…%s", s[starts[mid]..]), size) <= width)
		{
			hi = mid;
		}
		else
		{
			lo = mid + 1;
		}
	}
	return lo == starts.len() ? "…" : string::tformat("…%s", s[starts[lo]..]);
}

<* Opens the picker (D188) on colour i. *>
fn void App.picker_start(&self, int i)
{
	SettingsScreenState* st = &self.settings_screen;
	Color c = *self.settings.colors.at(i);
	st.picker_open = true;
	st.pick_index = i;
	st.pick_old = c;
	st.pick_h = 0;
	c.to_hsv(&st.pick_h, &st.pick_s, &st.pick_v);
	st.pick_a = (float)c.a / 255;
	self.ui.nav_focus = self.ui.id(i18n::tr("settings.picker_done"));
}

<* Sets the picked colour (live, D190) and its hex field; with from_hsv false the HSV values follow c. *>
fn void App.picker_set(&self, Color c, bool from_hsv)
{
	SettingsScreenState* st = &self.settings_screen;
	int i = st.pick_index;
	*self.settings.colors.at(i) = c;
	if (!from_hsv)
	{
		c.to_hsv(&st.pick_h, &st.pick_s, &st.pick_v);
		st.pick_a = (float)c.a / 255;
	}
	if (self.ui.focus != self.ui.id(string::tformat("##pick-hex-%s", store::THEME_KEYS[i])))
	{
		st.color_text[i].clear();
		st.color_text[i].append(c.to_hex(tmem));
	}
}

<* The picker popup over the settings; returns true when the colour changed. Esc or a click outside closes it. *>
fn bool App.draw_color_picker(&self)
{
	Ui* u = &self.ui;
	SettingsScreenState* st = &self.settings_screen;
	int i = st.pick_index;
	String key = store::THEME_KEYS[i];
	float w = self.r.view_w;
	float h = self.r.view_h;
	float size = math::clamp(h - 330, 160.0f, 260.0f);
	float pw = ui::picker_width(size) + 2 * u.theme.padding;
	// Title (heading + its gap), the picker, two rows, padding.
	float ph = u.font_bold.line_height(24) + u.theme.spacing + 8 + ui::picker_height(size) + u.theme.spacing
	         + 2 * (u.theme.widget_h + u.theme.spacing) + 2 * u.theme.padding;
	gfx::Rect box = centred(w, h, math::max(pw, 420.0f), ph);
	if (u.in.pressed && !u.mouse_over(box))
	{
		st.picker_open = false;
		return false;
	}
	bool changed = false;
	self.r.rect({ 0, 0, w, h }, u.theme.overlay);
	u.begin_panel(box, i18n::tr(string::tformat("settings.color.%s", key)));
	u.space(4);
	if (u.color_picker("##picker", &st.pick_h, &st.pick_s, &st.pick_v, &st.pick_a, size))
	{
		self.picker_set(gfx::hsv(st.pick_h, st.pick_s, st.pick_v, st.pick_a), true);
		changed = true;
	}
	// Before (click to go back) and now, and the hex code.
	u.begin_row(u.theme.widget_h);
	gfx::Rect before = u.next_rect(64, u.theme.widget_h);
	ulong before_id = u.id("##pick-before");
	if (u.clickable(before_id, before, i18n::tr("settings.picker_before")))
	{
		self.picker_set(st.pick_old, false);
		changed = true;
	}
	gfx::Rect now = u.next_rect(64, u.theme.widget_h);
	foreach (k, r : (gfx::Rect[2]){ before, now })
	{
		gfx::Rect chip = r.shrink(4);
		u.checkerboard(chip.shrink(2), 5, 6); // the chip's corners (8), 2 in
		self.r.rounded_rect(chip, 8, k == 0 ? st.pick_old : *self.settings.colors.at(i));
		self.r.rounded_rect(chip, 8, u.theme.border, 1);
	}
	u.nav_ring(before_id, before, 10);
	if (u.text_input(string::tformat("##pick-hex-%s", key), &st.color_text[i], "#rrggbbaa"))
	{
		if (try c = gfx::parse_hex(st.color_text[i].str_view()))
		{
			self.picker_set(c, false);
			changed = true;
		}
	}
	u.end_row();
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("settings.picker_done"), 0, true)) st.picker_open = false;
	if (u.button(i18n::tr("settings.picker_default")))
	{
		ThemeColors d = store::default_colors();
		self.picker_set(*d.at(i), false);
		changed = true;
	}
	u.end_row();
	u.end_panel();
	return changed;
}

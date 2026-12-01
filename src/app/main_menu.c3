// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The main menu (D124, D174): who is playing at the top left (D314: the profiles slide open under it), the logo on top
 and six big buttons below
 it: Play (song select), Sight-reading (D295), Import (the file browser), Settings (with Diagnostics: MIDI monitor,
 audio test), Bindings, Quit. Navigable by keyboard and MIDI like every menu (D98-D100).
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::i18n;
import std::math;

fn void App.draw_main_menu(&self)
{
	Ui* u = &self.ui;
	u.background();
	float w = self.r.view_w;
	float h = self.r.view_h;
	float bw = math::min(w - 80, 440.0f);
	float bh = math::round(u.theme.widget_h * 1.45f);
	// No SoundFont found or picked yet (D57; always so at first on Android and Windows): say so under the buttons.
	bool no_soundfont = self.audio && self.audio.synth.soundfont.len == 0;
	float logo_h = 150;
	int hint_rows = self.sf_copy.busy() ? 3 : 2; // the hint, its button and the copy in progress
	float extra = no_soundfont ? hint_rows * (u.theme.widget_h + u.theme.spacing * 1.5f) : 0;
	// The big buttons get smaller when they would not fit (a phone's screen is only 720 units high).
	bh = math::max(u.theme.widget_h, math::min(bh, math::floor((h - 48 - logo_h - 40 - extra) / 6 - u.theme.spacing * 1.5f)));
	float total = logo_h + 40 + (bh + u.theme.spacing * 1.5f) * 6 + extra;
	float y = math::max(24.0f, (h - total) / 2);
	// Logo: a treble clef (a little taller than the name) and the name
	float size = 78;
	float base = y + logo_h * 0.62f;                  // baseline of the name
	float cap = self.fonts.bold.ascender(size) * 0.72f; // about the height of its letters
	float csp = size * 0.16f;                          // the clef's staff space
	Sym clef = Sym.G_CLEF;
	float clef_w = clef.width() * csp;
	float name_w = self.fonts.bold.measure("mtrain", size);
	float lx = (w - (clef_w + 14 + name_w)) / 2;
	// The clef's middle level with the letters' middle.
	float clef_origin = base - cap / 2 + (clef.y0 + clef.y1) / 2 * csp;
	self.r.glyph(&self.fonts.music, clef.cp, lx - clef.x0 * csp, clef_origin, 4 * csp, u.theme.accent);
	self.r.text(&self.fonts.bold, "mtrain", lx + clef_w + 14, base - self.fonts.bold.ascender(size), size, u.theme.text);
	y += logo_h + 40;
	// D314: what lies under the profile menu (in a small window) gets no clicks.
	bool under = u.mouse_over(self.profile_menu_rect(20, 20)) || self.profiles.ctx_open;
	UiInput saved_in;
	if (under) saved_in = u.suspend_input();
	// The buttons, big (only here).
	Theme saved = u.theme;
	u.theme.widget_h = bh;
	u.theme.text_size = math::round(saved.text_size * 1.25f);
	u.push_layout({ (w - bw) / 2, y, bw, h - y });
	if (u.button(i18n::tr("menu.play"), 0, true)) self.songs_open();
	u.space(u.theme.spacing * 0.5f);
	if (u.button(i18n::tr("menu.sight"))) self.sight_open(); // D295
	u.space(u.theme.spacing * 0.5f);
	if (u.button(i18n::tr("menu.import"))) self.open_file_browser();
	u.space(u.theme.spacing * 0.5f);
	if (u.button(i18n::tr("menu.settings"))) self.screen = SETTINGS;
	u.space(u.theme.spacing * 0.5f);
	if (u.button(i18n::tr("menu.bindings"))) self.screen = BINDINGS;
	u.space(u.theme.spacing * 0.5f);
	if (u.button(i18n::tr("menu.quit"))) self.win.request_close();
	u.theme = saved;
	if (no_soundfont)
	{
		u.space(u.theme.spacing * 2);
		u.label(i18n::tr("menu.no_soundfont"), u.theme.text_dim);
		if (u.button(i18n::tr("settings.choose_soundfont"), 0, false, self.sf_copy.busy())) self.open_soundfont_browser();
		if (self.sf_copy.busy()) u.label(string::tformat(i18n::tr("settings.soundfont_copying"), soundfont_name(self.sf_copy.target)), u.theme.text_dim);
	}
	u.pop_layout();
	u.theme = saved;
	if (under) u.resume_input(saved_in);
	self.draw_profile_menu(20, 20); // D314
}

<* Where Esc (D58 back) goes from a screen: diagnostics to Settings, the rest to the main menu. *>
fn Screen Screen.back(self)
{
	switch (self)
	{
		case MIDI_MONITOR:
		case AUDIO_TEST:
			return SETTINGS;
		default:
			return MENU;
	}
}

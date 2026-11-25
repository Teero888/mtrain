// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Symbol info on the play screen (D178-D186): a click (without dragging) on a symbol opens a side panel on the right
 (D180) with its name, what it does and what it says here (D181, src/help/symbols.c3). A running piece pauses
 while it is open and goes on when it closes (D179); the view glides left when the symbol would be under the panel
 (D183); while paused the symbol under the mouse lights up (D184).
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::help, mtrain::i18n;
import std::io, std::math, std::collections::list;

const float CLICK_SLOP = 4;       // logical px a press may move and still be a click (D178)
const float INFO_GAP = 24;        // the symbol keeps this far from the panel and the sheet's left edge (D183)
const float INFO_REACH_PX = 6;    // how far from a symbol a click still finds it
const Color INFO_COLOUR = { 255, 196, 64, 255 }; // the open symbol: gold, apart from the hands' pink and blue

<* The tagged item under (mx, my) (screen) with the engraving placed at ox, oy, sp; -1 for none. *>
fn int App.play_item_at(&self, float mx, float my, float ox, float oy, float sp)
{
	Engraving* e = &self.play_screen.eng;
	return e.item_at((mx - ox) / sp, (my - oy) / sp, math::max(0.2f, INFO_REACH_PX / sp));
}

<* Opens (or switches) the info for item `item`; was_running: the piece ran until the press paused it. *>
fn void App.info_open(&self, int item, bool was_running)
{
	PlayScreen* p = &self.play_screen;
	if (!p.info_open) p.info_resume = was_running;
	p.info_open = true;
	p.info_item = item;
	p.info_place = true;
	help::describe(&p.info, &p.score, &p.eng, item, p.tempo_pct);
	p.eng.symbol_items((sz)item, &p.info_parts);
	self.ui.scroll_set("play-info", 0);
}

<* Closes the info; with resume, a piece it paused goes on (D179). *>
fn void App.info_close(&self, bool resume = true)
{
	PlayScreen* p = &self.play_screen;
	if (!p.info_open) return;
	p.info_open = false;
	p.info_shift_target = 0;
	if (resume && p.info_resume && p.has_session && p.ses.state == PAUSED)
	{
		p.ses.resume(self.play_now());
		self.play_flush();
	}
	p.info_resume = false;
}

<* A press on the sheet let go without moving (D178): a symbol opens its info, empty space closes it. *>
fn void App.play_sheet_click(&self, int item, bool was_running)
{
	PlayScreen* p = &self.play_screen;
	if (item >= 0)
	{
		self.info_open(item, was_running);
		return;
	}
	if (p.info_open)
	{
		self.info_close();
	}
	else if (was_running)
	{
		p.ses.resume(self.play_now());
	}
}

<* The panel's place on the right of the sheet area, slid in by info_anim. *>
fn gfx::Rect App.info_panel_rect(&self, gfx::Rect area, bool shown = false)
{
	PlayScreen* p = &self.play_screen;
	float w = math::clamp(area.w * 0.3f, 320.0f, 480.0f);
	float out = shown ? 0 : (1 - p.info_anim) * (w + 24);
	return { area.right() - w - 8 + out, area.y + 8, w, area.h - 16 };
}

<*
 D183: how far the view moves left so the open symbol (at ox without any shift) is beside the panel, never past
 the sheet's left edge.
*>
fn float App.info_shift_for(&self, gfx::Rect area, float ox, float sp)
{
	PlayScreen* p = &self.play_screen;
	if (p.info_parts.len() == 0) return 0;
	float x0 = 1e9;
	float x1 = -1e9;
	foreach (k : p.info_parts)
	{
		x0 = math::min(x0, p.eng.items[k].min_x);
		x1 = math::max(x1, p.eng.items[k].max_x);
	}
	float panel_x = self.info_panel_rect(area, true).x;
	float need = ox + x1 * sp + INFO_GAP - panel_x;
	float room = ox + x0 * sp - area.x - INFO_GAP;
	return math::clamp(need, 0.0f, math::max(room, 0.0f));
}

<* The open symbol in gold, the one under the mouse (D184) half-way to it. *>
fn void App.draw_info_highlights(&self, float ox, float oy, float sp, int hover, Color ink)
{
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	if (hover >= 0 && !(p.info_open && p.info_item == hover))
	{
		List{sz} parts;
		parts.init(tmem);
		e.symbol_items((sz)hover, &parts);
		bool open = false;
		foreach (k : p.info_parts) if (p.info_open && k == (sz)hover) open = true;
		if (!open)
		{
			Color c = ink.mix(INFO_COLOUR, 0.6f);
			foreach (k : parts) draw_item(&self.r, &self.fonts, e, &e.items[k], ox, oy, sp, c);
		}
	}
	if (p.info_open)
	{
		foreach (k : p.info_parts) draw_item(&self.r, &self.fonts, e, &e.items[k], ox, oy, sp, INFO_COLOUR);
	}
}

<* The side panel (D180): name, what it does, what it says here, Close. *>
fn void App.draw_info_panel(&self, gfx::Rect area)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	float target = p.info_open ? 1 : 0;
	p.info_anim += (target - p.info_anim) * (1 - math::exp(-16 * u.dt));
	if (math::abs(target - p.info_anim) < 0.002f) p.info_anim = target;
	if (p.info_anim <= 0)
	{
		if (!p.info_open) p.info.free();
		return;
	}
	if (!p.info.ready) return;
	gfx::Rect r = self.info_panel_rect(area);
	u.begin_panel(r);
	gfx::Rect scroll = u.next_rect(0, u.fill_h(u.theme.spacing + u.theme.widget_h));
	u.begin_scroll("play-info", scroll);
	u.paragraph(p.info.name, u.theme.text, 24, u.font_bold);
	u.space(2);
	u.paragraph(p.info.text, u.theme.text, 17);
	if (p.info.facts.len())
	{
		u.space(6);
		u.label(i18n::tr("play.info_here"), u.theme.text_dim, 15);
		foreach (f : p.info.facts) u.paragraph(string::tformat("•  %s", f), u.theme.text, 16);
	}
	u.end_scroll(scroll);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("play.info_close"))) self.info_close();
	u.end_row();
	u.end_panel();
}

<* --play-info <what>: opens the info of the first symbol of that kind (self-tests, development). *>
fn void App.info_open_first(&self, String what)
{
	PlayScreen* p = &self.play_screen;
	if (!p.loaded) return;
	foreach (i, &it : p.eng.items)
	{
		if (it.what.key != what) continue;
		self.info_open((int)i, false);
		p.info_anim = 1;
		return;
	}
	io::eprintfn("--play-info: no %s in the piece", what);
}

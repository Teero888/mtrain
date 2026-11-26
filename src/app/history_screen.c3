// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The history screen (D218, D260, milestone 3 step 3): every finished rated run of the piece loaded on the play screen,
 opened from song select or the results. Buttons pick the bars played (all, or one range); two charts show the
 accuracy and the tempo over those runs, oldest to newest (D13: two charts, never one with two scales); below them
 the runs, newest first. A Wait run's tempo is the one achieved (D264). Esc goes back where it came from.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::play, mtrain::i18n, mtrain::stats;
import std::math, std::collections::list, std::sort;

struct HistoryScreen
{
	Screen back;    // where Esc goes (SONGS or PLAY's results)
	bool all;       // every run, or ...
	int from_bar;   // ... the runs of these bars (playing order, -1: the whole piece)
	int to_bar;
}

<* D260: the history of the piece loaded on the play screen; back: the screen it was opened from. *>
fn void App.history_open(&self, Screen back)
{
	HistoryScreen* hs = &self.history_screen;
	PlayScreen* p = &self.play_screen;
	hs.back = back;
	// The bars set up now, if they were played; else everything.
	hs.from_bar = p.seg_a;
	hs.to_bar = p.seg_b;
	hs.all = true;
	foreach (r : self.history.of_piece(p.hash))
	{
		if (r.from_bar == hs.from_bar && r.to_bar == hs.to_bar) hs.all = false;
	}
	self.screen = HISTORY;
	self.ui.nav_focus = 0;
}

fn Grade grade_from(String g)
{
	switch (g)
	{
		case "SS": return SS;
		case "S": return S;
		case "A": return A;
		case "B": return B;
		case "C": return C;
		default: return D;
	}
}

<* A range of bars as the setup shows it ("bars 5-12", "Whole piece"). *>
fn String App.range_label(&self, int from, int to)
{
	PlayScreen* p = &self.play_screen;
	if (from < 0) return i18n::tr("play.whole_piece");
	if (to >= (int)p.tl.bars.len() || from > to) return string::tformat(i18n::tr("play.bars"), "?", "?");
	return self.bars_label(from, to);
}

<* "Play, right hand". *>
fn String played_text(RunRecord* r)
{
	String mode = i18n::tr(r.kind == "play" ? "play.hand_play" : "play.hand_wait");
	return string::tformat(i18n::tr("history.played"), mode, i18n::tr(string::tformat("history.hands_%s", r.hands)));
}

fn void App.draw_history(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	HistoryScreen* hs = &self.history_screen;
	Theme* t = &u.theme;
	u.background();
	float w = self.r.view_w;
	float h = self.r.view_h;
	if (!p.loaded || !p.hash.len)
	{
		u.text_in(&self.fonts.regular, i18n::tr("history.no_piece"), { 40, 40, w - 80, 30 }, 18, t.text_dim, 0);
		return;
	}
	String title = p.score.title.len ? p.score.title : file_title(p.source);
	u.text_in(&self.fonts.bold, string::tformat(i18n::tr("history.title"), title), { 40, 20, w - 80, 34 }, 26, t.text);
	RunRecord*[] all = self.history.of_piece(p.hash);

	// The bars played: All, then each range in bar order.
	List{int[2]} ranges;
	ranges.tinit();
	foreach (r : all)
	{
		bool seen = false;
		foreach (rg : ranges) if (rg[0] == r.from_bar && rg[1] == r.to_bar) seen = true;
		if (!seen) ranges.push({ r.from_bar, r.to_bar });
	}
	sort::quicksort(ranges.array_view(), fn int(int[2]* a, int[2]* b) => (*a)[0] != (*b)[0] ? (*a)[0] - (*b)[0] : (*a)[1] - (*b)[1]);
	float row = t.widget_h;
	Theme saved = self.bar_theme();
	u.push_layout({ 40, 66, w - 80, u.theme.widget_h });
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("history.all"), 0, hs.all)) hs.all = true;
	foreach (i, rg : ranges)
	{
		bool on = !hs.all && rg[0] == hs.from_bar && rg[1] == hs.to_bar;
		if (u.button(string::tformat("%s##range-%d", self.range_label(rg[0], rg[1]), i), 0, on))
		{
			hs.all = false;
			hs.from_bar = rg[0];
			hs.to_bar = rg[1];
		}
	}
	u.end_row();
	u.pop_layout();
	u.theme = saved;

	List{RunRecord*} runs; // newest first
	runs.tinit();
	foreach (r : all) if (hs.all || (r.from_bar == hs.from_bar && r.to_bar == hs.to_bar)) runs.push(r);
	float top = 66 + row + 16;
	if (runs.len() == 0)
	{
		u.text_in(&self.fonts.regular, i18n::tr("history.none"), { 40, top, w - 80, 24 }, 16, t.text_dim, 0);
		return;
	}

	// Accuracy and tempo over the runs (oldest left).
	float cw = (w - 80 - 48) / 2;
	float ch = math::clamp(h * 0.22f, 110.0f, 200.0f);
	u.text_in(&self.fonts.bold, i18n::tr("history.accuracy"), { 40, top, cw, 24 }, 18, t.text, 0);
	u.text_in(&self.fonts.bold, i18n::tr("history.tempo"), { 40 + cw + 48, top, cw, 24 }, 18, t.text, 0);
	self.draw_history_chart({ 64, top + 34, cw - 24, ch }, runs.array_view(), false);
	self.draw_history_chart({ 64 + cw + 48, top + 34, cw - 24, ch }, runs.array_view(), true);

	// The runs, newest first.
	float ly = top + 34 + ch + 34;
	float[9] col = { 0, 0.12f, 0.30f, 0.50f, 0.58f, 0.66f, 0.76f, 0.84f, 0.92f };
	String[9] heads = { "history.col_when", "history.col_bars", "history.col_played", "history.col_tempo", "history.col_grade",
	                    "history.col_accuracy", "history.col_combo", "history.col_wrong", "history.col_time" };
	float lw = w - 80;
	foreach (k, key : heads) u.text_in(&self.fonts.regular, i18n::tr(key), { 40 + col[k] * lw, ly, lw * 0.18f, 20 }, 14, t.text_dim, 0);
	self.r.rect({ 40, ly + 24, lw, 1 }, t.border);
	gfx::Rect list = { 40, ly + 28, lw, math::max(h - ly - 28 - 44, 60.0f) };
	u.begin_scroll("history-list", list);
	foreach (r : runs)
	{
		gfx::Rect rr = u.next_rect(0, 28);
		if (u.mouse_over(rr) && u.mouse_over(list)) self.r.rect(rr, t.panel_hover.with_alpha(0.4f));
		String[9] cells = {
			ago_text(r.time), self.range_label(r.from_bar, r.to_bar), played_text(r), tempo_text(self.shown_tempo(r)),
			r.grade, string::tformat("%.2f %%", r.accuracy), r.kind == "play" ? string::tformat("%dx", r.max_combo) : "",
			string::tformat("%d", r.wrong), time_text(r.duration_s),
		};
		foreach (k, c : cells)
		{
			float x = rr.x + col[k] * lw;
			if (k == 4)
			{
				self.r.rounded_rect({ x, rr.y + 9, 10, 10 }, 3, self.grade_colour(grade_from(r.grade)));
				x += 16;
			}
			u.text_in(&self.fonts.regular, c, { x, rr.y, lw * 0.18f, rr.h }, 15, t.text, 0);
		}
	}
	u.end_scroll(list);
}

<* "64 %", or a dash when unknown. *>
fn String tempo_text(double tempo) => tempo >= 0 ? string::tformat("%.0f %%", tempo) : "-";

<*
 One measure over the runs (newest first in `runs`, drawn oldest left): accuracy (0-100 %, the points in their grade's
 colour, the 90 % line) or tempo (0 to the highest, rounded up to 50 %). Hovering a point shows its run.
*>
fn void App.draw_history_chart(&self, gfx::Rect g, RunRecord*[] runs, bool tempo)
{
	Ui* u = &self.ui;
	Theme* t = &u.theme;
	sz n = runs.len;
	if (n == 0) return;
	float top_val = 100;
	if (tempo)
	{
		foreach (r : runs) top_val = math::max(top_val, (float)self.shown_tempo(r));
		top_val = (float)math::ceil(top_val / 50) * 50;
	}
	// Recessive axes: the baseline, the top value, 90 % for accuracy.
	self.r.rect({ g.x, g.bottom(), g.w, 1 }, t.border.fade(3));
	u.text_in(&self.fonts.regular, "0", { g.x - 24, g.bottom() - 8, 20, 16 }, 12, t.text_dim, 1);
	u.text_in(&self.fonts.regular, string::tformat("%.0f", top_val), { g.x - 36, g.y - 8, 32, 16 }, 12, t.text_dim, 1);
	for (float x = g.x; x < g.right(); x += 8) self.r.rect({ x, g.y, math::min(4.0f, g.right() - x), 1 }, t.border.fade(1.5f));
	if (!tempo)
	{
		float y90 = g.bottom() - 0.9f * g.h;
		for (float x = g.x; x < g.right(); x += 8) self.r.rect({ x, y90, math::min(4.0f, g.right() - x), 1 }, t.border.fade(2));
		u.text_in(&self.fonts.regular, "90", { g.x - 24, y90 - 8, 20, 16 }, 12, t.text_dim, 1);
	}
	float px;
	float py;
	int hover = -1;
	float hover_d = 12;
	float dot = n > 60 ? 4 : 8;
	for (sz k = 0; k < n; k++)
	{
		RunRecord* r = runs[n - 1 - k]; // oldest first
		float x = n == 1 ? g.x + g.w / 2 : g.x + (float)k / (float)(n - 1) * g.w;
		float v = tempo ? (float)self.shown_tempo(r) : r.accuracy;
		float y = g.bottom() - math::clamp(v / top_val, 0.0f, 1.0f) * g.h;
		if (k > 0) self.r.line(px, py, x, y, 2, t.text_dim);
		px = x;
		py = y;
		float d = math::abs(u.in.mx - x);
		if (u.mouse_over({ g.x - 8, g.y - 8, g.w + 16, g.h + 16 }) && d < hover_d)
		{
			hover_d = d;
			hover = (int)k;
		}
	}
	for (sz k = 0; k < n; k++)
	{
		RunRecord* r = runs[n - 1 - k];
		float x = n == 1 ? g.x + g.w / 2 : g.x + (float)k / (float)(n - 1) * g.w;
		float v = tempo ? (float)self.shown_tempo(r) : r.accuracy;
		float y = g.bottom() - math::clamp(v / top_val, 0.0f, 1.0f) * g.h;
		Color c = tempo ? t.text : self.grade_colour(grade_from(r.grade));
		float s = (int)k == hover ? dot + 4 : dot;
		self.r.rounded_rect({ x - s / 2 - 2, y - s / 2 - 2, s + 4, s + 4 }, s / 2 + 2, t.bg_bottom); // a ring of the surface
		self.r.rounded_rect({ x - s / 2, y - s / 2, s, s }, s / 2, c);
	}
	if (hover >= 0)
	{
		RunRecord* r = runs[n - 1 - (sz)hover];
		self.results_tip(string::tformat(i18n::tr("history.tip"), ago_text(r.time), r.grade, r.accuracy, tempo_text(self.shown_tempo(r))));
	}
}

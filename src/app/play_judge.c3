// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The live view of a scored run (D219, judging in src/play/judge.c3): the judged noteheads tinted by their judgement,
 Perfect / Great / Good / Meh / Miss popping up above the notes (D52; wrong notes at their red ghost), an osu!-style
 hit-error bar above the keyboard strip (D20), the combo at the bottom left and the accuracy under the percentage.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::play, mtrain::i18n;
import std::math, std::collections::map;

const double POPUP_TIME = 0.7;  // seconds a judgement label shows
const float ERR_BAR_HALF = 160; // px from the hit-error bar's centre to ±180 ms

fn Color App.judge_colour(&self, Judgement j)
{
	Theme* t = &self.ui.theme;
	switch (j)
	{
		case PERFECT: return t.judge_perfect;
		case GREAT: return t.judge_great;
		case GOOD: return t.judge_good;
		case MEH: return t.judge_meh;
		case MISS: return t.bad;
		default: return t.text;
	}
}

<* Each target's notehead (index into eng.heads, -1 none), for tinting it. *>
fn void App.play_map_heads(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.target_head.ptr) free(p.target_head);
	p.target_head = mem::new_array(int, math::max(p.tl.targets.len(), (sz)1));
	HashMap{ulong, int} at;
	at.init(mem);
	defer at.free();
	foreach (i, &hd : p.eng.heads) at[head_key(hd.note, hd.play_tick)] = (int)i;
	foreach (i, &t : p.tl.targets) p.target_head[i] = at.get(head_key(t.note, t.tick)) ?? -1;
}

fn ulong head_key(int note, long tick) => (ulong)(uint)note << 40 ^ (ulong)tick;

<* The first target whose notehead is at or right of engraving x (targets are in time order, so in x order). *>
fn sz App.target_from_x(&self, float x)
{
	PlayScreen* p = &self.play_screen;
	sz lo = 0;
	sz hi = p.tl.targets.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (p.eng.x_at(p.tl.targets[mid].tick) < x)
		{
			lo = mid + 1;
		}
		else
		{
			hi = mid;
		}
	}
	return lo;
}

<* Tints and judgement labels of the targets between engraving x0 and x1. *>
fn void App.draw_judgements(&self, float ox, float oy, float sp, float x0, float x1)
{
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	Session* ses = &p.ses;
	if (!ses.scored() || ses.hits.len() != p.tl.targets.len() || !p.target_head.ptr) return;
	sz first = self.target_from_x(x0 - 4);
	// Ornaments' notes first, so a note's own judgement is drawn over the steps of its turn.
	for (int pass = 0; pass < 2; pass++)
	{
		for (sz i = first; i < p.tl.targets.len(); i++)
		{
			Target* t = &p.tl.targets[i];
			int hi = p.target_head[i];
			if (hi < 0) continue;
			NoteHead* hd = &e.heads[hi];
			if (hd.x > x1) break;
			if (t.lenient != (pass == 0) || ses.hits[i].j == NONE) continue;
			self.r.glyph(&self.fonts.music, hd.sym.cp, ox + hd.x * sp, oy + hd.y * sp, 4 * sp * hd.scale, self.judge_colour(ses.hits[i].j));
		}
	}
	// Labels: one per chord and hand (its worst judgement), above its top notehead (D52).
	double now = ses.now;
	sz i = first;
	while (i < p.tl.targets.len())
	{
		Target* t = &p.tl.targets[i];
		sz j = i + 1;
		while (j < p.tl.targets.len() && p.tl.targets[j].tick == t.tick && p.tl.targets[j].hand == t.hand) j++;
		Judgement worst = NONE;
		double at = -1e9;
		float top = 1e9;
		float hx = 0;
		bool any_head = false;
		for (sz k = i; k < j; k++)
		{
			Hit* h = &ses.hits[k];
			if (p.tl.targets[k].lenient || h.j == NONE || now - h.at > POPUP_TIME) continue;
			if (h.j.ordinal > worst.ordinal) worst = h.j;
			at = math::max(at, h.at);
			int hi = p.target_head[k];
			if (hi < 0) continue;
			if (!any_head) hx = e.heads[hi].x;
			top = math::min(top, e.heads[hi].y);
			any_head = true;
		}
		if (any_head && hx > x1) break;
		if (worst != NONE && any_head) self.draw_popup(i18n::tr(string::tformat("judge.%s", worst.key)), ox + (hx + 0.6f) * sp, oy + top * sp, sp, now - at, self.judge_colour(worst));
		i = j;
	}
}

<* A judgement label rising and fading above (cx, y). *>
fn void App.draw_popup(&self, String text, float cx, float y, float sp, double age, Color c)
{
	float k = (float)math::clamp(age / POPUP_TIME, 0.0, 1.0);
	float size = math::clamp(1.5f * sp, 14.0f, 26.0f);
	float w = self.fonts.bold.measure(text, size);
	self.r.text(&self.fonts.bold, text, cx - w / 2, y - 2.6f * sp - size - k * 18, size, c.with_alpha(1 - k * k));
}

<* D20, D219: the hit-error bar centred at (cx, y): the windows, a tick per recent hit (late to the right), their average. *>
fn void App.draw_hit_error_bar(&self, float cx, float y)
{
	Session* ses = &self.play_screen.ses;
	if (!ses.scored()) return;
	Theme* t = &self.ui.theme;
	float s = ERR_BAR_HALF / (float)play::WIN_MEH;
	Judgement[4] js = { MEH, GOOD, GREAT, PERFECT };
	double[4] ws = { play::WIN_MEH, play::WIN_GOOD, play::WIN_GREAT, play::WIN_PERFECT };
	foreach (k, j : js)
	{
		float hw = (float)ws[k] * s;
		self.r.rect({ cx - hw, y - 3, 2 * hw, 6 }, self.judge_colour(j).with_alpha(0.45f));
	}
	self.r.rect({ cx - 1, y - 9, 2, 18 }, t.text.with_alpha(0.8f));
	double now = ses.now;
	double sum = 0;
	int n = 0;
	foreach (&m : ses.errs)
	{
		float a = (float)math::clamp(1 - (now - m.at) / play::ERR_KEEP, 0.0, 1.0);
		float x = cx + (float)math::clamp(m.err, -play::WIN_MEH, play::WIN_MEH) * s;
		self.r.rect({ x - 1, y - 8, 2, 16 }, self.judge_colour(m.j).with_alpha(a));
	}
	// The average of the last ten hits: a small arrow above the bar.
	for (sz k = ses.errs.len(); k > 0 && n < 10; k--, n++) sum += ses.errs[k - 1].err;
	if (n == 0) return;
	float ax = cx + (float)math::clamp(sum / n, -play::WIN_MEH, play::WIN_MEH) * s;
	self.r.line(ax - 5, y - 16, ax, y - 11, 2, t.text);
	self.r.line(ax, y - 11, ax + 5, y - 16, 2, t.text);
}

<* The combo (bottom left of the sheet) and the accuracy (under the percentage, top right). *>
fn void App.draw_score(&self, gfx::Rect area, float w, float top)
{
	Session* ses = &self.play_screen.ses;
	if (!ses.scored()) return;
	Theme* t = &self.ui.theme;
	self.ui.text_in(&self.fonts.bold, string::tformat(i18n::tr("play.combo"), ses.tally.combo), { area.x + 24, area.bottom() - 52, 300, 44 }, 34,
	                t.text.with_alpha(0.9f), 0);
	self.ui.text_in(&self.fonts.regular, string::tformat(i18n::tr("play.accuracy"), ses.tally.accuracy() * 100), { w - 240, top + 42, 200, 26 }, 20,
	                t.text_dim, 1);
}

<* --play-bot (self-tests, development): presses the judged notes when they come, off by made-up errors, now and then
   a wrong key. *>
fn void App.play_bot_step(&self)
{
	PlayScreen* p = &self.play_screen;
	Session* ses = &p.ses;
	double now = self.play_now();
	// Waiting: the chord to play, a moment after the playhead got there; now and then a wrong key first.
	WaitChord* c = ses.current_chord();
	if (c && ses.running() && !ses.in_tempo() && math::abs(ses.pos - c.sec) < 1e-3)
	{
		if (ses.chord % 4 == 2 && !ses.chord_slip) ses.key_down((char)(p.tl.keys[c.first].midi + 1), now);
		for (int m = 0; m < 128; m++) if (ses.down[m]) ses.key_up((char)m, now);
		for (int k = c.first; k < c.first + c.count; k++) ses.key_down(p.tl.keys[k].midi, now);
		return;
	}
	if (!ses.scored() || !ses.running() || ses.hits.len() != p.tl.targets.len()) return;
	for (sz i = ses.judge_from; i < p.tl.targets.len(); i++)
	{
		Target* t = &p.tl.targets[i];
		double err = (double)((int)(i * 37 % 15) - 7) * 0.022; // -154 .. +154 ms
		double at = ses.anchor_now + (t.sec - ses.anchor_pos) / ses.tempo + err;
		if (at > now) break;
		if (ses.hits[i].j != NONE || !ses.judges(t)) continue;
		if (i % 11 == 5) continue; // missed
		ses.key_down(t.midi, at);
		ses.key_up(t.midi, at + 0.05);
		if (i % 13 == 7) ses.key_down((char)(t.midi + 1), at + 0.01); // a wrong key
	}
}


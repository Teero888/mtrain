// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The results screen (D79, milestone 3 step 2) after a rated run (a hand on Play, or a Wait run, D257): the grade and
 accuracy with the judgement counts on the left; on the right the timing histogram (timed runs), the accuracy of every
 bar (D256) and the weak spots (D254), each with Practise (D255: back to song select with its bars marked). Retry and
 Back (D231). Hovering a column shows its numbers.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::play, mtrain::i18n, mtrain::stats, mtrain::score;
import std::io, std::math, std::time;

const String RESULTS_RETRY = "###results-retry";

fn String grade_text(Grade g)
{
	switch (g)
	{
		case SS: return "SS";
		case S: return "S";
		case A: return "A";
		case B: return "B";
		case C: return "C";
		default: return "D";
	}
}

<* Grades take the judgement colours (validated together): SS and S like Perfect, A Great, B Good, C Meh, D Miss. *>
fn Color App.grade_colour(&self, Grade g)
{
	switch (g)
	{
		case SS:
		case S: return self.judge_colour(PERFECT);
		case A: return self.judge_colour(GREAT);
		case B: return self.judge_colour(GOOD);
		case C: return self.judge_colour(MEH);
		default: return self.judge_colour(MISS);
	}
}

<* A rated run finished: sum it up and show the results. *>
fn void App.play_show_results(&self)
{
	PlayScreen* p = &self.play_screen;
	p.result.from_session(&p.ses);
	self.play_log_practice();
	self.play_record_run();
	p.panel = RESULTS;
	self.ui.nav_focus = self.ui.id(RESULTS_RETRY);
}

<* The hands a rated run plays (on Play, or waiting): right, left or both; "" for neither (D258). *>
fn String App.played_hands(&self, HandMode m)
{
	PlayScreen* p = &self.play_screen;
	bool r = p.hands[Hand.RIGHT.ordinal] == m;
	bool l = p.hands[Hand.LEFT.ordinal] == m;
	return r && l ? "both" : (r ? "right" : (l ? "left" : ""));
}

<* The personal-best key (D258) of the setup as it is (temp strings): kind "" when no hand plays or waits. *>
fn RunRecord App.setup_key(&self)
{
	PlayScreen* p = &self.play_screen;
	String play = self.played_hands(PLAY);
	String wait = self.played_hands(WAIT);
	return { .piece = p.hash, .from_bar = p.seg_a, .to_bar = p.seg_b, .kind = play.len ? "play" : (wait.len ? "wait" : ""),
	         .hands = play.len ? play : wait, .tempo_percent = (float)math::round(self.run_tempo() * 10) / 10, .rubato = p.rubato };
}

<* D221: the finished run goes into runs.csv; its personal best so far is kept for the results (D79). *>
fn void App.play_record_run(&self)
{
	PlayScreen* p = &self.play_screen;
	RunResult* r = &p.result;
	p.had_best = false;
	if (!p.hash.len) return; // not from the library: no history
	RunRecord rec = self.setup_key();
	rec.time = (long)time::now().to_seconds();
	rec.accuracy = (float)(r.accuracy * 100);
	rec.grade = grade_text(r.grade);
	rec.max_combo = r.max_combo;
	rec.perfect = r.counts[Judgement.PERFECT.ordinal];
	rec.great = r.counts[Judgement.GREAT.ordinal];
	rec.good = r.counts[Judgement.GOOD.ordinal];
	rec.meh = r.counts[Judgement.MEH.ordinal];
	rec.miss = r.counts[Judgement.MISS.ordinal];
	rec.wrong = r.wrong;
	rec.ornaments_hit = r.ornaments_hit;
	rec.ornaments_missed = r.ornaments_missed;
	rec.chords = r.chords;
	rec.first_try = r.first_try;
	rec.mean_err_ms = (float)(r.mean_err * 1000);
	rec.duration_s = (float)r.seconds;
	RunRecord* best = self.history.best(&rec);
	p.had_best = best != null;
	if (best) p.prev_best = best.accuracy;
	if (catch err = self.history.add(self.profile_dir, &rec)) io::eprintfn("saving the run failed: %s", err);
}

<*
 D222, D279: the run's line in practice.csv, written once when it finishes or is left: its playtime (any mode), and
 for a Wait or Play run its bars and hands, whether it counts as an attempt (D275) and whether it finished.
*>
fn void App.play_log_practice(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session || !p.hash.len || p.practice_logged) return;
	RunRecord key = self.setup_key();
	bool rated = key.kind.len > 0;
	bool attempt = rated && p.ses.pressed;
	bool finished = rated && p.ses.state == FINISHED;
	double secs = p.ses.practice_seconds;
	if (secs < 1 && !attempt && !finished) return;
	p.practice_logged = true;
	PracticeSession s = {
		.start = (long)time::now().to_seconds() - (long)p.ses.run_seconds, .duration_s = (float)secs, .piece = p.hash,
		.mode = rated ? key.kind : "listen", .detailed = true, .from_bar = key.from_bar, .to_bar = key.to_bar,
		.hands = key.hands, .attempt = attempt, .finished = finished,
	};
	if (catch err = self.history.add_practice(self.profile_dir, &s)) io::eprintfn("saving practice time failed: %s", err);
}

<*
 The tempo (%) shown for a run of the loaded piece: a Play run's set tempo; a Wait run's achieved one (D264), the
 bars' length at 100 % (with the run's rubato setting) over the time taken. -1 when the piece has no such bars.
*>
fn double App.shown_tempo(&self, RunRecord* r)
{
	if (r.kind != "wait") return r.tempo_percent;
	PlayScreen* p = &self.play_screen;
	int k = r.rubato ? 1 : 0;
	if (!p.has_original[k])
	{
		p.original[k].build(&p.score, r.rubato);
		p.has_original[k] = true;
	}
	return play::achieved_tempo(p.original[k].bars_seconds(r.from_bar, r.to_bar), r.duration_s);
}

<* "3 days ago" and the like. *>
fn String ago_text(long unix)
{
	long ago = (long)time::now().to_seconds() - unix;
	if (ago < 60) return i18n::tr("history.just_now");
	if (ago < 3600) return string::tformat(i18n::tr("history.minutes_ago"), ago / 60);
	if (ago < 86400) return string::tformat(i18n::tr("history.hours_ago"), ago / 3600);
	if (ago < 2 * 86400) return i18n::tr("history.day_ago");
	return string::tformat(i18n::tr("history.days_ago"), ago / 86400);
}

<* D255: back to song select with the weak spot's bars marked (hands and tempo stay as in the run). *>
fn void App.play_practise(&self, Stretch st)
{
	self.play_set_bars(st.from, st.to);
	self.play_leave();
	self.setup_reveal_bars();
}

fn String time_text(double secs) => string::tformat("%d:%02d", (int)secs / 60, (int)secs % 60);

fn void App.draw_results(&self, float w, float h)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	RunResult* r = &p.result;
	Theme* t = &u.theme;
	u.background();
	// What was played.
	String title = p.score.title.len ? p.score.title : file_title(p.source);
	u.text_in(&self.fonts.bold, title, { 40, 20, w - 80, 34 }, 26, t.text);
	String bars = p.seg_a >= 0 ? self.bars_label(p.seg_a, p.seg_b) : i18n::tr("play.whole_piece");
	// D264: a Wait run's tempo is the one achieved.
	double tempo = r.tempo * 100;
	if (!r.timed)
	{
		double achieved = play::achieved_tempo(p.tl.bars_seconds(p.seg_a, p.seg_b), r.seconds);
		if (achieved >= 0) tempo = achieved;
	}
	u.text_in(&self.fonts.regular, string::tformat(i18n::tr("results.what"), bars, hand_mode_label(p.hands[0]),
	          hand_mode_label(p.hands[1]), tempo), { 40, 56, w - 80, 22 }, 16, t.text_dim);

	// Left: grade, accuracy, counts.
	float top = 96;
	float lw = math::clamp(w * 0.28f, 260.0f, 380.0f);
	u.text_in(&self.fonts.bold, grade_text(r.grade), { 40, top, lw, 120 }, 112, self.grade_colour(r.grade), 0);
	float y = top + 128;
	String acc = string::tformat(i18n::tr(r.timed ? "results.accuracy" : "results.first_try"), r.accuracy * 100);
	u.text_in(&self.fonts.bold, acc, { 40, y, lw, 40 }, 32, t.text, 0);
	y += 42;
	// D79: against the personal best with the same key (D258).
	if (p.hash.len)
	{
		double delta = r.accuracy * 100 - p.prev_best;
		String vs = !p.had_best ? i18n::tr("results.first_like_this") :
		            (delta > 0.005 ? string::tformat(i18n::tr("results.new_best"), delta) :
		             string::tformat(i18n::tr("results.below_best"), -delta, p.prev_best));
		u.text_in(&self.fonts.regular, vs, { 40, y, lw, 22 }, 15, p.had_best && delta > 0.005 ? t.good : t.text_dim, 0);
		y += 30;
	}
	else
	{
		y += 8;
	}
	if (r.timed)
	{
		Judgement[5] js = { PERFECT, GREAT, GOOD, MEH, MISS };
		foreach (j : js)
		{
			self.results_line(40, y, lw, self.judge_colour(j), i18n::tr(string::tformat("judge.%s", j.key)), string::tformat("%d", r.counts[j.ordinal]));
			y += 26;
		}
		self.results_line(40, y, lw, t.bad, i18n::tr("results.wrong"), string::tformat("%d", r.wrong));
		y += 26;
		if (r.ornaments_hit + r.ornaments_missed > 0)
		{
			self.results_line(40, y, lw, {}, i18n::tr("results.ornaments"), string::tformat("%d / %d", r.ornaments_hit, r.ornaments_hit + r.ornaments_missed));
			y += 26;
		}
		self.results_line(40, y, lw, {}, i18n::tr("results.max_combo"), string::tformat("%dx", r.max_combo));
		y += 26;
	}
	else
	{
		self.results_line(40, y, lw, {}, i18n::tr("results.chords"), string::tformat("%d / %d", r.first_try, r.chords));
		y += 26;
		self.results_line(40, y, lw, t.bad, i18n::tr("results.wrong"), string::tformat("%d", r.wrong));
		y += 26;
	}
	self.results_line(40, y, lw, {}, i18n::tr("results.time"), time_text(r.seconds));

	// Right: timing, accuracy per bar, weak spots.
	float rx = 40 + lw + 48;
	float rw = w - rx - 40;
	float ry = top + 6;
	if (r.timed)
	{
		u.text_in(&self.fonts.bold, i18n::tr("results.timing"), { rx, ry, rw, 24 }, 18, t.text, 0);
		String mean = math::abs(r.mean_err) < 0.0005 ? i18n::tr("results.mean_on") :
		              string::tformat(i18n::tr(r.mean_err > 0 ? "results.mean_late" : "results.mean_early"), math::abs(r.mean_err) * 1000);
		if (r.timed_hits) u.text_in(&self.fonts.regular, mean, { rx, ry, rw, 24 }, 15, t.text_dim, 1);
		ry += 30;
		self.draw_histogram({ rx, ry, rw, 96 });
		ry += 96 + 34;
	}
	u.text_in(&self.fonts.bold, i18n::tr(r.timed ? "results.per_bar" : "results.per_bar_wait"), { rx, ry, rw, 24 }, 18, t.text, 0);
	ry += 30;
	self.draw_bar_graph({ rx, ry, rw, 104 });
	ry += 104 + 34;
	u.text_in(&self.fonts.bold, i18n::tr("results.weak"), { rx, ry, rw, 24 }, 18, t.text, 0);
	ry += 30;
	if (r.weak_n == 0) u.text_in(&self.fonts.regular, i18n::tr("results.weak_none"), { rx, ry, rw, 24 }, 15, t.text_dim, 0);
	Theme saved = self.bar_theme();
	for (int i = 0; i < r.weak_n; i++)
	{
		Stretch st = r.weak[i];
		u.push_layout({ rx, ry, rw, u.theme.widget_h });
		u.begin_row(u.theme.widget_h);
		String line = string::tformat(i18n::tr(r.timed ? "results.weak_line" : "results.weak_line_wait"), self.bars_label(st.from, st.to),
		                              st.accuracy * 100, st.misses, st.wrong);
		gfx::Rect lr = u.next_rect(math::max(rw - 150, 100.0f), u.theme.widget_h);
		u.text_in(&self.fonts.regular, line, lr, 15, t.text, 0);
		if (u.button(string::tformat("%s##weak-%d", i18n::tr("results.practise"), i), 130)) self.play_practise(st);
		u.end_row();
		u.pop_layout();
		ry += u.theme.widget_h + 6;
	}
	u.theme = saved;

	// Retry, Back.
	u.push_layout({ 40, h - 40 - u.theme.widget_h, lw, u.theme.widget_h });
	u.begin_row(u.theme.widget_h);
	if (u.button(string::tformat("%s%s", i18n::tr("play.retry"), RESULTS_RETRY), 0, true)) self.play_retry();
	if (u.button(i18n::tr("play.back"), 0)) self.play_leave();
	if (p.hash.len && u.button(i18n::tr("history.open"), 0)) self.history_open(PLAY); // D260
	u.end_row();
	u.pop_layout();
}

<* A line of the counts: a colour chip (the identity; none when c is empty), the label, the number on the right. *>
fn void App.results_line(&self, float x, float y, float w, Color c, String label, String value)
{
	Ui* u = &self.ui;
	if (c.a) self.r.rounded_rect({ x, y + 6, 10, 10 }, 3, c);
	u.text_in(&self.fonts.regular, label, { x + 18, y, w - 120, 22 }, 16, u.theme.text, 0);
	u.text_in(&self.fonts.regular, value, { x + w - 100, y, 100, 22 }, 16, u.theme.text, 1);
}

<* A small tooltip near the mouse. *>
fn void App.results_tip(&self, String text)
{
	Ui* u = &self.ui;
	float tw = self.fonts.regular.measure(text, 14) + 20;
	float x = math::min(u.in.mx + 14, self.r.view_w - tw - 8);
	gfx::Rect box = { x, u.in.my - 34, tw, 26 };
	self.r.rounded_rect(box, 6, u.theme.panel.with_alpha(1));
	self.r.rounded_rect(box, 6, u.theme.border, 1);
	u.text_in(&self.fonts.regular, text, box, 14, u.theme.text, 0.5f);
}

<* D79: the timing errors in 10 ms bins (early left, late right), coloured by their window; the average marked. *>
fn void App.draw_histogram(&self, gfx::Rect g)
{
	Ui* u = &self.ui;
	RunResult* r = &self.play_screen.result;
	int most = 1;
	foreach (c : r.hist) most = math::max(most, c);
	float slot = g.w / play::HIST_BINS;
	float bw = math::max(slot - 2, 1.0f); // a 2 px gap between columns
	int hover = -1;
	for (int b = 0; b < play::HIST_BINS; b++)
	{
		double centre = ((double)b + 0.5) / play::HIST_BINS * 2 * play::WIN_MEH - play::WIN_MEH;
		float x = g.x + (float)b * slot + 1;
		if (u.mouse_over({ x - 1, g.y, slot, g.h })) hover = b;
		if (r.hist[b] == 0) continue;
		float bh = math::max((float)r.hist[b] / most * (g.h - 4), 2.0f);
		self.r.rounded_rect({ x, g.bottom() - bh, bw, bh + 3 }, math::min(3.0f, bw / 2), self.judge_colour(play::judgement_of(centre)));
	}
	// Baseline and the centre (0 ms), recessive.
	self.r.rect({ g.x, g.bottom(), g.w, 1 }, u.theme.border.fade(3));
	self.r.rect({ g.x + g.w / 2 - 0.5f, g.y, 1, g.h }, u.theme.border.fade(2));
	if (r.timed_hits)
	{
		float mx = g.x + g.w / 2 + (float)(math::clamp(r.mean_err, -play::WIN_MEH, play::WIN_MEH) / play::WIN_MEH) * g.w / 2;
		self.r.line(mx - 5, g.y - 8, mx, g.y - 3, 2, u.theme.text);
		self.r.line(mx, g.y - 3, mx + 5, g.y - 8, 2, u.theme.text);
	}
	float ly = g.bottom() + 6;
	u.text_in(&self.fonts.regular, i18n::tr("results.early"), { g.x, ly, 200, 18 }, 13, u.theme.text_dim, 0);
	u.text_in(&self.fonts.regular, "0", { g.x + g.w / 2 - 20, ly, 40, 18 }, 13, u.theme.text_dim, 0.5f);
	u.text_in(&self.fonts.regular, i18n::tr("results.late"), { g.right() - 200, ly, 200, 18 }, 13, u.theme.text_dim, 1);
	if (hover >= 0)
	{
		int lo = hover * 10 - 180;
		self.results_tip(string::tformat(i18n::tr("results.bin_tip"), lo, lo + 10, r.hist[hover]));
	}
}

<* D256: a column per bar of the run, its height the bar's accuracy, coloured by its grade; a red mark under bars
   with misses or wrong notes; the 90 % line (weak below it, D254). *>
fn void App.draw_bar_graph(&self, gfx::Rect g)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	RunResult* r = &p.result;
	int n = (int)r.bars.len();
	if (n == 0) return;
	float slot = g.w / n;
	float gap = slot >= 6 ? 2 : 0;
	float bw = math::max(slot - gap, 1.0f);
	int hover = -1;
	for (int k = 0; k < n; k++)
	{
		BarScore* bs = &r.bars[k];
		float x = g.x + (float)k * slot + gap / 2;
		if (u.mouse_over({ g.x + (float)k * slot, g.y, slot, g.h + 14 })) hover = k;
		if (bs.n == 0) continue; // nothing to play in it
		double acc = bs.accuracy();
		float bh = math::max((float)acc * (g.h - 4), 2.0f);
		self.r.rounded_rect({ x, g.bottom() - bh, bw, bh + 3 }, math::min(3.0f, bw / 2), self.grade_colour(play::grade_of(acc)));
		if (bs.misses + bs.wrong > 0) self.r.rounded_rect({ x, g.bottom() + 4, bw, 4 }, 2, self.judge_colour(MISS));
	}
	self.r.rect({ g.x, g.bottom(), g.w, 1 }, u.theme.border.fade(3));
	float y90 = g.bottom() - (float)play::WEAK_BELOW * (g.h - 4);
	for (float x = g.x; x < g.right(); x += 8) self.r.rect({ x, y90, math::min(4.0f, g.right() - x), 1 }, u.theme.border.fade(2));
	u.text_in(&self.fonts.regular, "90 %", { g.right() + 4, y90 - 8, 40, 16 }, 12, u.theme.text_dim, 0);
	// Bar numbers (as written), spaced so they don't collide.
	int step = math::max(1, (int)math::ceil(48 / slot));
	for (int k = 0; k < n; k += step)
	{
		String num = p.score.measures[p.tl.bars[(sz)(r.first_bar + k)].measure].number;
		u.text_in(&self.fonts.regular, num, { g.x + (float)k * slot, g.bottom() + 12, 48, 16 }, 12, u.theme.text_dim, 0);
	}
	if (hover >= 0)
	{
		BarScore* bs = &r.bars[hover];
		String num = p.score.measures[p.tl.bars[(sz)(r.first_bar + hover)].measure].number;
		String tip = bs.n == 0 ? string::tformat(i18n::tr("results.bar_empty"), num) :
		             string::tformat(i18n::tr(r.timed ? "results.bar_tip" : "results.bar_tip_wait"), num, bs.accuracy() * 100, bs.misses, bs.wrong);
		self.results_tip(tip);
	}
}

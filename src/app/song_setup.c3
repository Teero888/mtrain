// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The setup of a run in song select's panel (D240): each hand's mode (D157), tempo, metronome, rubato, the bars to
 play (D241: "from bar" / "to bar" fields, Whole piece, Save as segment) on a sheet music preview, and the saved
 segments (D171). It works on the piece loaded on the play screen (play_load_score), so Play starts the run at once.

 The sheet preview (D245): dragging scrolls it (so does the wheel), right-dragging marks bars (D170), a right click
 clears them (D193), the marked range's edges can be dragged (D141); while marking or moving an edge, the mouse near
 or past the preview's left or right edge scrolls it that way (D249). A thin line shows where the preview plays.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::score, mtrain::i18n, mtrain::play, mtrain::bind, mtrain::stats;
import std::math;

const String SETUP_FROM = "##setup-from";
const String SETUP_TO = "##setup-to";
const float EDGE_ZONE = 60;   // D249: px from the preview's edge where marking scrolls it
const float EDGE_SPEED = 30;  // staff spaces per second at the edge (twice that far past it)

fn void App.draw_song_setup(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Theme saved = self.bar_theme();
	defer u.theme = saved;
	float row = u.theme.widget_h;
	// Each hand (D157); one row per hand where both don't fit.
	bool split = u.layout().area.w < 700;
	u.begin_row(row);
	foreach (hand : (Hand[2]){ RIGHT, LEFT })
	{
		if (hand == LEFT && split)
		{
			u.end_row();
			u.begin_row(row);
		}
		String name = i18n::tr(hand == RIGHT ? "play.right_hand" : "play.left_hand");
		gfx::Rect lr = u.next_rect(self.fonts.regular.measure(name, u.theme.text_size) + 4, row);
		u.text_in(u.font, name, lr, u.theme.text_size, hand_colour(u, hand), 0);
		foreach (m : HandMode::values)
		{
			String label = string::tformat("%s##%s-%s", hand_mode_label(m), hand == RIGHT ? "rh" : "lh", m.key);
			if (u.button(label, 0, p.hands[hand.ordinal] == m)) self.play_set_hand(hand, m);
		}
		u.space(12);
	}
	u.end_row();
	// Tempo, metronome, rubato.
	u.begin_row(row);
	Layout* l = u.layout();
	u.push_layout({ l.x, l.y, math::clamp(l.area.right() - l.x - 330, 200.0f, 340.0f), row });
	if (self.setup_waits())
	{
		// D266: a Wait run is always at 100 %: nothing to set.
		u.text_in(u.font, i18n::tr("play.tempo_wait"), u.next_rect(0, row), u.theme.text_size, u.theme.text_dim, 0);
	}
	else
	{
		float tempo = p.tempo_pct;
		if (u.slider(i18n::tr("play.tempo"), &tempo, 20, 200, "%.0f %%", 5)) self.play_set_tempo(tempo);
	}
	u.pop_layout();
	bool metro = p.metronome;
	if (u.toggle(i18n::tr("play.metronome"), &metro, 170)) self.play_set_metronome(metro);
	bool rubato = p.rubato;
	if (u.toggle(i18n::tr("play.rubato"), &rubato, 140)) self.play_set_rubato(rubato);
	u.end_row();
	// The bars to play (D241).
	u.begin_row(row);
	if (u.button(i18n::tr("play.whole_piece"), 0, p.seg_a < 0))
	{
		self.play_clear_bars();
		self.setup_reveal_bars();
	}
	u.space(8);
	self.setup_bar_field(SETUP_FROM, &p.from_text, i18n::tr("play.from_bar"), row);
	self.setup_bar_field(SETUP_TO, &p.to_text, i18n::tr("play.to_bar"), row);
	u.space(8);
	if (p.seg_a >= 0 && p.segment < 0 && u.button(i18n::tr("play.save_segment"), 0)) self.play_save_segment();
	u.end_row();
	// The sheet preview takes what is left, apart from the segments' row below it.
	float rest = u.layout().area.bottom() - u.layout().y - row - u.theme.spacing;
	gfx::Rect sheet = u.next_rect(0, math::max(120.0f, rest));
	self.draw_sheet_preview(sheet);
	self.draw_segment_row(row);
}

<* A small "from bar" / "to bar" field (written bar numbers); the bars change as soon as both fit. *>
fn void App.setup_bar_field(&self, String id, DString* text, String label, float row)
{
	Ui* u = &self.ui;
	gfx::Rect lr = u.next_rect(self.fonts.regular.measure(label, u.theme.text_size) + 2, row);
	u.text_in(u.font, label, lr, u.theme.text_size, u.theme.text_dim, 0);
	Layout* l = u.layout();
	u.push_layout({ l.x, l.y, 76, row }); // the row moves on past it when popped
	if (u.text_input(id, text, "", null)) self.setup_apply_fields();
	u.pop_layout();
}

<* The first bar (in playing order, from `from` on) with the written number num; -1 if none. *>
fn int App.bar_numbered(&self, String num, int from)
{
	PlayScreen* p = &self.play_screen;
	num = num.trim();
	if (!num.len) return -1;
	for (int k = math::max(from, 0); k < (int)p.tl.bars.len(); k++)
	{
		if (p.score.measures[p.tl.bars[k].measure].number == num) return k;
	}
	return -1;
}

<*
 D241: the fields typed: from the first bar with that number, to the first one with the "to" number at or after it
 (a repeat's second time is picked on the sheet); one field empty means from the start or to the end, both empty the
 whole piece. Something that doesn't fit changes nothing.
*>
fn void App.setup_apply_fields(&self)
{
	PlayScreen* p = &self.play_screen;
	String f = p.from_text.str_view().trim();
	String t = p.to_text.str_view().trim();
	int n = (int)p.tl.bars.len();
	if (n == 0) return;
	if (!f.len && !t.len)
	{
		self.play_clear_bars();
		self.setup_reveal_bars();
		return;
	}
	int a = f.len ? self.bar_numbered(f, 0) : 0;
	if (a < 0) return;
	int b = t.len ? self.bar_numbered(t, a) : n - 1;
	if (b < 0) return;
	self.play_set_bars(a, b);
	self.setup_reveal_bars();
}

<* The marked bars changed: the fields show them (unless being typed in), the preview plays them (D247). *>
fn void App.setup_marks_changed(&self)
{
	PlayScreen* p = &self.play_screen;
	Ui* u = &self.ui;
	if (u.focus != u.id(SETUP_FROM))
	{
		p.from_text.clear();
		if (p.seg_a >= 0) p.from_text.append(p.score.measures[p.tl.bars[p.seg_a].measure].number);
	}
	if (u.focus != u.id(SETUP_TO))
	{
		p.to_text.clear();
		if (p.seg_b >= 0) p.to_text.append(p.score.measures[p.tl.bars[p.seg_b].measure].number);
	}
	if (self.screen == SONGS) self.songs_restart_preview();
}

<* The preview shows the start of the bars to play (or of the piece). *>
fn void App.setup_reveal_bars(&self)
{
	PlayScreen* p = &self.play_screen;
	p.preview_x = p.seg_a >= 0 && p.seg_a < (int)p.eng.measures.len() ? math::max(self.bar_left(p.seg_a) - 3, 0.0f) : 0;
	self.setup_marks_changed();
}

<* The bar (in playing order) at engraving x. *>
fn int App.bar_at_x(&self, float x)
{
	PlayScreen* p = &self.play_screen;
	int b = 0;
	foreach (i, &m : p.eng.measures) if (m.x <= x) b = (int)i;
	return math::clamp(b, 0, math::max((int)p.tl.bars.len() - 1, 0));
}

<* The bar in the middle of the sheet preview (for the D86 keys in song select). *>
fn int App.setup_view_bar(&self) => self.bar_at_x(self.play_screen.preview_x + self.play_screen.preview_w / 2);

<* D241, D245: the engraved sheet, scrollable; right-drag marks the bars to play. *>
fn void App.draw_sheet_preview(&self, gfx::Rect r)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	if (e.measures.len() == 0) return;
	float sp = math::clamp(r.h / (e.bottom - e.top + 1.5f), 2.0f, 9.0f);
	float oy = r.y + r.h / 2 - (e.top + e.bottom) / 2 * sp;
	p.preview_w = r.w / sp;
	float max_x = math::max(e.width - p.preview_w + 1, 0.0f);
	bool over = u.mouse_over(r);
	if (over && u.in.scroll != 0) p.preview_x -= u.in.scroll * 6;
	// D249: marking bars or moving the range's edges near (or past) an edge scrolls that way, faster further out.
	if (p.marking || p.edge_drag != 0)
	{
		float zone = math::min(EDGE_ZONE, r.w / 4);
		float k = 0;
		if (u.in.mx < r.x + zone) k = -math::min((r.x + zone - u.in.mx) / zone, 2.0f);
		if (u.in.mx > r.right() - zone) k = math::min((u.in.mx - (r.right() - zone)) / zone, 2.0f);
		p.preview_x += k * EDGE_SPEED * u.dt;
	}
	p.preview_x = math::clamp(p.preview_x, -1.0f, max_x);
	float ox = r.x - p.preview_x * sp;
	// Marking (right-drag, D170) and the range's edges (D141) first; otherwise a drag scrolls.
	bool took = !p.preview_drag && self.play_mark_mouse(r, r.y, ox, sp);
	if (!took && over && u.in.pressed)
	{
		p.preview_drag = true;
		p.preview_drag_mx = u.in.mx;
		p.preview_drag_x = p.preview_x;
	}
	if (p.preview_drag)
	{
		p.preview_x = math::clamp(p.preview_drag_x - (u.in.mx - p.preview_drag_mx) / sp, -1.0f, max_x);
		if (!u.in.down) p.preview_drag = false;
		ox = r.x - p.preview_x * sp;
	}
	Color ink = u.theme.text;
	if (self.settings.sheet_paper)
	{
		self.r.rounded_rect(r, 10, u.theme.paper);
		ink = u.theme.paper_ink;
	}
	else
	{
		self.r.rounded_rect(r, 10, u.theme.well);
	}
	self.r.push_clip(r);
	self.draw_marked_bars(ox, oy, sp);
	Color[5] inks = { ink, ink, ink, ink, ink };
	draw_engraving_inks(&self.r, &self.fonts, e, ox, oy, sp, (r.x - ox) / sp, (r.right() - ox) / sp, inks);
	// Where the preview plays.
	SongSelect* ss = &self.songs;
	if (ss.has_session && ss.ses.state == RUNNING)
	{
		float px = ox + e.x_at(math::max(ss.ses.tick(), 0L)) * sp;
		self.r.rect({ px - 1, oy + (e.top - 0.5f) * sp, 2, (e.bottom - e.top + 1) * sp }, u.theme.accent.with_alpha(0.6f));
	}
	self.r.pop_clip();
	if (p.seg_a < 0 && !p.marking)
	{
		u.text_in(&self.fonts.regular, i18n::tr("play.mark_hint"), { r.x + 12, r.bottom() - 26, r.w - 24, 20 }, 13,
		          u.theme.text_dim, 0);
	}
}

<* D70/D86 actions in song select (bound to MIDI, as the search field takes the keys): the setup of the selected piece. *>
fn void App.songs_action(&self, Action a)
{
	PlayScreen* p = &self.play_screen;
	if (!self.songs_loaded()) return;
	switch (a)
	{
		case PLAY_PAUSE: self.songs_play();
		case TEMPO_UP: if (!self.setup_waits()) self.play_set_tempo(p.tempo_pct + 5);
		case TEMPO_DOWN: if (!self.setup_waits()) self.play_set_tempo(p.tempo_pct - 5);
		case METRONOME_TOGGLE: self.play_set_metronome(!p.metronome);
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
			self.play_practice_action(a);
	}
}

<* "under a minute", "12 min", "2 h 8 min". *>
fn String played_time(double secs)
{
	int min = (int)(secs / 60);
	if (min < 1) return i18n::tr("songs.time_short");
	if (min < 60) return string::tformat(i18n::tr("songs.time_minutes"), min);
	return string::tformat(i18n::tr("songs.time_hours"), min / 60, min % 60);
}

<* D259, D276: the piece's totals, the setup's totals and personal best, and the piece's last three runs. *>
fn void App.draw_song_history(&self)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	RunRecord key = self.setup_key();
	// D276: how much this piece, and the setup as it is now, have been played.
	Totals piece = self.history.totals(p.hash);
	u.label(string::tformat(i18n::tr("songs.piece_totals"), played_time(piece.seconds), piece.attempts, piece.finished),
	        u.theme.text_dim, 15);
	if (key.kind.len)
	{
		Totals setup = self.history.setup_totals(&key);
		String line = string::tformat(i18n::tr("songs.setup_totals"), setup.attempts, setup.finished);
		RunRecord* b = self.history.best(&key);
		if (b) line = string::tformat("%s  ·  %s", line, string::tformat(i18n::tr("songs.best"), b.grade, b.accuracy, ago_text(b.time)));
		u.label(line, b ? u.theme.text : u.theme.text_dim, 15);
	}
	RunRecord*[] mine = self.history.of_piece(p.hash);
	if (mine.len == 0) return;
	DString last;
	last.tinit();
	foreach (i, r : mine[:math::min(mine.len, (sz)3)])
	{
		if (i) last.append("  ·  ");
		last.appendf("%s %.1f %% (%s)", r.grade, r.accuracy, ago_text(r.time));
	}
	u.label(string::tformat(i18n::tr("songs.last"), last.str_view()), u.theme.text_dim, 15);
}


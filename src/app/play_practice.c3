// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Practice tools on the play screen (milestone 2 step 5): a loop over a range of bars (D12; in tempo the next pass
 follows straight on, D204), set by keys at the playhead (D86: [ and ]) or by right-dragging across bars on the sheet (D170), its edges
 draggable (D141); saved segments per piece (D70/D132) that remember their bars, hand modes and tempo (D172),
 listed in the control bar (D171, keys 1-9) and marked on the minimap. Bars are counted in playing order (D39), so
 the first and second time through a repeat are different bars.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::score, mtrain::i18n;
import mtrain::play, mtrain::bind, mtrain::store, mtrain::store::paths;
import std::io, std::math, std::collections::list;

struct Segment
{
	String name;    // owned
	int from;       // bars in playing order (indices into Timeline.bars)
	int to;
	HandMode[2] hands;
	float tempo;    // %
}

fn void Segment.free(&self) => free(self.name);

fn void PlayScreen.practice_init(&self)
{
	self.segments.init(mem);
	self.seg_name.init(mem);
	self.loop_a = -1;
	self.loop_b = -1;
	self.segment = -1;
	self.practice = true;
}

fn void PlayScreen.practice_free(&self)
{
	if (!self.practice) return;
	foreach (&sg : self.segments) sg.free();
	self.segments.free();
	self.seg_name.free();
}

<* "5–12": the bars' numbers as written (D39: a repeated bar keeps its number). *>
fn String App.bars_label(&self, int a, int b)
{
	PlayScreen* p = &self.play_screen;
	String na = p.score.measures[p.tl.bars[a].measure].number;
	String nb = p.score.measures[p.tl.bars[b].measure].number;
	if (a == b) return string::tformat(i18n::tr("play.bar_one"), na);
	return string::tformat(i18n::tr("play.bars"), na, nb);
}

fn double App.bar_sec(&self, int b)
{
	PlayScreen* p = &self.play_screen;
	return b < (int)p.tl.bars.len() ? p.tl.bars[b].sec : p.tl.length;
}

<* The bar at the playhead (in playing order). *>
fn int App.play_bar_now(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.tl.bars.len() == 0) return 0;
	return (int)p.tl.bar_at(p.ses.tick());
}

<* Sets the loop to bars a..b (either order) and switches it on or off. *>
fn void App.play_set_loop(&self, int a, int b, bool on)
{
	PlayScreen* p = &self.play_screen;
	int n = (int)p.tl.bars.len();
	if (n == 0) return;
	p.loop_a = math::clamp(math::min(a, b), 0, n - 1);
	p.loop_b = math::clamp(math::max(a, b), 0, n - 1);
	p.loop_on = on;
	if (p.segment >= 0)
	{
		Segment* sg = &p.segments[p.segment];
		if (sg.from != p.loop_a || sg.to != p.loop_b) p.segment = -1;
	}
	if (p.has_session) p.ses.set_loop(on, self.bar_sec(p.loop_a), self.bar_sec(p.loop_b + 1), self.play_now());
	self.play_flush();
}

<* D193: no loop and no segment selected (saved segments stay saved). *>
fn void App.play_clear_loop(&self)
{
	PlayScreen* p = &self.play_screen;
	p.loop_a = -1;
	p.loop_b = -1;
	p.loop_on = false;
	p.segment = -1;
	p.seg_name.clear();
	if (p.has_session) p.ses.set_loop(false, 0, 0, self.play_now());
	self.play_flush();
}

<* Jumps to song second sec, keeping the run going or ready. Leaving the loop ends it. *>
fn void App.play_jump(&self, double sec)
{
	PlayScreen* p = &self.play_screen;
	if (!p.has_session) return;
	if (p.loop_on && (sec < self.bar_sec(p.loop_a) - 1e-6 || sec >= self.bar_sec(p.loop_b + 1) - 1e-6))
	{
		self.play_set_loop(p.loop_a, p.loop_b, false);
	}
	double now = self.play_now();
	if (p.ses.running())
	{
		p.ses.start(now, sec);
	}
	else
	{
		p.ses.seek(sec, now);
		if (p.ses.state == PAUSED) p.ses.state = READY;
	}
	self.play_flush();
}

<* D172: a segment's bars, hand modes and tempo; the run starts again at its first bar. *>
fn void App.play_activate_segment(&self, int i)
{
	PlayScreen* p = &self.play_screen;
	if (i < 0 || i >= (int)p.segments.len()) return;
	Segment sg = p.segments[i];
	p.segment = -1; // (set again below; changing hands and tempo must not write into the old one)
	self.play_set_hand(RIGHT, sg.hands[Hand.RIGHT.ordinal]);
	self.play_set_hand(LEFT, sg.hands[Hand.LEFT.ordinal]);
	self.play_set_tempo(sg.tempo);
	self.play_set_loop(sg.from, sg.to, true);
	p.segment = i;
	p.seg_name.clear();
	p.seg_name.append(sg.name);
	self.play_jump(self.bar_sec(sg.from));
}

<* D86 S: the loop becomes a new segment (named after its bars), with the current hand modes and tempo. *>
fn void App.play_save_segment(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.loop_a < 0) return;
	foreach (i, &sg : p.segments)
	{
		if (sg.from == p.loop_a && sg.to == p.loop_b)
		{
			p.segment = (int)i; // already saved
			return;
		}
	}
	Segment sg = { .name = self.bars_label(p.loop_a, p.loop_b).copy(mem), .from = p.loop_a, .to = p.loop_b,
	               .hands = p.hands, .tempo = p.tempo_pct };
	p.segments.push(sg);
	p.segment = (int)p.segments.len() - 1;
	p.seg_name.clear();
	p.seg_name.append(sg.name);
	self.play_save_options();
}

fn void App.play_delete_segment(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.segment < 0) return;
	p.segments[p.segment].free();
	p.segments.remove_at(p.segment);
	p.segment = -1;
	self.play_save_options();
}

<* While a segment is active, its hand modes and tempo follow what is set (D172). *>
fn void App.play_segment_follow(&self)
{
	PlayScreen* p = &self.play_screen;
	if (!p.practice || p.segment < 0) return;
	Segment* sg = &p.segments[p.segment];
	sg.hands = p.hands;
	sg.tempo = p.tempo_pct;
}

<* The practice actions (D58, D70, D86). Returns false for other actions. *>
fn bool App.play_practice_action(&self, Action a)
{
	PlayScreen* p = &self.play_screen;
	int n = (int)p.tl.bars.len();
	if (n == 0) return false;
	int bar = self.play_bar_now();
	switch (a)
	{
		case LOOP_TOGGLE:
			if (p.loop_a < 0) { self.play_set_loop(bar, bar, true); } else { self.play_set_loop(p.loop_a, p.loop_b, !p.loop_on); }
		case SET_SEGMENT_START:
			self.play_set_loop(bar, p.loop_b >= bar ? p.loop_b : bar, true);
		case SET_SEGMENT_END:
			self.play_set_loop(p.loop_a >= 0 && p.loop_a <= bar ? p.loop_a : bar, bar, true);
		case SAVE_LOOP_AS_SEGMENT:
			self.play_save_segment();
		case PREV_BAR:
			// The start of this bar, or of the one before when already there.
			int to = bar;
			if (p.ses.pos <= self.bar_sec(bar) + 0.05) to = math::max(bar - 1, 0);
			self.play_jump(self.bar_sec(to));
		case NEXT_BAR:
			self.play_jump(self.bar_sec(math::min(bar + 1, n - 1)));
		case PREV_SEGMENT:
		case NEXT_SEGMENT:
			int count = (int)p.segments.len();
			if (count == 0)
			{
				// No segments yet: a bar back or on.
				return self.play_practice_action(a == PREV_SEGMENT ? Action.PREV_BAR : Action.NEXT_BAR);
			}
			int cur = p.segment;
			if (cur < 0)
			{
				// The segment around (or after) the playhead.
				cur = a == PREV_SEGMENT ? count : -1;
				foreach (i, &sg : p.segments) if (sg.from <= bar && bar <= sg.to) cur = (int)i;
			}
			int next = a == PREV_SEGMENT ? cur - 1 : cur + 1;
			self.play_activate_segment(math::clamp(next, 0, count - 1));
		case JUMP_SEGMENT_1: case JUMP_SEGMENT_2: case JUMP_SEGMENT_3: case JUMP_SEGMENT_4: case JUMP_SEGMENT_5:
		case JUMP_SEGMENT_6: case JUMP_SEGMENT_7: case JUMP_SEGMENT_8: case JUMP_SEGMENT_9:
			self.play_activate_segment((int)a.ordinal - (int)Action.JUMP_SEGMENT_1.ordinal);
		default:
			return false;
	}
	return true;
}

// ---------------------------------------------------------------------------------------------
// piece.ini: [segment.N] name, from, to, right, left, tempo (bars in playing order, from 0)

fn void App.play_load_segments(&self, IniDoc* doc)
{
	PlayScreen* p = &self.play_screen;
	int n = (int)p.tl.bars.len();
	for (int i = 1; i < 100; i++)
	{
		String sec = string::tformat("segment.%d", i);
		long? from = doc.get_int(sec, "from");
		long? to = doc.get_int(sec, "to");
		if (catch from) break;
		if (catch to) break;
		if (from < 0 || to < from || to >= n) continue;
		Segment sg = { .from = (int)from, .to = (int)to, .hands = p.hands, .tempo = p.tempo_pct };
		sg.name = (doc.get(sec, "name") ?? self.bars_label((int)from, (int)to)).copy(mem);
		foreach (h : (Hand[2]){ RIGHT, LEFT })
		{
			if (try m = doc.get(sec, h == RIGHT ? "right" : "left"))
			{
				foreach (hm : HandMode::values) if (hm.key == m) sg.hands[h.ordinal] = hm;
			}
		}
		if (try t = doc.get_float(sec, "tempo")) sg.tempo = (float)math::clamp(t, 20.0, 200.0);
		p.segments.push(sg);
	}
}

<* A copy of doc without its segment sections, then the segments as they are now. *>
fn IniDoc App.play_with_segments(&self, IniDoc* doc)
{
	PlayScreen* p = &self.play_screen;
	IniDoc out;
	out.init();
	foreach (&sec : doc.sections)
	{
		if (sec.name.starts_with("segment.")) continue;
		if (sec.comment.len) out.set_comment(sec.name, sec.comment);
		foreach (&e : sec.entries) out.set(sec.name, e.key, e.value);
	}
	foreach (i, &sg : p.segments)
	{
		String sec = string::tformat("segment.%d", i + 1);
		out.set(sec, "name", sg.name);
		out.set_int(sec, "from", sg.from);
		out.set_int(sec, "to", sg.to);
		out.set(sec, "right", sg.hands[Hand.RIGHT.ordinal].key);
		out.set(sec, "left", sg.hands[Hand.LEFT.ordinal].key);
		out.set_float(sec, "tempo", sg.tempo);
	}
	return out;
}

// ---------------------------------------------------------------------------------------------
// The sheet: the loop's bars shaded; right-drag marks bars (D170), the shaded range's edges can be dragged (D141).

<* The bar (in playing order) under screen x. *>
fn int App.bar_under(&self, float mx, float ox, float sp)
{
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	float x = (mx - ox) / sp;
	int b = 0;
	foreach (i, &m : e.measures) if (m.x <= x) b = (int)i;
	return math::clamp(b, 0, (int)p.tl.bars.len() - 1);
}

<* Bar boundary nearest to screen x: the start of bar k (k = bars count: the end). *>
fn int App.boundary_under(&self, float mx, float ox, float sp)
{
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	float x = (mx - ox) / sp;
	int best = 0;
	float dist = 1e9;
	int n = (int)e.measures.len();
	for (int k = 0; k <= n; k++)
	{
		float bx = k < n ? e.measures[(sz)k].x : e.measures[(sz)(n - 1)].x + e.measures[(sz)(n - 1)].w;
		if (math::abs(bx - x) < dist)
		{
			dist = math::abs(bx - x);
			best = k;
		}
	}
	return best;
}

fn float App.bar_left(&self, int b) => self.play_screen.eng.measures[b].x;
fn float App.bar_right(&self, int b) => self.play_screen.eng.measures[b].x + self.play_screen.eng.measures[b].w;

<*
 Mouse on the sheet for the loop. Returns true when it took the press (so the sheet doesn't scroll).
 ox, sp: the engraving's placement this frame.
*>
fn bool App.play_loop_mouse(&self, gfx::Rect area, float top_y, float ox, float sp)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	if (p.tl.bars.len() == 0 || p.eng.measures.len() != p.tl.bars.len()) return false;
	bool inside = u.mouse_over(area) && u.in.my > top_y && p.panel == NONE;
	// Right-drag: mark bars (D170); a right click without dragging clears the loop and the segment (D193).
	if (inside && u.in.right_pressed)
	{
		p.marking = true;
		p.mark_moved = false;
		p.mark_mx = u.in.mx;
		p.mark_my = u.in.my;
		p.mark_from = self.bar_under(u.in.mx, ox, sp);
	}
	if (p.marking)
	{
		if (math::abs(u.in.mx - p.mark_mx) > CLICK_SLOP || math::abs(u.in.my - p.mark_my) > CLICK_SLOP) p.mark_moved = true;
		int cur = self.bar_under(u.in.mx, ox, sp);
		p.mark_a = math::min(p.mark_from, cur);
		p.mark_b = math::max(p.mark_from, cur);
		if (!u.in.right_down)
		{
			p.marking = false;
			if (p.mark_moved)
			{
				self.play_set_loop(p.mark_a, p.mark_b, true);
			}
			else
			{
				self.play_clear_loop();
			}
		}
		return true;
	}
	// Left-drag on an edge of the shaded range moves it.
	if (p.loop_a >= 0 && inside && u.in.pressed && p.edge_drag == 0)
	{
		float xa = ox + self.bar_left(p.loop_a) * sp;
		float xb = ox + self.bar_right(p.loop_b) * sp;
		float grab = math::max(6.0f, 0.6f * sp);
		if (math::abs(u.in.mx - xa) < grab)
		{
			p.edge_drag = 1;
		}
		else if (math::abs(u.in.mx - xb) < grab)
		{
			p.edge_drag = 2;
		}
		if (p.edge_drag)
		{
			p.mark_a = p.loop_a;
			p.mark_b = p.loop_b;
		}
	}
	if (p.edge_drag)
	{
		int k = self.boundary_under(u.in.mx, ox, sp);
		if (p.edge_drag == 1) p.mark_a = math::clamp(k, 0, p.mark_b);
		if (p.edge_drag == 2) p.mark_b = math::clamp(k - 1, p.mark_a, (int)p.tl.bars.len() - 1);
		if (!u.in.down)
		{
			p.edge_drag = 0;
			self.play_set_loop(p.mark_a, p.mark_b, true);
		}
		return true;
	}
	return false;
}

<* The loop's bars shaded behind the notes (while marking or dragging an edge: the range being set). *>
fn void App.draw_loop_range(&self, float ox, float oy, float sp)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	if (e.measures.len() != p.tl.bars.len() || e.measures.len() == 0) return;
	int a = p.loop_a;
	int b = p.loop_b;
	bool live = (p.marking && p.mark_moved) || p.edge_drag != 0;
	if (live)
	{
		a = p.mark_a;
		b = p.mark_b;
	}
	if (a < 0) return;
	float x0 = ox + self.bar_left(a) * sp;
	float x1 = ox + self.bar_right(b) * sp;
	float y0 = oy + (e.top - 0.5f) * sp;
	float y1 = oy + (e.bottom + 0.5f) * sp;
	bool on = p.loop_on || live;
	self.r.rect({ x0, y0, x1 - x0, y1 - y0 }, u.theme.accent.with_alpha(on ? 0.10f : 0.04f));
	Color edge = u.theme.accent.with_alpha(on ? 0.85f : 0.35f);
	self.r.rect({ x0 - 1.5f, y0, 3, y1 - y0 }, edge);
	self.r.rect({ x1 - 1.5f, y0, 3, y1 - y0 }, edge);
}

// ---------------------------------------------------------------------------------------------
// Control bar row (D171) and minimap marks

fn void App.draw_practice_row(&self, float row)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	u.begin_row(row);
	bool loop = p.loop_on;
	if (u.toggle(i18n::tr("play.loop"), &loop, 110))
	{
		if (p.loop_a < 0)
		{
			int bar = self.play_bar_now();
			self.play_set_loop(bar, bar, loop);
		}
		else
		{
			self.play_set_loop(p.loop_a, p.loop_b, loop);
		}
	}
	String range = p.loop_a >= 0 ? self.bars_label(p.loop_a, p.loop_b) : i18n::tr("play.loop_none");
	gfx::Rect lr = u.next_rect(self.fonts.regular.measure(range, u.theme.text_size) + 12, row);
	u.text_in(u.font, range, lr, u.theme.text_size, p.loop_a >= 0 ? u.theme.text : u.theme.text_dim, 0);
	if (p.loop_a >= 0 && u.button(i18n::tr("play.save_segment"), 0)) self.play_save_segment();
	u.space(16);
	// Saved segments, numbered like their keys (1-9).
	foreach (i, &sg : p.segments)
	{
		String label = string::tformat("%d  %s##segment-%d", i + 1, sg.name, i);
		if (u.button(label, 0, p.segment == (int)i)) self.play_activate_segment((int)i);
	}
	if (p.segment >= 0)
	{
		u.space(16);
		Layout* l = u.layout();
		u.push_layout({ l.x, l.y, 220, row }); // the row moves on past it when popped
		bool submitted;
		if (u.text_input(i18n::tr("play.segment_name"), &p.seg_name, i18n::tr("play.segment_name"), &submitted))
		{
			Segment* sg = &p.segments[p.segment];
			String name = p.seg_name.str_view().trim();
			if (name.len)
			{
				free(sg.name);
				sg.name = name.copy(mem);
			}
		}
		u.pop_layout();
		if (submitted) self.play_save_options();
		if (u.button(i18n::tr("play.delete_segment"), 0)) self.play_delete_segment();
	}
	u.end_row();
}

<* Saved segments as thin marks under the minimap's notes; the loop shaded. *>
fn void App.draw_minimap_practice(&self, float w, float mh)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	double len = p.tl.length;
	if (len <= 0) return;
	if (p.loop_a >= 0)
	{
		float x0 = (float)(self.bar_sec(p.loop_a) / len) * w;
		float x1 = (float)(self.bar_sec(p.loop_b + 1) / len) * w;
		self.r.rect({ x0, 0, math::max(x1 - x0, 2.0f), mh }, u.theme.accent.with_alpha(p.loop_on ? 0.22f : 0.10f));
	}
	foreach (i, &sg : p.segments)
	{
		float x0 = (float)(self.bar_sec(sg.from) / len) * w;
		float x1 = (float)(self.bar_sec(sg.to + 1) / len) * w;
		Color c = (int)i == p.segment ? u.theme.text : u.theme.text_dim;
		self.r.rect({ x0 + 1, mh - 2, math::max(x1 - x0 - 2, 2.0f), 2 }, c);
	}
}

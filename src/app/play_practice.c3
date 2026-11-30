// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Choosing what to play in song select's setup (D224, D240, milestone 2 step 5): the bars of a run, marked by
 right-dragging across bars on the sheet preview (D170, D245) or the D86 actions at its middle ([ and ]), the marked
 range's edges draggable (D141); none marked plays the whole piece (D239). Saved segments per piece (D70/D132)
 remember their bars, hand modes and tempo (D172) and are listed in the setup (D171, keys 1-9). Bars are counted in playing order
 (D39), so the first and second time through a repeat are different bars.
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
	self.from_text.init(mem);
	self.to_text.init(mem);
	self.seg_a = -1;
	self.seg_b = -1;
	self.segment = -1;
	self.practice = true;
}

fn void PlayScreen.practice_free(&self)
{
	if (!self.practice) return;
	foreach (&sg : self.segments) sg.free();
	self.segments.free();
	self.seg_name.free();
	self.from_text.free();
	self.to_text.free();
}

<*
 "bars 5-12": the bars' numbers as written (D39: a repeated bar keeps its number); when the first bar has been played
 before (a repeat), which time it is: "bars 1-2, time 2".
*>
fn String App.bars_label(&self, int a, int b)
{
	PlayScreen* p = &self.play_screen;
	String na = p.score.measures[p.tl.bars[a].measure].number;
	String nb = p.score.measures[p.tl.bars[b].measure].number;
	String label = a == b ? string::tformat(i18n::tr("play.bar_one"), na) : string::tformat(i18n::tr("play.bars"), na, nb);
	int times = 1;
	for (int k = 0; k < a; k++) if (p.tl.bars[k].measure == p.tl.bars[a].measure) times++;
	return times > 1 ? string::tformat(i18n::tr("play.time_n"), label, times) : label;
}

fn double App.bar_sec(&self, int b)
{
	PlayScreen* p = &self.play_screen;
	return b < (int)p.tl.bars.len() ? p.tl.bars[b].sec : p.tl.length;
}

<* Marks bars a..b (either order) as the ones to play. *>
fn void App.play_set_bars(&self, int a, int b)
{
	PlayScreen* p = &self.play_screen;
	int n = (int)p.tl.bars.len();
	if (n == 0) return;
	p.seg_a = math::clamp(math::min(a, b), 0, n - 1);
	p.seg_b = math::clamp(math::max(a, b), 0, n - 1);
	if (p.segment >= 0)
	{
		Segment* sg = &p.segments[p.segment];
		if (sg.from != p.seg_a || sg.to != p.seg_b) p.segment = -1;
	}
	self.setup_marks_changed();
}

<* D193: nothing marked (the whole piece, D239) and no segment selected (saved segments stay saved). *>
fn void App.play_clear_bars(&self)
{
	PlayScreen* p = &self.play_screen;
	p.seg_a = -1;
	p.seg_b = -1;
	p.segment = -1;
	p.seg_name.clear();
	self.setup_marks_changed();
}

<* D172: a segment's bars, hand modes and tempo; the sheet preview goes to its first bar. *>
fn void App.play_activate_segment(&self, int i)
{
	PlayScreen* p = &self.play_screen;
	if (i < 0 || i >= (int)p.segments.len()) return;
	Segment sg = p.segments[i];
	p.segment = -1; // (set again below; changing hands and tempo must not write into the old one)
	self.play_set_hand(RIGHT, sg.hands[Hand.RIGHT.ordinal]);
	self.play_set_hand(LEFT, sg.hands[Hand.LEFT.ordinal]);
	self.play_set_tempo(sg.tempo);
	self.play_set_bars(sg.from, sg.to);
	p.segment = i;
	p.seg_name.clear();
	p.seg_name.append(sg.name);
	self.setup_reveal_bars();
}

<* D86 S: the marked bars become a new segment (named after them), with the current hand modes and tempo. *>
fn void App.play_save_segment(&self)
{
	PlayScreen* p = &self.play_screen;
	if (p.seg_a < 0) return;
	foreach (i, &sg : p.segments)
	{
		if (sg.from == p.seg_a && sg.to == p.seg_b)
		{
			p.segment = (int)i; // already saved
			return;
		}
	}
	Segment sg = { .name = self.bars_label(p.seg_a, p.seg_b).copy(mem), .from = p.seg_a, .to = p.seg_b,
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

<* The setup's practice actions (D58, D70, D86) in song select, at the bar in the preview's middle. *>
fn bool App.play_practice_action(&self, Action a)
{
	PlayScreen* p = &self.play_screen;
	int n = (int)p.tl.bars.len();
	if (n == 0) return false;
	int bar = self.setup_view_bar();
	switch (a)
	{
		case SET_SEGMENT_START:
			self.play_set_bars(bar, p.seg_b >= bar ? p.seg_b : bar);
		case SET_SEGMENT_END:
			self.play_set_bars(p.seg_a >= 0 && p.seg_a <= bar ? p.seg_a : bar, bar);
		case SAVE_LOOP_AS_SEGMENT:
			self.play_save_segment();
		case PREV_BAR:
			p.preview_x = self.bar_left(math::max(bar - 1, 0)) - p.preview_w / 2 + 2;
		case NEXT_BAR:
			p.preview_x = self.bar_left(math::min(bar + 1, n - 1)) - p.preview_w / 2 + 2;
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
// The profile's pieces/<hash>.ini (D311): [segment.N] name, from, to, right, left, tempo (bars in playing order, from 0)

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

<* The bars of the last setup ([play] from, to), and the saved segment they are. *>
fn void App.play_load_bars(&self, IniDoc* doc)
{
	PlayScreen* p = &self.play_screen;
	int n = (int)p.tl.bars.len();
	long from = doc.get_int("play", "from") ?? -1;
	long to = doc.get_int("play", "to") ?? -1;
	if (from < 0 || to < from || to >= n) return;
	self.play_set_bars((int)from, (int)to);
	foreach (i, &sg : p.segments)
	{
		if (sg.from != p.seg_a || sg.to != p.seg_b) continue;
		p.segment = (int)i;
		p.seg_name.clear();
		p.seg_name.append(sg.name);
		break;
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
// The sheet: the marked bars shaded; right-drag marks bars (D170), the shaded range's edges can be dragged (D141).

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
 Mouse on the sheet for marking bars (in the setup). Returns true when it took the press (so the sheet doesn't
 scroll). ox, sp: the engraving's placement this frame.
*>
fn bool App.play_mark_mouse(&self, gfx::Rect area, float top_y, float ox, float sp)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	if (p.tl.bars.len() == 0 || p.eng.measures.len() != p.tl.bars.len()) return false;
	bool inside = u.mouse_over(area) && u.in.my > top_y && p.panel == NONE;
	// Right-drag: mark bars (D170); a right click without dragging clears them and the segment (D193).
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
				self.play_set_bars(p.mark_a, p.mark_b);
			}
			else
			{
				self.play_clear_bars();
			}
		}
		return true;
	}
	// Left-drag on an edge of the shaded range moves it.
	if (p.seg_a >= 0 && inside && u.in.pressed && p.edge_drag == 0)
	{
		float xa = ox + self.bar_left(p.seg_a) * sp;
		float xb = ox + self.bar_right(p.seg_b) * sp;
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
			p.mark_a = p.seg_a;
			p.mark_b = p.seg_b;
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
			self.play_set_bars(p.mark_a, p.mark_b);
		}
		return true;
	}
	return false;
}

<* The marked bars shaded behind the notes (while marking or dragging an edge: the range being set). *>
fn void App.draw_marked_bars(&self, float ox, float oy, float sp)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	Engraving* e = &p.eng;
	if (e.measures.len() != p.tl.bars.len() || e.measures.len() == 0) return;
	int a = p.seg_a;
	int b = p.seg_b;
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
	self.r.rect({ x0, y0, x1 - x0, y1 - y0 }, u.theme.accent.with_alpha(0.10f));
	Color edge = u.theme.accent.with_alpha(0.85f);
	self.r.rect({ x0 - 1.5f, y0, 3, y1 - y0 }, edge);
	self.r.rect({ x1 - 1.5f, y0, 3, y1 - y0 }, edge);
}

// ---------------------------------------------------------------------------------------------
// The setup's segment row (D171)

<* The saved segments (D171), numbered like their keys (1-9); the selected one can be renamed or deleted. *>
fn void App.draw_segment_row(&self, float row)
{
	Ui* u = &self.ui;
	PlayScreen* p = &self.play_screen;
	u.begin_row(row);
	if (p.segments.len() == 0)
	{
		gfx::Rect lr = u.next_rect(0, row);
		u.text_in(u.font, i18n::tr("play.no_segments"), lr, u.theme.text_size, u.theme.text_dim, 0);
	}
	// Saved segments, numbered like their keys (1-9).
	foreach (i, &sg : p.segments)
	{
		String label = string::tformat("%d  %s##segment-%d", i + 1, sg.name, i);
		if (u.button(label, 0, p.segment == (int)i)) self.play_activate_segment((int)i);
	}
	if (p.segment >= 0)
	{
		u.space(12);
		Layout* l = u.layout();
		u.push_layout({ l.x, l.y, 200, row }); // the row moves on past it when popped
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

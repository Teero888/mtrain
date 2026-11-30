// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Vertical scroll areas (D93, D94): mouse wheel and track clicks glide to their target (~100 ms); the thumb
 can be dragged (10x slower with Shift, D95/D96), and clicking the track centres the thumb there and keeps
 dragging from that spot. The bar is thin and widens with a highlight when the mouse comes near.
*>
module mtrain::ui;
import mtrain::gfx;
import std::math;

const float WHEEL_STEP = 80;     // logical units per wheel notch
const float SCROLL_SPEED = 25;   // exponential approach rate: ~92 % of the way in 100 ms
const float BAR_ZONE = 16;       // width of the strip on the right that grabs the mouse
const float BAR_THIN = 4;
const float BAR_WIDE = 10;
const float MIN_THUMB = 30;
const float SCROLL_PAD = 8;      // content inset on the left and top, so focus rings (7 units out) are not clipped
const float TOUCH_SLOP = 10;     // a press moving this far up or down starts scrolling (touch screens)
const float FLING_TIME = 0.35f;  // seconds of the finger's speed added at release (touch screens)

struct ScrollState
{
	float offset;    // shown scroll position
	float target;    // where the offset is gliding to
	float content_h; // content height measured last frame
	float view_h;
	float hover;     // 0..1 bar highlight
	bool dragging;
	bool drag_moved; // after a track click the thumb glides; once the mouse moves it follows directly
	float drag_y;    // unclamped thumb top (relative to the area) while dragging
	float last_my;   // mouse y last frame
	float press_y;
	bool has_items;  // the content had focusable widgets last frame; if not, the area itself is a nav stop
	sz items_mark;
}

fn float ScrollState.max_offset(&self) => math::max(0.0f, self.content_h - self.view_h);

fn float ScrollState.thumb_h(&self)
{
	if (self.content_h <= 0) return self.view_h;
	return math::min(self.view_h, math::max(MIN_THUMB, self.view_h * self.view_h / self.content_h));
}

<* Scroll offset that puts the thumb's top at y (y relative to the area's top). *>
fn float ScrollState.offset_for_thumb(&self, float y)
{
	float travel = self.view_h - self.thumb_h();
	if (travel <= 0) return 0;
	return math::clamp(y / travel, 0.0f, 1.0f) * self.max_offset();
}

fn ScrollState* Ui.scroll_state(&self, ulong id)
{
	if (try st = self.scrolls.get_ref(id)) return st;
	self.scrolls[id] = {};
	return self.scrolls.get_ref(id)!!;
}

<* Scrolls the area so that content rows top..bottom (0 = top of the content) are visible. Call before begin_scroll. *>
fn void Ui.scroll_reveal(&self, String label, float top, float bottom) => self.scroll_reveal_id(self.id(label), top, bottom);

fn void Ui.scroll_reveal_id(&self, ulong id, float top, float bottom)
{
	ScrollState* st = self.scroll_state(id);
	if (st.view_h <= 0) return;
	if (top < st.target) st.target = top;
	if (bottom > st.target + st.view_h) st.target = bottom - st.view_h;
	st.target = math::clamp(st.target, 0.0f, st.max_offset());
}

<* Jumps to an offset without gliding (e.g. 0 after opening another folder). Call before begin_scroll. *>
fn void Ui.scroll_set(&self, String label, float offset)
{
	ScrollState* st = self.scroll_state(self.id(label));
	st.offset = st.target = math::clamp(offset, 0.0f, st.max_offset());
}

<* A vertical scroll area. Everything until end_scroll() is clipped to r and scrolls. *>
fn void Ui.begin_scroll(&self, String label, gfx::Rect r)
{
	ulong id = self.id(label);
	ScrollState* st = self.scroll_state(id);
	st.view_h = r.h;
	float max_off = st.max_offset();
	if (!st.has_items)
	{
		// Nothing focusable inside (e.g. a log): up/down scroll the area itself (D98).
		self.nav_item(id, r);
		if (self.nav_take(id, UP)) st.target = math::max(0.0f, st.target - WHEEL_STEP);
		if (self.nav_take(id, DOWN)) st.target = math::min(max_off, st.target + WHEEL_STEP);
	}
	st.items_mark = self.nav_items.len();
	if (self.mouse_over(r) && self.in.scroll != 0)
	{
		st.target = math::clamp(st.target - self.in.scroll * WHEEL_STEP, 0.0f, max_off);
	}
	// Scrollbar (uses last frame's content height).
	gfx::Rect zone = { r.right() - BAR_ZONE, r.y, BAR_ZONE, r.h };
	bool near = false;
	if (max_off > 0)
	{
		float thumb_h = st.thumb_h();
		float thumb_y = (r.h - thumb_h) * (st.offset / max_off);
		near = self.mouse_over(zone);
		if (near && self.in.pressed)
		{
			self.active = id;
			st.dragging = true;
			st.last_my = self.in.my;
			float y = self.in.my - r.y;
			if ((y >= thumb_y && y < thumb_y + thumb_h) || self.fine_drag())
			{
				// On the thumb, or Shift+click on the track (D95: no jump): drag from where the thumb is.
				st.drag_y = thumb_y;
				st.drag_moved = true;
			}
			else
			{
				// D93: centre the thumb on the click and glide there; keep dragging from that grip.
				st.drag_y = y - thumb_h / 2;
				st.target = st.offset_for_thumb(st.drag_y);
				st.drag_moved = false;
				st.press_y = self.in.my;
			}
		}
	}
	if (st.dragging)
	{
		if (!self.in.down || self.active != id)
		{
			st.dragging = false;
		}
		else
		{
			// Relative movement, 10x slower with Shift (D95/D96); Shift can change mid-drag without a jump.
			st.drag_y += (self.in.my - st.last_my) * (self.fine_drag() ? FINE_DRAG : 1);
			st.last_my = self.in.my;
			if (!st.drag_moved && math::abs(self.in.my - st.press_y) > 2) st.drag_moved = true;
			if (st.drag_moved)
			{
				st.target = st.offset_for_thumb(st.drag_y);
				st.offset = st.target;
			}
		}
	}
	if (self.touch) self.touch_scroll(id, st, r, max_off);
	// D94: glide towards the target.
	float k = 1 - math::exp(-SCROLL_SPEED * self.dt);
	st.offset += (st.target - st.offset) * k;
	if (math::abs(st.target - st.offset) < 0.5f) st.offset = st.target;
	float hk = 1 - math::exp(-14 * self.dt);
	st.hover += ((near || st.dragging ? 1.0f : 0.0f) - st.hover) * hk;

	self.r.push_clip(r);
	// Content leaves room for the bar on the right (which also fits the focus ring) and is inset by SCROLL_PAD
	// on the left and top; the spacing after the last row covers the bottom.
	self.push_layout({ r.x + SCROLL_PAD, r.y - st.offset, r.w - BAR_ZONE - SCROLL_PAD, 1e9 });
	Layout* l = self.layout();
	l.y += SCROLL_PAD;
	l.scroll_id = id;
	l.content_bottom = r.y - st.offset;
}

<*
 Touch screens: a press in the area arms it (the innermost scrollable one wins, its begin_scroll comes last); once the
 finger moves TOUCH_SLOP up or down (more than sideways, so sliders keep their drags) the area follows it and takes the
 press from the widget below, which then isn't clicked; at release it glides on with the finger's speed.
*>
fn void Ui.touch_scroll(&self, ulong id, ScrollState* st, gfx::Rect r, float max_off)
{
	if (self.in.pressed && max_off > 0 && self.mouse_over(r))
	{
		self.touch_candidate = id;
		self.touch_press_x = self.in.mx;
		self.touch_press_y = self.in.my;
		st.last_my = self.in.my;
		self.touch_vel = 0;
	}
	if (self.touch_scrolling == id)
	{
		if (!self.in.down)
		{
			self.touch_scrolling = 0;
			st.target = math::clamp(st.offset - self.touch_vel * FLING_TIME, 0.0f, max_off);
			return;
		}
		float dy = self.in.my - st.last_my;
		st.last_my = self.in.my;
		st.offset = st.target = math::clamp(st.offset - dy, 0.0f, max_off);
		if (self.dt > 0) self.touch_vel += (dy / self.dt - self.touch_vel) * 0.5f;
		return;
	}
	if (self.touch_candidate != id) return;
	if (!self.in.down)
	{
		self.touch_candidate = 0;
		return;
	}
	float dy = math::abs(self.in.my - self.touch_press_y);
	float dx = math::abs(self.in.mx - self.touch_press_x);
	if (dy > TOUCH_SLOP && dy > dx)
	{
		self.touch_scrolling = id;
		self.touch_candidate = 0;
		self.active = id; // the press no longer belongs to the widget under it
		st.last_my = self.in.my;
	}
}

fn void Ui.end_scroll(&self, gfx::Rect r)
{
	Layout l = self.pop_layout();
	self.r.pop_clip();
	ScrollState* st = self.scroll_state(l.scroll_id);
	if (!self.nav_suspended) st.has_items = self.nav_items.len() > st.items_mark;
	if (!st.has_items) self.nav_ring(l.scroll_id, r, 12);
	st.content_h = math::max(l.content_bottom, l.y) - l.area.y;
	st.view_h = r.h;
	float max_off = st.max_offset();
	st.target = math::min(st.target, max_off);
	st.offset = math::min(st.offset, max_off);
	if (max_off > 0)
	{
		float thumb_h = st.thumb_h();
		float thumb_y = r.y + (r.h - thumb_h) * (st.offset / max_off);
		float w = BAR_THIN + (BAR_WIDE - BAR_THIN) * st.hover;
		Color c = self.theme.text_dim.with_alpha(0.5f).mix(self.theme.text.with_alpha(0.8f), st.hover);
		if (st.dragging) c = self.theme.accent;
		if (st.hover > 0.01f)
		{
			self.r.rounded_rect({ r.right() - BAR_WIDE - 3, r.y, BAR_WIDE, r.h }, BAR_WIDE / 2,
			                    self.theme.panel_hover.with_alpha(0.6f * st.hover));
		}
		self.r.rounded_rect({ r.right() - w - 3 - (BAR_WIDE - w) / 2, thumb_y, w, thumb_h }, w / 2, c);
	}
	// The parent continues below the scroll area.
	Layout* p = self.layout();
	p.y = math::max(p.y, r.bottom() + self.theme.spacing);
	p.content_bottom = math::max(p.content_bottom, r.bottom());
}

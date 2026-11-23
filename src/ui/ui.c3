// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 mtrain's own immediate-mode UI (D29): widgets are functions called every frame; state that must survive
 between frames (hover animations, scroll offsets, focus) is keyed by a hashed widget id.
 Coordinates are logical units (the renderer's view space).
*>
module mtrain::ui;
import mtrain::gfx, glfw;
import std::math, std::collections::map, std::collections::list, std::hash::fnv64a;

<* Colours and metrics. D17: one built-in dark osu!-like theme whose colours are configurable. *>
struct Theme
{
	Color bg_top, bg_bottom;  // window background gradient
	Color panel, panel_hover;
	Color accent, accent2;    // pink, blue
	Color text, text_dim;
	Color border;
	Color good, bad;
	float radius;
	float text_size;
	float spacing;
	float padding;
	float widget_h;
}

fn Theme default_theme()
{
	return {
		.bg_top = gfx::rgba(36, 30, 60),
		.bg_bottom = gfx::rgba(14, 13, 22),
		.panel = gfx::rgba(34, 31, 50, 235),
		.panel_hover = gfx::rgba(52, 47, 76, 240),
		.accent = gfx::rgba(255, 102, 170),
		.accent2 = gfx::rgba(102, 204, 255),
		.text = gfx::rgba(245, 245, 250),
		.text_dim = gfx::rgba(160, 158, 180),
		.border = gfx::rgba(255, 255, 255, 28),
		.good = gfx::rgba(120, 220, 140),
		.bad = gfx::rgba(255, 90, 90),
		.radius = 12,
		.text_size = 18,
		.spacing = 8,
		.padding = 16,
		.widget_h = 40,
	};
}

<* Per-frame input, in logical units. *>
struct UiInput
{
	float mx, my;
	bool down;      // left button held
	bool pressed;   // went down this frame
	bool released;  // went up this frame
	float scroll;   // wheel steps this frame (positive = up)
	uint[32] chars;
	int char_count;
	bool backspace, del, left, right, home, end, enter, escape, tab, paste;
}

struct Layout
{
	gfx::Rect area;
	float x, y;      // cursor
	float row_h;     // tallest item in the current horizontal row
	bool horizontal;
	float content_bottom;
	ulong scroll_id; // != 0 when this layout belongs to a scroll area
}

struct Ui
{
	Renderer* r;
	Font* font;
	Font* font_semibold;
	Font* font_bold;
	Theme theme;
	UiInput in;
	bool input_blocked;  // e.g. the debug overlay has the mouse/keyboard
	ulong active;        // widget being pressed/dragged
	ulong focus;         // widget receiving text input
	ulong focus_candidate; // widget clicked this frame that wants focus
	sz caret;            // byte offset in the focused text
	double time;
	float dt;
	HashMap{ulong, float} anim;
	HashMap{ulong, float} scroll;
	List{Layout} layouts;
	List{ulong} ids;
	GlfwWindow* clipboard_window;
	// D57 UI sounds: called with a ui::Sound when a widget is clicked (null = silent).
	SoundFn sound_fn;
	void* sound_user;
}

enum Sound : char
{
	CLICK,
}

alias SoundFn = fn void(void* user, Sound s);

fn void Ui.play(&self, Sound s)
{
	if (self.sound_fn) self.sound_fn(self.sound_user, s);
}

fn void Ui.init(&self, Renderer* r, Font* regular, Font* semibold, Font* bold)
{
	*self = {};
	self.r = r;
	self.font = regular;
	self.font_semibold = semibold;
	self.font_bold = bold;
	self.theme = default_theme();
	self.anim.init(mem);
	self.scroll.init(mem);
	self.layouts.init(mem);
	self.ids.init(mem);
}

fn void Ui.destroy(&self)
{
	self.anim.free();
	self.scroll.free();
	self.layouts.free();
	self.ids.free();
}

<* Converts this frame's window events (framebuffer pixels) into UI input (logical units). *>
fn void Ui.feed_events(&self, InputEvent[] events, float scale, float mouse_x_px, float mouse_y_px)
{
	UiInput* in = &self.in;
	in.pressed = false;
	in.released = false;
	in.scroll = 0;
	in.char_count = 0;
	in.backspace = in.del = in.left = in.right = in.home = in.end = in.enter = in.escape = in.tab = in.paste = false;
	in.mx = mouse_x_px / scale;
	in.my = mouse_y_px / scale;
	foreach (ev : events)
	{
		switch (ev.kind)
		{
			case MOUSE_BUTTON:
				if (ev.key != glfw::MOUSE_BUTTON_LEFT) break;
				in.mx = (float)ev.x / scale;
				in.my = (float)ev.y / scale;
				if (ev.action == (int)glfw::PRESS)
				{
					in.down = true;
					in.pressed = true;
				}
				else if (ev.action == (int)glfw::RELEASE)
				{
					in.down = false;
					in.released = true;
				}
			case SCROLL:
				in.scroll += (float)ev.y;
			case CHAR:
				if (in.char_count < in.chars.len) in.chars[in.char_count++] = ev.codepoint;
			case KEY:
				if (ev.action != (int)glfw::PRESS && ev.action != (int)glfw::REPEAT) break;
				switch (ev.key)
				{
					case glfw::KEY_BACKSPACE: in.backspace = true;
					case glfw::KEY_DELETE: in.del = true;
					case glfw::KEY_LEFT: in.left = true;
					case glfw::KEY_RIGHT: in.right = true;
					case glfw::KEY_HOME: in.home = true;
					case glfw::KEY_END: in.end = true;
					case glfw::KEY_ENTER: in.enter = true;
					case glfw::KEY_ESCAPE: in.escape = true;
					case glfw::KEY_TAB: in.tab = true;
					case glfw::KEY_V: if (ev.mods & glfw::MOD_CONTROL) in.paste = true;
				}
			default:
				break;
		}
	}
}

fn void Ui.begin_frame(&self, double time, float dt)
{
	self.time = time;
	self.dt = dt;
	self.layouts.clear();
	self.ids.clear();
	self.layouts.push({ .area = { 0, 0, self.r.view_w, self.r.view_h }, .x = 0, .y = 0 });
	if (self.input_blocked)
	{
		self.in.pressed = false;
		self.in.released = self.in.down; // releasing a captured press must not click UI below the overlay
		self.in.down = false;
		self.in.scroll = 0;
		self.in.char_count = 0;
		self.in.mx = -1e9;
		self.in.my = -1e9;
	}
	// Clicking empty space drops text focus.
	if (self.in.pressed) self.focus_candidate = 0;
}

fn void Ui.end_frame(&self)
{
	if (self.in.pressed && self.focus_candidate == 0) self.focus = 0;
	if (!self.in.down) self.active = 0;
}

// ---------------------------------------------------------------------------------------------
// Ids: hash of the label (everything, including a "##suffix") mixed with the enclosing id.

fn ulong Ui.id(&self, String label)
{
	ulong seed = self.ids.len() > 0 ? self.ids[^1] : 0xcbf29ce484222325;
	ulong h = fnv64a::hash(label);
	return h ^ (seed * 0x100000001b3);
}

fn void Ui.push_id(&self, String label) => self.ids.push(self.id(label));
fn void Ui.pop_id(&self) => (void)self.ids.pop();

<* The visible part of a label ("Play##3" shows "Play"). *>
fn String display_text(String label)
{
	if (try idx = label.index_of("##")) return label[:idx];
	return label;
}

// ---------------------------------------------------------------------------------------------
// Layout

fn Layout* Ui.layout(&self) => &self.layouts[^1];

<* Starts a vertical layout inside r. *>
fn void Ui.push_layout(&self, gfx::Rect r, bool horizontal = false)
{
	self.layouts.push({ .area = r, .x = r.x, .y = r.y, .horizontal = horizontal, .content_bottom = r.y });
}

fn Layout Ui.pop_layout(&self)
{
	Layout l = self.layouts.pop()!!;
	// The parent advances past everything the child used.
	if (self.layouts.len() > 0 && l.scroll_id == 0)
	{
		Layout* p = self.layout();
		float used_h = math::max(l.content_bottom, l.y) - l.area.y;
		if (p.horizontal) {
			p.x += l.area.w + self.theme.spacing;
			p.row_h = math::max(p.row_h, used_h);
		} else {
			p.y = math::max(p.y, l.area.y + used_h + self.theme.spacing);
		}
		p.content_bottom = math::max(p.content_bottom, l.area.y + used_h);
	}
	return l;
}

<* Starts a horizontal row of height h; widgets placed in it go left to right. *>
fn void Ui.begin_row(&self, float h)
{
	gfx::Rect r = self.next_rect(0, h);
	self.push_layout(r, true);
	self.layout().row_h = h;
}

fn void Ui.end_row(&self)
{
	Layout l = self.layouts.pop()!!;
	Layout* p = self.layout();
	p.content_bottom = math::max(p.content_bottom, l.area.y + l.area.h);
}

<* Reserves a rect of w x h (w <= 0: the remaining width) at the layout cursor. *>
fn gfx::Rect Ui.next_rect(&self, float w, float h)
{
	Layout* l = self.layout();
	gfx::Rect r;
	if (l.horizontal)
	{
		float remaining = l.area.right() - l.x;
		r = { l.x, l.y, w > 0 ? w : remaining, h };
		l.x += r.w + self.theme.spacing;
		l.row_h = math::max(l.row_h, h);
	}
	else
	{
		r = { l.area.x, l.y, w > 0 ? w : l.area.w, h };
		l.y += h + self.theme.spacing;
	}
	l.content_bottom = math::max(l.content_bottom, r.bottom());
	return r;
}

fn void Ui.space(&self, float h)
{
	Layout* l = self.layout();
	if (l.horizontal) { l.x += h; } else { l.y += h; }
}

// ---------------------------------------------------------------------------------------------
// Interaction helpers

fn bool Ui.mouse_over(&self, gfx::Rect r)
{
	return r.contains(self.in.mx, self.in.my) && self.r.current_clip().contains(self.in.mx, self.in.my);
}

<* Button-like behaviour: returns true on release over the widget after a press on it. *>
fn bool Ui.clickable(&self, ulong id, gfx::Rect r)
{
	bool over = self.mouse_over(r);
	if (over && self.in.pressed) self.active = id;
	if (self.active == id && self.in.released)
	{
		self.active = 0;
		if (over) self.play(CLICK);
		return over;
	}
	return false;
}

<* Smoothly animates a per-widget value towards target (exponential approach) and returns it. *>
fn float Ui.animate(&self, ulong id, float target, float speed = 14)
{
	float cur = self.anim.get(id) ?? target;
	float k = 1 - math::exp(-speed * self.dt);
	cur += (target - cur) * k;
	if (math::abs(target - cur) < 0.001f) cur = target;
	self.anim[id] = cur;
	return cur;
}

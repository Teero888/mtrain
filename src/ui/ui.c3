// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 mtrain's own immediate-mode UI (D29): widgets are functions called every frame; state that must survive
 between frames (hover animations, scroll offsets, focus) is keyed by a hashed widget id.
 Coordinates are logical units (the renderer's view space).
*>
module mtrain::ui;
import mtrain::gfx;
import std::math, std::collections::map, std::collections::list, std::hash::fnv64a;

<*
 Colours and metrics. D17: one built-in dark osu!-like theme whose colours are configurable; hover and pressed
 shades are derived from them (D187). The colours come first, in the order of store::THEME_KEYS (color()).
*>
struct Theme
{
	Color bg_top, bg_bottom;  // window background gradient
	Color panel, panel_hover;
	Color accent, accent2;    // pink, blue
	Color text, text_dim;
	Color border;
	Color good, bad;
	Color overlay;            // D187: dims what is under a dialog or menu
	Color well;               // dark insets: piano rolls, the keyboard strip's frame, the minimap
	Color key_white, key_black; // the play screen's keyboard strip
	Color paper, paper_ink;   // D144 paper look of the sheet music
	Color highlight;          // D184: the symbol whose info is open
	Color judge_perfect, judge_great, judge_good, judge_meh; // D219: judged notes (a Miss is "bad")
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
		.accent = gfx::rgba(41, 97, 235), // D345: #2961eb
		.accent2 = gfx::rgba(102, 204, 255),
		.text = gfx::rgba(245, 245, 250),
		.text_dim = gfx::rgba(160, 158, 180),
		.border = gfx::rgba(255, 255, 255, 28),
		.good = gfx::rgba(120, 220, 140),
		.bad = gfx::rgba(237, 17, 33), // D390: osu!'s Miss red #ed1121
		.overlay = gfx::rgba(0, 0, 0, 120),
		.well = gfx::rgba(10, 10, 18, 200),
		.key_white = gfx::rgba(236, 236, 242),
		.key_black = gfx::rgba(28, 28, 36),
		.paper = gfx::rgba(248, 246, 240),
		.paper_ink = gfx::rgba(20, 20, 24),
		.highlight = gfx::rgba(255, 196, 64),
		.judge_perfect = gfx::rgba(153, 238, 255), // D390: osu!'s colours, #99eeff
		.judge_great = gfx::rgba(102, 204, 255), // #66ccff
		.judge_good = gfx::rgba(179, 217, 68), // #b3d944
		.judge_meh = gfx::rgba(255, 204, 34), // #ffcc22
		.radius = 12,
		.text_size = 18,
		.spacing = 8,
		.padding = 16,
		.widget_h = 40,
	};
}

const int THEME_COLORS = 22;

<* Colour i of the theme, in the order of store::THEME_KEYS. *>
fn Color* Theme.color(&self, sz i) => &(&self.bg_top)[i];

<* One key press (or repeat) or typed character, in the order they happened this frame. *>
struct UiKey
{
	int key;        // GLFW key code; 0 = a typed character
	int mods;       // MOD_SHIFT | MOD_CONTROL | MOD_ALT | MOD_SUPER
	uint codepoint; // the typed character when key == 0
	bool repeat;    // the key is held down (not set for characters)
}

const int MOD_MASK = gfx::MOD_SHIFT | gfx::MOD_CONTROL | gfx::MOD_ALT | gfx::MOD_SUPER;
const float FINE_DRAG = 0.1f; // D95: Shift makes slider and scrollbar drags 10x slower
const double MULTI_CLICK_TIME = 0.4; // seconds between clicks of a double/triple click
const float MULTI_CLICK_DIST = 6;    // logical units the mouse may move between them

<* Per-frame input, in logical units. *>
struct UiInput
{
	float mx, my;
	bool down;           // left button held
	bool pressed;        // went down this frame
	bool released;       // went up this frame
	int mods;            // modifiers held right now
	int press_mods;      // modifiers held at this frame's left press
	int clicks;          // 1, 2 or 3 for this frame's press (single, double, triple click)
	bool middle_pressed; // middle button went down this frame (X11 primary paste, D92)
	bool right_down;     // right button held (D170: marking a loop on the sheet)
	bool right_pressed;
	bool right_released;
	float scroll;        // wheel steps this frame (positive = up)
	UiKey[64] keys;
	int key_count;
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
	ulong active;        // widget being pressed/dragged
	// Touch screens (gfx::TOUCH): a vertical drag that starts in a scroll area scrolls it and cancels the press.
	bool touch;
	ulong touch_candidate;  // innermost scrollable area under the press
	ulong touch_scrolling;  // the area following the finger
	float touch_press_x, touch_press_y;
	float touch_vel;        // logical units per second, for the fling at release
	// A long press is a right click (held: a right drag) on a touch screen.
	double long_press_time;
	float long_press_x, long_press_y;
	bool long_press;        // the finger held still long enough: it is the right button now, until it lifts
	ulong focus;         // widget receiving text input
	ulong focus_candidate; // widget clicked this frame that wants focus
	double time;
	float dt;
	HashMap{ulong, float} anim;
	HashMap{ulong, ScrollState} scrolls;
	List{Layout} layouts;
	List{ulong} ids;
	int mod_keys;        // held modifier keys, bit k = GLFW key LEFT_SHIFT + k (left/right shift, ctrl, alt, super)
	float drag_last_x;   // slider drag (D95): mouse x last frame and the unclamped value
	float drag_value;
	bool slider_pending;  // touch: a slider pressed but not moved yet (a scroll of the list may still take it)
	float slider_press_x, slider_press_y;
	// Multi-click detection (D92 double/triple click).
	double last_click_time;
	float last_click_x, last_click_y;
	int last_clicks;
	// The focused text field (only one at a time, D92).
	TextEdit edit;
	HashMap{ulong, TextHistory} histories; // undo/redo per text field id
	ulong pending_focus;       // text field to focus when it is next drawn
	ulong keyboard_for;        // the text field the player chose (tapped, or focused for them): wants the on-screen
	                           // keyboard; fields that just hold the keys (song select's search) don't
	bool pending_select_all;
	// Clipboard: the window's clipboard / X11 primary selection, or in-memory buffers without a window (tests).
	gfx::Window* clipboard_window;
	DString local_clipboard;
	DString local_primary;
	// Keyboard/MIDI navigation (D98-D103), see nav.c3.
	ulong nav_focus;         // widget with the keyboard focus
	ulong nav_focus_at_begin; // nav_focus when the frame began (focus set during a frame is not overridden)
	bool nav_visible;        // focus ring shown (after key/MIDI use, hidden on mouse use)
	bool nav_suspended;      // drawing under a modal: widgets don't register
	NavDir nav_req;          // this frame's direction request
	bool nav_req_taken;
	bool nav_activate;       // confirm this frame
	bool nav_activate_taken;
	List{NavItem} nav_items; // this frame's focusable widgets in drawing order
	DString nav_text;        // their labels
	// Incremental search (D104/D105)
	bool search_active;
	DString search_text;
	DString search_last;     // repeated by Ctrl+S on an empty search
	int search_dir;          // 1 = forward (Ctrl+S), -1 = backward (Ctrl+R)
	int search_step;         // this frame: +1/-1 = go to the next/previous match
	bool search_changed;     // this frame: the text changed
	bool search_claimed;     // this frame: a widget searched its own entries
	bool search_failed;
	String search_label;        // "I-search" (from the string table)
	String search_failed_label; // "Failing I-search"
	int overflows;           // panels whose content stuck out of them this frame (checked by the self-tests)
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
	self.scrolls.init(mem);
	self.layouts.init(mem);
	self.ids.init(mem);
	self.histories.init(mem);
	self.local_clipboard.init(mem);
	self.local_primary.init(mem);
	self.nav_items.init(mem);
	self.nav_text.init(mem);
	self.search_text.init(mem);
	self.search_last.init(mem);
	self.search_label = "I-search";
	self.search_failed_label = "Failing I-search";
}

fn void Ui.destroy(&self)
{
	self.anim.free();
	self.scrolls.free();
	self.layouts.free();
	self.ids.free();
	self.histories.@each(; ulong id, TextHistory h) { h.free(); };
	self.histories.free();
	self.local_clipboard.free();
	self.local_primary.free();
	self.nav_items.free();
	self.nav_text.free();
	self.search_text.free();
	self.search_last.free();
}

<* Text from the clipboard (primary = false) or the X11 primary selection (primary = true). Valid until the next call. *>
fn String Ui.get_clipboard(&self, bool primary)
{
	if (self.clipboard_window) return gfx::get_clipboard(self.clipboard_window, primary);
	return primary ? self.local_primary.str_view() : self.local_clipboard.str_view();
}

fn void Ui.set_clipboard(&self, bool primary, String text)
{
	if (self.clipboard_window)
	{
		gfx::set_clipboard(self.clipboard_window, primary, text);
		return;
	}
	DString* d = primary ? &self.local_primary : &self.local_clipboard;
	d.clear();
	d.append(text);
}

<* Converts this frame's window events (framebuffer pixels) into UI input (logical units). *>
fn void Ui.feed_events(&self, InputEvent[] events, float scale, float mouse_x_px, float mouse_y_px)
{
	UiInput* in = &self.in;
	in.pressed = false;
	in.released = false;
	in.middle_pressed = false;
	in.right_pressed = false;
	in.right_released = false;
	in.clicks = 0;
	in.scroll = 0;
	in.key_count = 0;
	in.mx = mouse_x_px / scale;
	in.my = mouse_y_px / scale;
	foreach (ev : events)
	{
		if (ev.consumed) continue;
		switch (ev.kind)
		{
			case MOUSE_BUTTON:
				self.sync_mods(ev.mods);
				in.mx = (float)ev.x / scale;
				in.my = (float)ev.y / scale;
				if (ev.key == gfx::MOUSE_BUTTON_MIDDLE)
				{
					if (ev.action == (int)gfx::PRESS) in.middle_pressed = true;
					break;
				}
				if (ev.key == gfx::MOUSE_BUTTON_RIGHT)
				{
					if (ev.action == (int)gfx::PRESS)
					{
						in.right_down = true;
						in.right_pressed = true;
					}
					else if (ev.action == (int)gfx::RELEASE)
					{
						in.right_down = false;
						in.right_released = true;
					}
					break;
				}
				if (ev.key != gfx::MOUSE_BUTTON_LEFT) break;
				if (ev.action == (int)gfx::PRESS)
				{
					in.down = true;
					in.pressed = true;
					in.press_mods = ev.mods & MOD_MASK;
					in.clicks = self.count_click(ev.time, in.mx, in.my);
					self.long_press_time = ev.time;
					self.long_press_x = in.mx;
					self.long_press_y = in.my;
				}
				else if (ev.action == (int)gfx::RELEASE)
				{
					if (self.long_press)
					{
						// The finger of a long press lifts: the right button comes up.
						self.long_press = false;
						in.right_down = false;
						in.right_released = true;
						break;
					}
					in.down = false;
					in.released = true;
				}
			case SCROLL:
				in.scroll += (float)ev.y;
			case CHAR:
				if (in.key_count < in.keys.len) in.keys[in.key_count++] = { .codepoint = ev.codepoint };
			case KEY:
				self.track_mods(ev.key, ev.action, ev.mods);
				if (ev.action != (int)gfx::PRESS && ev.action != (int)gfx::REPEAT) break;
				if (in.key_count < in.keys.len) in.keys[in.key_count++] = { .key = ev.key, .mods = ev.mods & MOD_MASK, .repeat = ev.action == (int)gfx::REPEAT };
			default:
				break;
		}
	}
}

<*
 Keeps in.mods current. The modifier keys' own events are tracked by key code (on X11 a Shift press does not
 report Shift in its own mods); every other event carries the true modifier state and resyncs it.
*>
fn void Ui.track_mods(&self, int key, int action, int mods)
{
	if (key >= gfx::KEY_LEFT_SHIFT && key <= gfx::KEY_RIGHT_SUPER)
	{
		int bit = 1 << (key - gfx::KEY_LEFT_SHIFT);
		if (action == (int)gfx::RELEASE) { self.mod_keys &= ~bit; } else { self.mod_keys |= bit; }
		self.in.mods = mods_from_keys(self.mod_keys);
		return;
	}
	self.sync_mods(mods);
}

fn void Ui.sync_mods(&self, int mods)
{
	for (int k = 0; k < 4; k++)
	{
		int both = 1 << k | 1 << (k + 4); // left and right key of this modifier
		if (!(mods & (1 << k)))
		{
			self.mod_keys &= ~both;
		}
		else if (!(self.mod_keys & both))
		{
			self.mod_keys |= 1 << k;
		}
	}
	self.in.mods = mods_from_keys(self.mod_keys);
}

<* GLFW's LEFT_SHIFT..LEFT_SUPER and RIGHT_SHIFT..RIGHT_SUPER are in MOD_SHIFT..MOD_SUPER bit order. *>
fn int mods_from_keys(int keys) => (keys | keys >> 4) & 0xF;

fn bool Ui.fine_drag(&self) => (self.in.mods & gfx::MOD_SHIFT) != 0;

<* 1, 2 or 3 for a single, double or triple click; a fourth quick click starts over at 1. *>
fn int Ui.count_click(&self, double t, float x, float y)
{
	bool near = math::abs(x - self.last_click_x) <= MULTI_CLICK_DIST && math::abs(y - self.last_click_y) <= MULTI_CLICK_DIST;
	int n = near && t - self.last_click_time <= MULTI_CLICK_TIME ? self.last_clicks % 3 + 1 : 1;
	self.last_click_time = t;
	self.last_click_x = x;
	self.last_click_y = y;
	self.last_clicks = n;
	return n;
}

<* True if key was pressed (or repeated) this frame with exactly these modifiers. *>
fn bool Ui.key_pressed(&self, int key, int mods = 0)
{
	foreach (k : self.in.keys[:self.in.key_count])
	{
		if (k.key == key && k.mods == mods) return true;
	}
	return false;
}

<*
 Hides all input from the widgets drawn until resume_input(), e.g. the screen under a modal panel (D88).
 Returns the input to restore.
*>
fn UiInput Ui.suspend_input(&self)
{
	UiInput saved = self.in;
	self.nav_suspended = true;
	self.in.pressed = false;
	self.in.released = false;
	self.in.middle_pressed = false;
	self.in.right_pressed = false;
	self.in.right_released = false;
	self.in.clicks = 0;
	self.in.scroll = 0;
	self.in.key_count = 0;
	self.in.mx = -1e9;
	self.in.my = -1e9;
	return saved;
}

fn void Ui.resume_input(&self, UiInput saved)
{
	self.in = saved;
	self.nav_suspended = false;
}

fn void Ui.begin_frame(&self, double time, float dt)
{
	self.time = time;
	self.dt = dt;
	self.layouts.clear();
	self.ids.clear();
	self.layouts.push({ .area = { 0, 0, self.r.view_w, self.r.view_h }, .x = 0, .y = 0 });
	if (self.touch) self.check_long_press();
	// Clicking empty space drops text focus; the mouse hides the keyboard focus ring (D103) and ends a search.
	if (self.in.pressed)
	{
		self.focus_candidate = 0;
		self.nav_visible = false;
		self.search_end();
	}
	self.nav_items.clear();
	self.nav_text.clear();
	self.nav_focus_at_begin = self.nav_focus;
	self.overflows = 0;
	self.search_claimed = false;
	self.nav_suspended = false;
}

fn void Ui.end_frame(&self)
{
	self.search_end_frame();
	self.nav_end_frame();
	self.draw_search_box();
	self.search_changed = false;
	self.search_step = 0;
	if (self.in.pressed && self.focus_candidate == 0)
	{
		self.focus = 0;
		self.keyboard_for = 0; // a tap elsewhere puts the on-screen keyboard away
	}
	if (!self.in.down)
	{
		self.active = 0;
		self.slider_pending = false;
	}
	if (self.focus != self.edit.id) self.edit = {}; // the focused field went away or lost focus
}

// ---------------------------------------------------------------------------------------------
// Ids: hash of the label (everything, including a "##suffix") mixed with the enclosing id. With "###suffix"
// only the suffix counts, so the visible text can change without losing hover/focus state (like Dear ImGui).

fn ulong Ui.id(&self, String label)
{
	ulong seed = self.ids.len() > 0 ? self.ids[^1] : 0xcbf29ce484222325;
	String key = label;
	if (try idx = label.index_of("###")) key = label[idx..];
	ulong h = fnv64a::hash(key);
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

<*
 Height left in the current layout after reserving `reserve` for what follows below (a footer row is
 theme.widget_h + theme.spacing), at least min. Use it for lists instead of guessed numbers, so a footer ends
 exactly at the panel's padding.
*>
fn float Ui.fill_h(&self, float reserve = 0, float min = 60)
{
	Layout* l = self.layout();
	return math::max(min, l.area.bottom() - l.y - reserve);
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

<*
 Button-like behaviour: returns true on release over the widget after a press on it, or when it has the keyboard
 focus and confirm is pressed (D98). It is a navigation stop; label is what the search (D105) matches.
*>
fn bool Ui.clickable(&self, ulong id, gfx::Rect r, String label = "")
{
	self.nav_item(id, r, label);
	if (self.nav_activated(id))
	{
		self.play(CLICK);
		return true;
	}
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

const double LONG_PRESS = 0.5; // seconds a finger holds still for a right click (touch screens)
const float LONG_PRESS_SLOP = 10;

<* Touch screens: a finger held still for LONG_PRESS becomes the right button (pressed now, released when it lifts);
   the widget under it loses the press, so it isn't clicked. *>
fn void Ui.check_long_press(&self)
{
	UiInput* in = &self.in;
	if (!in.down || self.long_press || self.touch_scrolling != 0) return;
	if (self.time - self.long_press_time < LONG_PRESS) return;
	if (math::abs(in.mx - self.long_press_x) > LONG_PRESS_SLOP || math::abs(in.my - self.long_press_y) > LONG_PRESS_SLOP)
	{
		self.long_press_time = double::max; // it moved: not a long press any more
		return;
	}
	self.long_press = true;
	self.active = 0;
	self.touch_candidate = 0;
	in.down = false;
	in.right_down = true;
	in.right_pressed = true;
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

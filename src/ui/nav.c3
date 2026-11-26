// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Keyboard/MIDI navigation (D98-D105). Focusable widgets register every frame with nav_item(); the app turns
 navigation actions into requests (nav(), nav_confirm()), the focused widget may consume them while it is drawn
 (a slider takes left/right), and end_frame() resolves the rest against this frame's widgets: directions pick
 the nearest widget that way, next/previous follow drawing order. The new focus is scrolled into view.
 The focus ring shows after keyboard/MIDI use and hides on mouse use (D103).
 Ctrl+S / Ctrl+R run an Emacs-style incremental search over the widgets' labels (D104, D105).
*>
module mtrain::ui;
import mtrain::gfx, glfw;
import std::math, std::core::string::conv;

enum NavDir : char
{
	NONE,
	UP,
	DOWN,
	LEFT,
	RIGHT,
	NEXT,
	PREV,
}

struct NavItem
{
	ulong id;
	gfx::Rect rect;
	ulong scroll_id;        // innermost scroll area (0 = none)
	float content_top;      // rect in that area's content coordinates (for scrolling it into view)
	float content_bottom;
	sz text_start;          // label in Ui.nav_text (for search)
	sz text_len;
}

const float EDGE_SLACK = 4;    // how much a widget may overlap the focused one and still count as beside it
const ulong SEARCH_FOCUS = 1; // Ui.focus while searching: keys go to the search, not to bindings or fields

<* Navigation request from a bound action; resolved at the end of the frame unless a widget takes it. *>
fn void Ui.nav(&self, NavDir d)
{
	if (self.search_active) self.search_end();
	self.nav_req = d;
	self.nav_req_taken = false;
	self.nav_visible = true;
}

<* Confirm (Enter/Space or a bound MIDI control): the focused widget acts this frame. *>
fn void Ui.nav_confirm(&self)
{
	self.nav_activate = true;
	self.nav_activate_taken = false;
	self.nav_visible = true;
}

<* Registers a focusable widget for this frame. A click on it moves the keyboard focus there. Returns true if focused. *>
fn bool Ui.nav_item(&self, ulong id, gfx::Rect r, String label = "")
{
	if (self.nav_suspended) return false;
	if (self.in.pressed && self.mouse_over(r)) self.nav_focus = id;
	NavItem it = { .id = id, .rect = r, .text_start = self.nav_text.len(), .text_len = label.len };
	self.nav_text.append(label);
	for (sz i = self.layouts.len(); i > 0; i--)
	{
		Layout* l = &self.layouts[i - 1];
		if (l.scroll_id == 0) continue;
		it.scroll_id = l.scroll_id;
		it.content_top = r.y - l.area.y;
		it.content_bottom = r.bottom() - l.area.y;
		break;
	}
	self.nav_items.push(it);
	return self.nav_focus == id;
}

<* The focused widget takes a direction request (e.g. a slider takes left/right). *>
fn bool Ui.nav_take(&self, ulong id, NavDir d)
{
	if (self.nav_suspended || self.nav_focus != id || self.nav_req != d || self.nav_req_taken) return false;
	self.nav_req_taken = true;
	return true;
}

<* True once if the widget is focused and confirm was pressed this frame. *>
fn bool Ui.nav_activated(&self, ulong id)
{
	if (self.nav_suspended || !self.nav_activate || self.nav_activate_taken || self.nav_focus != id) return false;
	self.nav_activate_taken = true;
	return true;
}

fn bool Ui.nav_focused(&self, ulong id) => !self.nav_suspended && self.nav_visible && self.nav_focus == id;

<* Draws the focus ring around r if id has the visible keyboard focus. *>
fn void Ui.nav_ring(&self, ulong id, gfx::Rect r, float radius)
{
	if (!self.nav_focused(id)) return;
	// Outlines only: a filled glow would tint big widgets such as the file list.
	self.r.rounded_rect(r.shrink(-6), radius + 6, self.theme.accent.with_alpha(0.3f), 4);
	self.r.rounded_rect(r.shrink(-3), radius + 3, self.theme.accent, 2);
}

fn int Ui.nav_index(&self, ulong id)
{
	foreach (i, it : self.nav_items)
	{
		if (it.id == id) return (int)i;
	}
	return -1;
}

fn String Ui.nav_label(&self, NavItem* it) => self.nav_text.str_view()[it.text_start:it.text_len];

<* Focuses item i and scrolls it into view (with a little margin). *>
fn void Ui.nav_focus_index(&self, int i)
{
	NavItem* it = &self.nav_items[i];
	self.nav_focus = it.id;
	if (it.scroll_id) self.scroll_reveal_id(it.scroll_id, it.content_top - 8, it.content_bottom + 8);
}

<*
 The nearest item in direction d from item cur, or -1. Distance along the direction plus three times the gap
 across it (0 when they overlap), so the next row of a list wins over a far-away neighbour; ties prefer
 aligned edges.
*>
fn int Ui.nav_spatial(&self, int cur, NavDir d)
{
	gfx::Rect a = self.nav_items[cur].rect;
	float acx = a.x + a.w / 2;
	float acy = a.y + a.h / 2;
	int best = -1;
	float best_score = 1e30f;
	foreach (i, it : self.nav_items)
	{
		if (i == cur || it.id == self.nav_items[cur].id) continue;
		gfx::Rect b = it.rect;
		float bcx = b.x + b.w / 2;
		float bcy = b.y + b.h / 2;
		float main;
		float cross;
		float align;
		switch (d)
		{
			case UP:
			case DOWN:
				// Only widgets past that edge count (a little overlap allowed), so right from the last button
				// of a row never jumps to a wide widget above it.
				if (d == DOWN ? b.y < a.bottom() - EDGE_SLACK || bcy <= acy : b.bottom() > a.y + EDGE_SLACK || bcy >= acy) continue;
				main = d == DOWN ? b.y - a.bottom() : a.y - b.bottom();
				cross = math::max(0.0f, math::max(a.x, b.x) - math::min(a.right(), b.right()));
				align = math::abs(b.x - a.x);
			case LEFT:
			case RIGHT:
				if (d == RIGHT ? b.x < a.right() - EDGE_SLACK || bcx <= acx : b.right() > a.x + EDGE_SLACK || bcx >= acx) continue;
				main = d == RIGHT ? b.x - a.right() : a.x - b.right();
				cross = math::max(0.0f, math::max(a.y, b.y) - math::min(a.bottom(), b.bottom()));
				align = math::abs(b.y - a.y);
			default:
				continue;
		}
		float score = math::max(main, 0.0f) + 3 * cross + 0.01f * align;
		if (score < best_score)
		{
			best_score = score;
			best = (int)i;
		}
	}
	return best;
}

<* Resolves this frame's navigation request and confirm against the registered items. Called by end_frame. *>
fn void Ui.nav_end_frame(&self)
{
	int n = (int)self.nav_items.len();
	int cur = self.nav_index(self.nav_focus);
	if (self.nav_req != NONE && !self.nav_req_taken && n > 0)
	{
		if (cur < 0)
		{
			self.nav_focus_index(self.nav_req == PREV ? n - 1 : 0); // nothing focused yet: start at an end
		}
		else
		{
			int to = -1;
			switch (self.nav_req)
			{
				case NEXT: to = (cur + 1) % n;
				case PREV: to = (cur + n - 1) % n;
				default: to = self.nav_spatial(cur, self.nav_req);
			}
			if (to >= 0) self.nav_focus_index(to);
		}
	}
	else if (self.nav_activate && !self.nav_activate_taken && cur < 0 && n > 0)
	{
		self.nav_focus_index(0); // confirm with nothing focused just shows where the focus is
	}
	else if (self.nav_visible && cur < 0 && n > 0 && !self.search_active && self.nav_focus == self.nav_focus_at_begin)
	{
		// A new screen while using the keyboard: focus its first widget. Not when the focus was just set this
		// frame (e.g. to a panel that opens next frame).
		self.nav_focus_index(0);
	}
	self.nav_req = NONE;
	self.nav_req_taken = false;
	self.nav_activate = false;
	self.nav_activate_taken = false;
}

// ---------------------------------------------------------------------------------------------
// Incremental search (D104/D105)

fn void Ui.search_start(&self, bool forward)
{
	self.search_active = true;
	self.search_text.clear();
	self.search_dir = forward ? 1 : -1;
	self.search_failed = false;
	self.search_step = 0;
	self.search_changed = false;
	self.focus = SEARCH_FOCUS;
	self.nav_visible = true;
}

fn void Ui.search_end(&self)
{
	if (!self.search_active) return;
	self.search_active = false;
	if (self.search_text.len())
	{
		self.search_last.clear();
		self.search_last.append(self.search_text.str_view());
	}
	if (self.focus == SEARCH_FOCUS) self.focus = 0;
}

<* Ctrl+S / Ctrl+R: start a search, or go to the next / previous match; an empty search repeats the last one. *>
fn void Ui.search_again(&self, bool forward)
{
	if (!self.search_active)
	{
		self.search_start(forward);
		return;
	}
	self.search_dir = forward ? 1 : -1;
	if (self.search_text.len() == 0 && self.search_last.len())
	{
		self.search_text.append(self.search_last.str_view());
		self.search_changed = true;
		return;
	}
	self.search_step = self.search_dir;
}

<*
 Keyboard input while searching, before bindings and widgets see it. Returns true if the event belongs to the
 search (it is then hidden from everything else). Keys that mean something else end the search and pass on.
*>
fn bool Ui.search_feed(&self, InputEvent* ev)
{
	if (!self.search_active) return false;
	if (ev.kind == CHAR)
	{
		char[4] buf;
		sz n = conv::char32_to_utf8(ev.codepoint, &buf) ?? 0;
		if (n == 0) return true;
		self.search_text.append((String)buf[:n]);
		self.search_changed = true;
		return true;
	}
	if (ev.kind != KEY) return false;
	if (ev.key >= glfw::KEY_LEFT_SHIFT && ev.key <= glfw::KEY_RIGHT_SUPER) return true;
	if (ev.action == (int)glfw::RELEASE) return true;
	int mods = ev.mods & MOD_MASK;
	if (mods == glfw::MOD_CONTROL && (ev.key == glfw::KEY_S || ev.key == glfw::KEY_R))
	{
		self.search_again(ev.key == glfw::KEY_S);
		return true;
	}
	switch (ev.key)
	{
		case glfw::KEY_BACKSPACE:
			if (mods != 0) break;
			String s = self.search_text.str_view();
			if (s.len) self.search_text.delete(prev_char_start(s, s.len), s.len - prev_char_start(s, s.len));
			self.search_changed = true;
			return true;
		case glfw::KEY_ENTER:
		case glfw::KEY_KP_ENTER:
			self.search_end();
			self.nav_confirm(); // D104: Enter activates the match
			return true;
		case glfw::KEY_ESCAPE:
			self.search_end();
			return true;
		default:
			break;
	}
	if (types_text(ev.key, mods)) return true;
	self.search_end();
	return false;
}

<* Whether the key also arrives as a typed character: a printable key without Ctrl/Alt/Super. *>
fn bool types_text(int key, int mods)
{
	bool printable = (key >= glfw::KEY_SPACE && key <= glfw::KEY_GRAVE_ACCENT) || key == glfw::KEY_WORLD_1 ||
	                 key == glfw::KEY_WORLD_2 || (key >= glfw::KEY_KP_0 && key <= glfw::KEY_KP_EQUAL && key != glfw::KEY_KP_ENTER);
	return printable && (mods & MOD_MASK & ~glfw::MOD_SHIFT) == 0;
}

fn bool contains_nocase(String hay, String needle)
{
	if (needle.len == 0) return true;
	if (needle.len > hay.len) return false;
	for (sz i = 0; i + needle.len <= hay.len; i++)
	{
		bool match = true;
		for (sz j = 0; j < needle.len; j++)
		{
			char a = hay[i + j];
			char b = needle[j];
			if (a >= 'A' && a <= 'Z') a += 32;
			if (b >= 'A' && b <= 'Z') b += 32;
			if (a != b)
			{
				match = false;
				break;
			}
		}
		if (match) return true;
	}
	return false;
}

<*
 The k-th entry (k = 0..n-1) to try when searching n entries: after typing, from cur (inclusive) in the search
 direction; after Ctrl+S / Ctrl+R, from the next entry; wrapping around. Used for widgets and the file browser.
*>
fn int Ui.search_candidate(&self, int n, int cur, int k)
{
	int dir = self.search_step != 0 ? self.search_step : self.search_dir;
	int start = cur < 0 ? (dir > 0 ? 0 : n - 1) : (self.search_step != 0 ? cur + dir : cur);
	return ((start + k * dir) % n + n) % n;
}

<* Generic search over the focusable widgets' labels (unless a widget such as the file list claimed it). *>
fn void Ui.search_end_frame(&self)
{
	if (!self.search_active || self.search_claimed) return;
	if (!self.search_changed && self.search_step == 0) return;
	String needle = self.search_text.str_view();
	int n = (int)self.nav_items.len();
	int cur = self.nav_index(self.nav_focus);
	for (int k = 0; k < n; k++)
	{
		int i = self.search_candidate(n, cur, k);
		String label = self.nav_label(&self.nav_items[i]);
		if (label.len > 0 && contains_nocase(label, needle))
		{
			self.search_failed = false;
			self.nav_focus_index(i);
			return;
		}
	}
	self.search_failed = true;
}

<* A widget handles the search itself this frame (reads search_text / search_changed / search_step). *>
fn void Ui.claim_search(&self) => self.search_claimed = true;

fn void Ui.draw_search_box(&self)
{
	if (!self.search_active) return;
	String prefix = self.search_failed ? self.search_failed_label : self.search_label;
	@pool()
	{
		String text = string::tformat("%s: %s", prefix, self.search_text.str_view());
		float size = self.theme.text_size;
		float w = self.font.measure(text, size) + 48;
		gfx::Rect r = { (self.r.view_w - w) / 2, self.r.view_h - 90, w, self.theme.widget_h };
		self.r.rounded_rect(r.shrink(-4), r.h / 2 + 4, self.theme.overlay);
		self.r.rounded_rect(r, r.h / 2, self.theme.panel.with_alpha(1));
		self.r.rounded_rect(r, r.h / 2, self.search_failed ? self.theme.bad : self.theme.accent, 2);
		self.text_in(self.font, text, r, size, self.search_failed ? self.theme.bad : self.theme.text, 0.5f);
	};
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Single-line text fields (D92): caret and selection by mouse (click, drag, Shift+click, double-click word,
 triple-click all) and keyboard (Shift+arrows/Home/End, Ctrl+A, Ctrl+arrows by word), clipboard
 (Ctrl+C/X/V, Ctrl+Insert, Shift+Insert/Delete), the X11 primary selection (selecting copies, middle-click
 pastes), undo/redo grouped by typing bursts, and sideways scrolling that keeps the caret visible.
*>
module mtrain::ui;
import mtrain::gfx;
import std::math, std::core::string::conv, std::collections::list;

const double UNDO_GROUP_TIME = 1.0; // seconds of pause that end a typing burst
const int UNDO_LIMIT = 200;         // undo steps kept per field

<* State of the focused text field. *>
struct TextEdit
{
	ulong id;           // field this state belongs to (0 = none)
	sz caret;           // byte offset
	sz anchor;          // other end of the selection (== caret: nothing selected)
	float scroll_x;     // how far the text is scrolled to the left
	bool drag_select;   // mouse button held after a press in the field
	bool primary_dirty; // selection changed by the user; copy it to the primary selection once the mouse is up
	double blink_start; // caret blinking restarts on every change, so it stays visible while typing
}

fn sz TextEdit.sel_start(&self) => math::min(self.caret, self.anchor);
fn sz TextEdit.sel_end(&self) => math::max(self.caret, self.anchor);
fn bool TextEdit.has_selection(&self) => self.caret != self.anchor;

struct TextSnap
{
	String text;
	sz caret;
	sz anchor;
}

enum EditKind : char
{
	NONE,
	TYPE,
	DELETE,
	OTHER, // paste, cut, word delete, middle-click paste: always its own undo step
}

<* Undo and redo stacks of one text field. *>
struct TextHistory
{
	List{TextSnap} undo;
	List{TextSnap} redo;
	String known;       // the text as this history last saw it; anything else means the program changed it
	EditKind last_kind;
	double last_time;
	sz last_caret;
}

fn void TextHistory.clear(&self)
{
	foreach (sn : self.undo) free(sn.text);
	foreach (sn : self.redo) free(sn.text);
	self.undo.clear();
	self.redo.clear();
	self.last_kind = NONE;
}

fn void TextHistory.free(&self)
{
	self.clear();
	self.undo.free();
	self.redo.free();
	if (self.known.ptr) free(self.known);
	self.known = {};
}

fn void TextHistory.set_known(&self, String s)
{
	if (self.known.ptr) free(self.known);
	self.known = s.copy(mem);
}

<* The field's history; if the program replaced the text since we last looked, the old steps are dropped. *>
fn TextHistory* Ui.history(&self, ulong id, String text)
{
	TextHistory* h = self.histories.get_ref(id) ?? null;
	if (!h)
	{
		TextHistory fresh;
		fresh.undo.init(mem);
		fresh.redo.init(mem);
		self.histories[id] = fresh;
		h = self.histories.get_ref(id)!!;
		h.set_known(text);
	}
	if (h.known != text)
	{
		h.clear();
		h.set_known(text);
	}
	return h;
}

<* Focuses the text field with this label the next time it is drawn; select_all selects its text. It counts as chosen
   by the player (Ui.wants_keyboard). *>
fn void Ui.focus_text(&self, String label, bool select_all = false)
{
	self.pending_focus = self.id(label);
	self.pending_select_all = select_all;
}

<* A text field the player chose has the keys: a touch screen shows its keyboard. *>
fn bool Ui.wants_keyboard(&self) => self.focus != 0 && self.focus == self.edit.id && self.focus == self.keyboard_for;

fn void Ui.start_edit(&self, ulong id, DString* text)
{
	self.focus = id;
	self.edit = { .id = id, .caret = text.len(), .anchor = text.len(), .blink_start = self.time };
}

// ---------------------------------------------------------------------------------------------
// Character classes and word boundaries

<* 0 = space, 1 = word character (letters, digits, '_', anything non-ASCII), 2 = punctuation. *>
fn int char_class(char c)
{
	if (c == ' ' || c == '\t') return 0;
	if (c >= 0x80 || c == '_' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) return 1;
	return 2;
}

fn sz prev_char_start(String s, sz i)
{
	if (i == 0) return 0;
	i--;
	while (i > 0 && (s[i] & 0xC0) == 0x80) i--;
	return i;
}

fn sz next_char_start(String s, sz i)
{
	if (i >= s.len) return s.len;
	i++;
	while (i < s.len && (s[i] & 0xC0) == 0x80) i++;
	return i;
}

<* Ctrl+Left: back over spaces and punctuation, then to the start of the word. *>
fn sz word_left(String s, sz i)
{
	while (i > 0 && char_class(s[i - 1]) != 1) i--;
	while (i > 0 && char_class(s[i - 1]) == 1) i--;
	return i;
}

<* Ctrl+Right: over spaces and punctuation, then to the end of the word. *>
fn sz word_right(String s, sz i)
{
	while (i < s.len && char_class(s[i]) != 1) i++;
	while (i < s.len && char_class(s[i]) == 1) i++;
	return i;
}

<* Double-click: the run of same-class characters around i (a word, a run of spaces or of punctuation). *>
fn void word_at(String s, sz i, sz* start, sz* end)
{
	if (s.len == 0)
	{
		*start = *end = 0;
		return;
	}
	if (i >= s.len) i = prev_char_start(s, s.len);
	int c = char_class(s[i]);
	sz a = i;
	sz b = i;
	while (a > 0 && char_class(s[a - 1]) == c) a--;
	while (b < s.len && char_class(s[b]) == c) b++;
	*start = a;
	*end = b;
}

<* Pasted text on one line: line breaks become spaces, a trailing line break is dropped, other control characters go. *>
fn String single_line(String s, Allocator allocator)
{
	DString d;
	d.init(allocator);
	String t = s;
	while (t.len > 0 && (t[^1] == '\n' || t[^1] == '\r')) t = t[:t.len - 1];
	foreach (c : t)
	{
		if (c == '\n' || c == '\t') { d.append_char(' '); continue; }
		if (c < 0x20 || c == 0x7F) continue;
		d.append_char(c);
	}
	return d.str_view();
}

// ---------------------------------------------------------------------------------------------
// Editing

<* Replaces text[start:end] with insert as one edit, recording undo steps grouped by typing bursts. *>
fn void Ui.text_replace(&self, TextHistory* h, DString* text, sz start, sz end, String insert, EditKind kind)
{
	TextEdit* e = &self.edit;
	bool merge = kind != OTHER && kind == h.last_kind && !e.has_selection() && e.caret == h.last_caret &&
	             self.time - h.last_time < UNDO_GROUP_TIME;
	if (!merge)
	{
		h.undo.push({ text.str_view().copy(mem), e.caret, e.anchor });
		if (h.undo.len() > UNDO_LIMIT) free(h.undo.pop_first()!!.text);
	}
	foreach (sn : h.redo) free(sn.text);
	h.redo.clear();
	if (end > start) text.delete(start, end - start);
	text.insert_chars_at(start, insert);
	e.caret = e.anchor = start + insert.len;
	e.blink_start = self.time;
	h.last_kind = kind;
	h.last_time = self.time;
	h.last_caret = e.caret;
	h.set_known(text.str_view());
}

fn void Ui.text_insert(&self, TextHistory* h, DString* text, String insert, EditKind kind)
{
	self.text_replace(h, text, self.edit.sel_start(), self.edit.sel_end(), insert, kind);
}

<* Undo (redo = false) or redo one step. Returns true if the text changed. *>
fn bool Ui.text_undo(&self, TextHistory* h, DString* text, bool redo)
{
	List{TextSnap}* from = redo ? &h.redo : &h.undo;
	List{TextSnap}* to = redo ? &h.undo : &h.redo;
	if (from.len() == 0) return false;
	TextSnap sn = from.pop()!!;
	to.push({ text.str_view().copy(mem), self.edit.caret, self.edit.anchor });
	text.clear();
	text.append(sn.text);
	free(sn.text);
	self.edit.caret = math::min(sn.caret, text.len());
	self.edit.anchor = math::min(sn.anchor, text.len());
	self.edit.blink_start = self.time;
	h.last_kind = NONE;
	h.set_known(text.str_view());
	return true;
}

<* Moves the caret; with shift the selection grows, without it collapses. *>
fn void Ui.move_caret(&self, sz to, bool shift)
{
	self.edit.caret = to;
	if (!shift) self.edit.anchor = to;
	if (shift) self.edit.primary_dirty = true;
	self.edit.blink_start = self.time;
}

<*
 Handles one key press for the focused field. Returns true if the text changed. With nav, Tab/Shift+Tab,
 up/down and Ctrl+N/Ctrl+P stop editing and move the keyboard focus on (D101).
*>
fn bool Ui.text_key(&self, TextHistory* h, DString* text, UiKey k, bool keep_focus, bool* submitted, bool nav)
{
	TextEdit* e = &self.edit;
	String s = text.str_view();
	bool shift = (k.mods & gfx::MOD_SHIFT) != 0;
	bool ctrl = (k.mods & gfx::MOD_CONTROL) != 0;
	int plain = k.mods & ~gfx::MOD_SHIFT; // modifiers besides shift
	if (k.key == 0)
	{
		char[4] buf;
		sz n = conv::char32_to_utf8(k.codepoint, &buf) ?? 0;
		if (n == 0) return false;
		self.text_insert(h, text, (String)buf[:n], TYPE);
		return true;
	}
	if (nav)
	{
		NavDir d = NONE;
		switch (k.key)
		{
			case gfx::KEY_TAB: d = k.mods == 0 ? NEXT : (k.mods == gfx::MOD_SHIFT ? PREV : NONE);
			case gfx::KEY_UP: d = k.mods == 0 ? UP : NONE;
			case gfx::KEY_DOWN: d = k.mods == 0 ? DOWN : NONE;
			case gfx::KEY_P: d = k.mods == gfx::MOD_CONTROL ? UP : NONE;
			case gfx::KEY_N: d = k.mods == gfx::MOD_CONTROL ? DOWN : NONE;
			default: break;
		}
		if (d != NONE)
		{
			self.focus = 0;
			self.nav(d);
			return false;
		}
	}
	// Emacs: Ctrl+F / Ctrl+B move the caret like right / left (D98).
	if (k.key == gfx::KEY_F && (k.mods & ~gfx::MOD_SHIFT) == gfx::MOD_CONTROL)
	{
		self.move_caret(next_char_start(s, e.caret), shift);
		return false;
	}
	if (k.key == gfx::KEY_B && (k.mods & ~gfx::MOD_SHIFT) == gfx::MOD_CONTROL)
	{
		self.move_caret(prev_char_start(s, e.caret), shift);
		return false;
	}
	switch (k.key)
	{
		case gfx::KEY_LEFT:
			if (plain & ~gfx::MOD_CONTROL) break;
			if (!shift && !ctrl && e.has_selection()) { self.move_caret(e.sel_start(), false); break; }
			self.move_caret(ctrl ? word_left(s, e.caret) : prev_char_start(s, e.caret), shift);
		case gfx::KEY_RIGHT:
			if (plain & ~gfx::MOD_CONTROL) break;
			if (!shift && !ctrl && e.has_selection()) { self.move_caret(e.sel_end(), false); break; }
			self.move_caret(ctrl ? word_right(s, e.caret) : next_char_start(s, e.caret), shift);
		case gfx::KEY_HOME:
			if (plain & ~gfx::MOD_CONTROL) break;
			self.move_caret(0, shift);
		case gfx::KEY_END:
			if (plain & ~gfx::MOD_CONTROL) break;
			self.move_caret(s.len, shift);
		case gfx::KEY_BACKSPACE:
			if (shift || (plain & ~gfx::MOD_CONTROL)) break;
			if (e.has_selection()) { self.text_insert(h, text, "", DELETE); return true; }
			if (e.caret == 0) break;
			sz from = ctrl ? word_left(s, e.caret) : prev_char_start(s, e.caret);
			self.text_replace(h, text, from, e.caret, "", ctrl ? OTHER : DELETE);
			return true;
		case gfx::KEY_DELETE:
			if (shift && !ctrl && plain == 0)
			{
				return self.text_cut(h, text); // Shift+Delete
			}
			if (shift || (plain & ~gfx::MOD_CONTROL)) break;
			if (e.has_selection()) { self.text_insert(h, text, "", DELETE); return true; }
			if (e.caret >= s.len) break;
			sz to = ctrl ? word_right(s, e.caret) : next_char_start(s, e.caret);
			self.text_replace(h, text, e.caret, to, "", ctrl ? OTHER : DELETE);
			return true;
		case gfx::KEY_INSERT:
			if (ctrl && !shift && plain == gfx::MOD_CONTROL) { self.text_copy(text); break; }
			if (shift && plain == 0) return self.text_paste(h, text, false);
		case gfx::KEY_A:
			if (k.mods != gfx::MOD_CONTROL) break;
			e.anchor = 0;
			e.caret = s.len;
			e.primary_dirty = true;
		case gfx::KEY_C:
			if (k.mods == gfx::MOD_CONTROL) self.text_copy(text);
		case gfx::KEY_X:
			if (k.mods == gfx::MOD_CONTROL) return self.text_cut(h, text);
		case gfx::KEY_V:
			if (k.mods == gfx::MOD_CONTROL) return self.text_paste(h, text, false);
		case gfx::KEY_Z:
			if (k.mods == gfx::MOD_CONTROL) return self.text_undo(h, text, false);
			if (k.mods == gfx::MOD_CONTROL | gfx::MOD_SHIFT) return self.text_undo(h, text, true);
		case gfx::KEY_Y:
			if (k.mods == gfx::MOD_CONTROL) return self.text_undo(h, text, true);
		case gfx::KEY_ENTER:
		case gfx::KEY_KP_ENTER:
			if (submitted) *submitted = true;
			if (!keep_focus) self.focus = 0;
		case gfx::KEY_ESCAPE:
			self.focus = 0;
		default:
			break;
	}
	return false;
}

fn void Ui.text_copy(&self, DString* text)
{
	if (!self.edit.has_selection()) return;
	self.set_clipboard(false, text.str_view()[self.edit.sel_start():self.edit.sel_end() - self.edit.sel_start()]);
}

fn bool Ui.text_cut(&self, TextHistory* h, DString* text)
{
	if (!self.edit.has_selection()) return false;
	self.text_copy(text);
	self.text_insert(h, text, "", OTHER);
	return true;
}

<* Pastes the clipboard (or the primary selection) over the selection. *>
fn bool Ui.text_paste(&self, TextHistory* h, DString* text, bool primary)
{
	@pool()
	{
		String clip = single_line(self.get_clipboard(primary), tmem);
		if (clip.len == 0) return false;
		self.text_insert(h, text, clip, OTHER);
	};
	return true;
}

// ---------------------------------------------------------------------------------------------
// The widget

<*
 Single-line text field editing text. Returns true when the text changed.
 submitted is set when Enter is pressed; keep_focus keeps the field focused after Enter (search/filter fields).
 With nav the field is a keyboard navigation stop: Enter starts editing (D101); without it (a field that is
 always being edited, like the file browser's filter) it is skipped by navigation.
*>
fn bool Ui.text_input(&self, String label, DString* text, String placeholder = "", bool* submitted = null,
                      bool keep_focus = false, bool nav = true)
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(0, self.theme.widget_h);
	gfx::Rect inner = { r.x + 12, r.y, r.w - 24, r.h };
	float size = self.theme.text_size;
	bool over = self.mouse_over(r);
	bool changed = false;
	if (submitted) *submitted = false;
	if (self.focus == id && self.edit.id != id) self.start_edit(id, text);
	if (self.pending_focus == id)
	{
		self.pending_focus = 0;
		self.start_edit(id, text);
		self.keyboard_for = id;
		if (self.pending_select_all) self.edit.anchor = 0;
	}
	TextEdit* e = &self.edit;
	bool skip_keys = false;
	if (nav)
	{
		self.nav_item(id, r, display_text(label).len ? display_text(label) : placeholder);
		if (self.nav_activated(id) && self.focus != id)
		{
			self.start_edit(id, text);
			self.keyboard_for = id;
			skip_keys = true; // the Enter/Space that confirmed must not type or submit
		}
	}

	if (over && self.in.pressed)
	{
		self.focus_candidate = id;
		self.keyboard_for = id;
		bool was_focused = self.focus == id;
		if (!was_focused) self.start_edit(id, text);
		sz hit = self.font.index_at(text.str_view(), size, self.in.mx - inner.x + e.scroll_x);
		switch (self.in.clicks)
		{
			case 2:
				word_at(text.str_view(), hit, &e.anchor, &e.caret);
				e.primary_dirty = true;
			case 3:
				e.anchor = 0;
				e.caret = text.len();
				e.primary_dirty = true;
			default:
				bool extend = was_focused && (self.in.press_mods & gfx::MOD_SHIFT) != 0;
				e.caret = hit;
				if (!extend) e.anchor = hit;
				if (extend) e.primary_dirty = true;
		}
		e.drag_select = self.in.clicks <= 1;
		e.blink_start = self.time;
		self.active = id;
		if (try h = self.histories.get_ref(id)) h.last_kind = NONE;
	}
	if (over && self.in.middle_pressed)
	{
		// X11: middle-click pastes the primary selection at the mouse position.
		if (self.focus != id) self.start_edit(id, text);
		sz hit = self.font.index_at(text.str_view(), size, self.in.mx - inner.x + e.scroll_x);
		e.caret = e.anchor = hit;
		TextHistory* h = self.history(id, text.str_view());
		if (self.text_paste(h, text, true)) changed = true;
	}

	bool focused = self.focus == id;
	if (focused)
	{
		TextHistory* h = self.history(id, text.str_view());
		e.caret = math::min(e.caret, text.len());
		e.anchor = math::min(e.anchor, text.len());
		if (e.drag_select && self.active == id && self.in.down)
		{
			// Dragging past either end scrolls the text, faster the further out the mouse is.
			float mx = self.in.mx;
			if (mx < inner.x) e.scroll_x -= (inner.x - mx) * self.dt * 10;
			if (mx > inner.right()) e.scroll_x += (mx - inner.right()) * self.dt * 10;
			e.scroll_x = math::max(e.scroll_x, 0.0f);
			float x = math::clamp(mx, inner.x, inner.right()) - inner.x + e.scroll_x;
			sz hit = self.font.index_at(text.str_view(), size, x);
			if (hit != e.caret)
			{
				e.caret = hit;
				e.primary_dirty = true;
				e.blink_start = self.time;
			}
		}
		if (!self.in.down) e.drag_select = false;
		foreach (k : self.in.keys[:self.in.key_count])
		{
			if (self.focus != id || skip_keys) break; // Enter/Escape dropped the focus
			if (self.text_key(h, text, k, keep_focus, submitted, nav)) changed = true;
		}
		if (e.primary_dirty && !self.in.down)
		{
			e.primary_dirty = false;
			if (e.has_selection()) self.set_clipboard(true, text.str_view()[e.sel_start():e.sel_end() - e.sel_start()]);
		}
		focused = self.focus == id;
	}

	// Drawing
	String s = text.str_view();
	float hover = self.animate(id, over || focused ? 1 : 0);
	self.r.rounded_rect(r, self.theme.radius, self.theme.panel_hover.mix(self.theme.text, hover * 0.05f));
	self.r.rounded_rect(r, self.theme.radius, focused ? self.theme.accent : self.theme.border, focused ? 2 : 1);
	float scroll_x = 0;
	if (focused)
	{
		// Keep the caret inside the field; never leave empty space on the right after deleting.
		float caret_x = self.font.measure(s[:e.caret], size);
		float total = self.font.measure(s, size);
		if (caret_x - e.scroll_x < 0) e.scroll_x = caret_x;
		if (caret_x - e.scroll_x > inner.w - 2) e.scroll_x = caret_x - inner.w + 2;
		e.scroll_x = math::clamp(e.scroll_x, 0.0f, math::max(0.0f, total - inner.w + 2));
		scroll_x = e.scroll_x;
	}
	self.r.push_clip(inner);
	float line_h = self.font.ascender(size) - self.font.descender(size);
	float ty = r.y + (r.h - line_h) * 0.5f;
	if (s.len == 0)
	{
		self.text_in(self.font, placeholder.len > 0 ? placeholder : display_text(label), inner, size, self.theme.text_dim);
	}
	else
	{
		if (focused && e.has_selection())
		{
			float x0 = self.font.measure(s[:e.sel_start()], size) - scroll_x;
			float x1 = self.font.measure(s[:e.sel_end()], size) - scroll_x;
			self.r.rect({ inner.x + x0, ty, x1 - x0, line_h }, self.theme.accent.with_alpha(0.4f));
		}
		self.r.text(self.font, s, inner.x - scroll_x, ty, size, self.theme.text);
	}
	double blink = self.time - e.blink_start;
	if (focused && blink - math::floor(blink / 1.2) * 1.2 < 0.7)
	{
		float cx = inner.x + self.font.measure(s[:e.caret], size) - scroll_x;
		float ch = size * 1.2f;
		self.r.rect({ cx, r.y + (r.h - ch) / 2, 2, ch }, self.theme.accent);
	}
	self.r.pop_clip();
	if (nav && !focused) self.nav_ring(id, r, self.theme.radius);
	return changed;
}

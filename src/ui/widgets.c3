// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui;
import mtrain::gfx;
import std::math, std::collections::list;

<* Fills the whole view with the theme's background gradient. *>
fn void Ui.background(&self)
{
	self.r.rect_gradient({ 0, 0, self.r.view_w, self.r.view_h }, self.theme.bg_top, self.theme.bg_bottom);
}

<* Draws text vertically centred in r, aligned left (align 0), centre (0.5) or right (1). *>
fn void Ui.text_in(&self, Font* font, String s, gfx::Rect r, float size, Color c, float align = 0)
{
	float w = font.measure(s, size);
	float h = font.ascender(size) - font.descender(size);
	float x = r.x + (r.w - w) * align;
	float y = r.y + (r.h - h) * 0.5f;
	self.r.text(font, s, x, y, size, c);
}

fn void Ui.label(&self, String text, Color c = {}, float size = 0)
{
	if (c.a == 0) c = self.theme.text;
	if (size <= 0) size = self.theme.text_size;
	gfx::Rect r = self.next_rect(self.font.measure(text, size), self.font.line_height(size));
	self.r.text(self.font, text, r.x, r.y, size, c);
}

<*
 Text wrapped at spaces to the layout's width (a word longer than a line stays whole), lines `line_gap` apart
 (1 = the font's line height). Uses the regular font unless another is given.
*>
fn void Ui.paragraph(&self, String text, Color c = {}, float size = 0, Font* font = null, float line_gap = 1.1f)
{
	if (c.a == 0) c = self.theme.text;
	if (size <= 0) size = self.theme.text_size;
	if (!font) font = self.font;
	Layout* l = self.layout();
	float width = l.horizontal ? l.area.right() - l.x : l.area.w;
	// Where each line starts and ends.
	List{sz[2]} lines;
	lines.init(tmem);
	sz start = 0;
	sz fit = 0; // end of the last word that fits on the current line
	sz i = 0;
	while (i <= text.len)
	{
		if (i < text.len && text[i] != ' ')
		{
			i++;
			continue;
		}
		// A word ends at i.
		if (fit > start && font.measure(text[start:i - start], size) > width)
		{
			lines.push({ start, fit });
			start = fit;
			while (start < text.len && text[start] == ' ') start++;
		}
		fit = i;
		i++;
	}
	if (start < text.len) lines.push({ start, text.len });
	float lh = font.line_height(size) * line_gap;
	gfx::Rect r = self.next_rect(width, math::max((float)lines.len(), 1.0f) * lh);
	foreach (k, ln : lines) self.r.text(font, text[ln[0]:ln[1] - ln[0]], r.x, r.y + (float)k * lh, size, c);
}

fn void Ui.heading(&self, String text, float size = 30)
{
	gfx::Rect r = self.next_rect(self.font_bold.measure(text, size), self.font_bold.line_height(size));
	self.r.text(self.font_bold, text, r.x, r.y, size, self.theme.text);
}

<* A rounded panel; widgets inside are laid out vertically with padding. Close with end_panel(). *>
fn void Ui.begin_panel(&self, gfx::Rect r, String title = "")
{
	self.r.rounded_rect(r, self.theme.radius + 4, self.theme.panel);
	self.r.rounded_rect(r, self.theme.radius + 4, self.theme.border, 1);
	gfx::Rect inner = r.shrink(self.theme.padding);
	self.push_layout(inner);
	if (title.len > 0)
	{
		self.heading(title, 24);
		self.space(4);
	}
}

fn void Ui.end_panel(&self)
{
	Layout l = self.pop_layout();
	if (l.content_bottom > l.area.bottom() + 0.5f) self.overflows++; // content reaches into the padding or beyond
}

<* Width an auto-sized button gets for this label. *>
fn float Ui.button_width(&self, String label)
{
	return self.font_semibold.measure(display_text(label), self.theme.text_size) + 2 * self.theme.padding + 8;
}

<* osu!-style pill button. Returns true when clicked; a disabled button is dimmed and never clicks. *>
fn bool Ui.button(&self, String label, float w = 0, bool primary = false, bool disabled = false)
{
	ulong id = self.id(label);
	String text = display_text(label);
	float size = self.theme.text_size;
	if (w <= 0 && self.layout().horizontal) w = self.button_width(label);
	gfx::Rect r = self.next_rect(w, self.theme.widget_h);
	bool clicked = !disabled && self.clickable(id, r, text);
	bool over = !disabled && self.mouse_over(r);
	float hover = self.animate(id, over ? 1 : 0);
	bool held = self.active == id && over;
	Color base = primary ? self.theme.accent : self.theme.panel_hover;
	// D187: the shades follow the theme (a primary button lightens its accent towards the text colour).
	Color hi = primary ? self.theme.accent.mix(self.theme.text, 0.25f) : self.theme.accent.mix(self.theme.panel_hover, 0.55f);
	Color bg = base.mix(hi, hover);
	if (held) bg = bg.mix(self.theme.text, 0.15f);
	if (disabled) bg = self.theme.panel_hover.with_alpha(0.5f);
	float lift = hover * 2;
	gfx::Rect br = { r.x, r.y - lift, r.w, r.h };
	if (hover > 0.01f) self.r.rounded_rect(br.shrink(-3 * hover), r.h * 0.5f + 3, self.theme.accent.with_alpha(0.25f * hover));
	self.r.rounded_rect(br, r.h * 0.5f, bg);
	self.text_in(self.font_semibold, text, br, size, disabled ? self.theme.text_dim : self.theme.text, 0.5f);
	if (!disabled) self.nav_ring(id, br, r.h * 0.5f);
	return clicked;
}

<* A label with an animated on/off switch on the right. Returns true when toggled. *>
fn bool Ui.toggle(&self, String label, bool* value, float w = 0)
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(w, self.theme.widget_h);
	bool clicked = self.clickable(id, r, display_text(label));
	if (clicked) *value = !*value;
	float on = self.animate(id, *value ? 1 : 0);
	bool over = self.mouse_over(r);
	if (over) self.r.rounded_rect(r, self.theme.radius, self.theme.panel_hover.with_alpha(0.5f));
	self.text_in(self.font, display_text(label), { r.x + 8, r.y, r.w, r.h }, self.theme.text_size, self.theme.text);
	float sw = 52;
	float sh = 28;
	gfx::Rect track = { r.right() - sw - 8, r.y + (r.h - sh) / 2, sw, sh };
	self.r.rounded_rect(track, sh / 2, self.theme.panel_hover.mix(self.theme.accent, on));
	float knob_x = track.x + sh / 2 + (sw - sh) * on;
	self.r.circle(knob_x, track.y + sh / 2, sh / 2 - 4, self.theme.text);
	self.nav_ring(id, r, self.theme.radius);
	return clicked;
}

<*
 Horizontal slider; Shift drags 10x slower (D95); with the keyboard focus, left/right change it by step
 (0 = 1 % of the range). fmt formats the value shown on the right (e.g. "%.0f%%"). Returns true while changed.
*>
fn bool Ui.slider(&self, String label, float* value, float min, float max, String fmt = "%.2f", float step = 0,
                  String value_text = "")
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(0, self.theme.widget_h);
	float label_w = display_text(label).len ? math::min(r.w * 0.35f, 220.0f) : 0; // no label: all track
	// One value column width for all sliders so their tracks line up ("160 (auto)", "Unlimited" fit).
	float value_w = math::max(100.0f, value_text.len ? self.font.measure(value_text, self.theme.text_size) + 8 : 0);
	gfx::Rect track = { r.x + label_w, r.y + r.h / 2 - 3, r.w - label_w - value_w - 16, 6 };
	gfx::Rect hit = { track.x - 10, r.y, track.w + 20, r.h };
	bool over = self.mouse_over(hit);
	bool changed = false;
	self.nav_item(id, r, display_text(label));
	if (step <= 0) step = (max - min) / 100;
	float lo = math::min(min, max);
	float hi = math::max(min, max);
	int key_dir = self.nav_take(id, LEFT) ? -1 : (self.nav_take(id, RIGHT) ? 1 : 0);
	if (key_dir != 0)
	{
		// The next value on the step grid in that direction, so presses land on round values.
		float k = (*value - min) / step;
		float g = key_dir > 0 ? math::floor(k + 1e-3f) + 1 : math::ceil(k - 1e-3f) - 1;
		float v = math::clamp(min + g * step, lo, hi);
		if (v != *value)
		{
			*value = v;
			changed = true;
		}
	}
	if (over && self.in.pressed && track.w > 0)
	{
		self.active = id;
		self.drag_last_x = self.in.mx;
		// D95: a Shift+click keeps the value and starts a fine drag; a plain click jumps to the mouse.
		self.drag_value = self.fine_drag() ? *value : min + (self.in.mx - track.x) / track.w * (max - min);
		// Touch: nothing changes until the finger moves sideways (or lets go: a tap), so a finger that lands on a
		// slider to scroll the list doesn't set it (the list takes vertical drags, touch_scroll).
		if (self.touch)
		{
			self.slider_pending = true;
			self.slider_press_x = self.in.mx;
			self.slider_press_y = self.in.my;
		}
	}
	if (self.active == id && self.slider_pending)
	{
		float sx = math::abs(self.in.mx - self.slider_press_x);
		float sy = math::abs(self.in.my - self.slider_press_y);
		if (!self.in.down || (sx > TOUCH_SLOP && sx > sy))
		{
			self.slider_pending = false;
			self.drag_last_x = self.in.mx;
			self.drag_value = min + (self.in.mx - track.x) / track.w * (max - min);
			float v = math::clamp(self.drag_value, lo, hi);
			if (v != *value)
			{
				*value = v;
				changed = true;
			}
		}
	}
	if (self.active == id && self.in.down && track.w > 0 && !self.slider_pending)
	{
		// Drags are relative so Shift can be pressed or released mid-drag without a jump. The unclamped
		// drag_value lets the knob stay under the mouse after dragging past an end and coming back.
		float dx = self.in.mx - self.drag_last_x;
		self.drag_last_x = self.in.mx;
		self.drag_value += dx / track.w * (max - min) * (self.fine_drag() ? FINE_DRAG : 1);
		float v = math::clamp(self.drag_value, lo, hi);
		if (v != *value)
		{
			*value = v;
			changed = true;
		}
	}
	float t = max > min ? math::clamp((*value - min) / (max - min), 0.0f, 1.0f) : 0;
	float hover = self.animate(id, over || self.active == id ? 1 : 0);
	self.text_in(self.font, display_text(label), { r.x + 8, r.y, label_w, r.h }, self.theme.text_size, self.theme.text);
	self.r.rounded_rect(track, 3, self.theme.panel_hover);
	self.r.rounded_rect({ track.x, track.y, track.w * t, track.h }, 3, self.theme.accent);
	self.r.circle(track.x + track.w * t, track.y + 3, 9 + 2 * hover, self.theme.text);
	@pool()
	{
		String shown = value_text.len ? value_text : string::tformat(fmt, *value);
		self.text_in(self.font, shown, { r.right() - value_w, r.y, value_w, r.h }, self.theme.text_size, self.theme.text_dim, 1);
	};
	self.nav_ring(id, r, self.theme.radius);
	return changed;
}

<* A full-width list row. Returns true when clicked. *>
fn bool Ui.selectable(&self, String label, bool selected, float h = 0)
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(0, h > 0 ? h : self.theme.widget_h);
	bool clicked = self.clickable(id, r, display_text(label));
	float hover = self.animate(id, self.mouse_over(r) ? 1 : 0);
	Color bg = self.theme.panel.mix(self.theme.panel_hover, hover);
	if (selected) bg = self.theme.accent.with_alpha(0.35f).mix(self.theme.accent.with_alpha(0.5f), hover);
	self.r.rounded_rect(r, self.theme.radius, bg);
	if (selected) self.r.rounded_rect({ r.x, r.y + 6, 4, r.h - 12 }, 2, self.theme.accent);
	self.text_in(self.font, display_text(label), { r.x + 16, r.y, r.w - 16, r.h }, self.theme.text_size, self.theme.text);
	self.nav_ring(id, r, self.theme.radius);
	return clicked;
}

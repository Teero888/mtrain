// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::ui;
import mtrain::gfx, glfw;
import std::math;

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

fn void Ui.end_panel(&self) => (void)self.pop_layout();

<* osu!-style pill button. Returns true when clicked. *>
fn bool Ui.button(&self, String label, float w = 0, bool primary = false)
{
	ulong id = self.id(label);
	String text = display_text(label);
	float size = self.theme.text_size;
	if (w <= 0 && self.layout().horizontal) w = self.font_semibold.measure(text, size) + 2 * self.theme.padding + 8;
	gfx::Rect r = self.next_rect(w, self.theme.widget_h);
	bool clicked = self.clickable(id, r);
	bool over = self.mouse_over(r);
	float hover = self.animate(id, over ? 1 : 0);
	bool held = self.active == id && over;
	Color base = primary ? self.theme.accent : self.theme.panel_hover;
	Color hi = primary ? gfx::rgba(255, 140, 195) : self.theme.accent.mix(self.theme.panel_hover, 0.55f);
	Color bg = base.mix(hi, hover);
	if (held) bg = bg.mix(gfx::rgba(255, 255, 255), 0.15f);
	float lift = hover * 2;
	gfx::Rect br = { r.x, r.y - lift, r.w, r.h };
	if (hover > 0.01f) self.r.rounded_rect(br.shrink(-3 * hover), r.h * 0.5f + 3, self.theme.accent.with_alpha(0.25f * hover));
	self.r.rounded_rect(br, r.h * 0.5f, bg);
	self.text_in(self.font_semibold, text, br, size, self.theme.text, 0.5f);
	return clicked;
}

<* A label with an animated on/off switch on the right. Returns true when toggled. *>
fn bool Ui.toggle(&self, String label, bool* value)
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(0, self.theme.widget_h);
	bool clicked = self.clickable(id, r);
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
	return clicked;
}

<* Horizontal slider. fmt formats the value shown on the right (e.g. "%.0f%%"). Returns true while changed. *>
fn bool Ui.slider(&self, String label, float* value, float min, float max, String fmt = "%.2f")
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(0, self.theme.widget_h);
	float label_w = math::min(r.w * 0.35f, 220.0f);
	float value_w = 80;
	gfx::Rect track = { r.x + label_w, r.y + r.h / 2 - 3, r.w - label_w - value_w - 16, 6 };
	gfx::Rect hit = { track.x - 10, r.y, track.w + 20, r.h };
	bool over = self.mouse_over(hit);
	if (over && self.in.pressed) self.active = id;
	bool changed = false;
	if (self.active == id && self.in.down && track.w > 0)
	{
		float t = math::clamp((self.in.mx - track.x) / track.w, 0.0f, 1.0f);
		float v = min + t * (max - min);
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
		self.text_in(self.font, string::tformat(fmt, *value), { r.right() - value_w, r.y, value_w, r.h },
		             self.theme.text_size, self.theme.text_dim, 1);
	};
	return changed;
}

<* A full-width list row. Returns true when clicked. *>
fn bool Ui.selectable(&self, String label, bool selected, float h = 0)
{
	ulong id = self.id(label);
	gfx::Rect r = self.next_rect(0, h > 0 ? h : self.theme.widget_h);
	bool clicked = self.clickable(id, r);
	float hover = self.animate(id, self.mouse_over(r) ? 1 : 0);
	Color bg = self.theme.panel.mix(self.theme.panel_hover, hover);
	if (selected) bg = self.theme.accent.with_alpha(0.35f).mix(self.theme.accent.with_alpha(0.5f), hover);
	self.r.rounded_rect(r, self.theme.radius, bg);
	if (selected) self.r.rounded_rect({ r.x, r.y + 6, 4, r.h - 12 }, 2, self.theme.accent);
	self.text_in(self.font, display_text(label), { r.x + 16, r.y, r.w - 16, r.h }, self.theme.text_size, self.theme.text);
	return clicked;
}

<* A vertical scroll area. Everything until end_scroll() is clipped to r and scrolled by the mouse wheel. *>
fn void Ui.begin_scroll(&self, String label, gfx::Rect r)
{
	ulong id = self.id(label);
	float offset = self.scroll.get(id) ?? 0;
	if (self.mouse_over(r) && self.in.scroll != 0) offset -= self.in.scroll * 60;
	offset = math::max(offset, 0.0f);
	self.scroll[id] = offset;
	self.r.push_clip(r);
	self.push_layout({ r.x, r.y - offset, r.w - 10, 1e9 });
	Layout* l = self.layout();
	l.scroll_id = id;
	l.area.h = r.h; // remembered for clamping in end_scroll
	l.content_bottom = r.y - offset;
}

fn void Ui.end_scroll(&self, gfx::Rect r)
{
	Layout l = self.pop_layout();
	self.r.pop_clip();
	float content_h = l.content_bottom - l.area.y;
	float max_offset = math::max(0.0f, content_h - r.h);
	float offset = math::min(self.scroll.get(l.scroll_id) ?? 0, max_offset);
	self.scroll[l.scroll_id] = offset;
	if (max_offset > 0)
	{
		float bar_h = math::max(30.0f, r.h * r.h / content_h);
		float bar_y = r.y + (r.h - bar_h) * (offset / max_offset);
		self.r.rounded_rect({ r.right() - 6, bar_y, 4, bar_h }, 2, self.theme.text_dim.with_alpha(0.6f));
	}
	// The parent continues below the scroll area.
	Layout* p = self.layout();
	p.y = math::max(p.y, r.bottom() + self.theme.spacing);
	p.content_bottom = math::max(p.content_bottom, r.bottom());
}

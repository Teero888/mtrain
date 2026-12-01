// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* D188: the HSV colour picker (a saturation/brightness square, a hue strip, an opacity strip). *>
module mtrain::ui;
import mtrain::gfx;
import std::math;

const float PICKER_GAP = 12;
const float PICKER_HUE_W = 28;
const float PICKER_ALPHA_H = 24;

<* Size the picker takes for a square of `size`. *>
fn float picker_width(float size) => size + PICKER_GAP + PICKER_HUE_W;
fn float picker_height(float size) => size + PICKER_GAP + PICKER_ALPHA_H;

<* A checkerboard behind something translucent; with a radius, its corners are rounded like the shape on top. *>
fn void Ui.checkerboard(&self, gfx::Rect r, float cell = 6, float radius = 0)
{
	Color light = self.theme.text.mix(self.theme.panel.with_alpha(1), 0.35f);
	Color dark = self.theme.text.mix(self.theme.panel.with_alpha(1), 0.7f);
	if (radius > 0)
	{
		self.r.rounded_rect(r, radius, light);
	}
	else
	{
		self.r.rect(r, light);
	}
	int cols = (int)math::ceil(r.w / cell);
	int rows = (int)math::ceil(r.h / cell);
	for (int y = 0; y < rows; y++)
	{
		for (int x = (y & 1); x < cols; x += 2)
		{
			float x0 = r.x + (float)x * cell;
			float y0 = r.y + (float)y * cell;
			gfx::Rect c = { x0, y0, math::min(cell, r.right() - x0), math::min(cell, r.bottom() - y0) };
			if (radius > 0)
			{
				self.r.rounded_rect_part(r, radius, c, dark);
			}
			else
			{
				self.r.rect(c, dark);
			}
		}
	}
}

<* A ring the picker's markers use: light with a dark edge, readable on any colour. *>
fn void Ui.picker_ring(&self, float x, float y, float radius)
{
	self.r.circle(x, y, radius + 1, gfx::rgba(0, 0, 0, 160), 1.5f);
	self.r.circle(x, y, radius, gfx::rgba(255, 255, 255), 2);
}

<*
 The picker at the layout cursor: h in degrees, s, v and a in 0..1. Drags in the square set saturation (across) and
 brightness (up); the strip on its right sets the hue, the one below the opacity. Returns true while changed.
*>
fn bool Ui.color_picker(&self, String label, float* h, float* s, float* v, float* a, float size)
{
	ulong id_sv = self.id(string::tformat("%s##sv", label));
	ulong id_hue = self.id(string::tformat("%s##hue", label));
	ulong id_alpha = self.id(string::tformat("%s##alpha", label));
	gfx::Rect all = self.next_rect(picker_width(size), picker_height(size));
	gfx::Rect sq = { all.x, all.y, size, size };
	gfx::Rect hue = { sq.right() + PICKER_GAP, all.y, PICKER_HUE_W, size };
	gfx::Rect alpha = { all.x, sq.bottom() + PICKER_GAP, all.w, PICKER_ALPHA_H };
	if (self.in.pressed)
	{
		if (self.mouse_over(sq)) self.active = id_sv;
		if (self.mouse_over(hue)) self.active = id_hue;
		if (self.mouse_over(alpha)) self.active = id_alpha;
	}
	bool changed = false;
	if (self.in.down)
	{
		float mx = self.in.mx;
		float my = self.in.my;
		if (self.active == id_sv)
		{
			*s = math::clamp((mx - sq.x) / sq.w, 0.0f, 1.0f);
			*v = 1 - math::clamp((my - sq.y) / sq.h, 0.0f, 1.0f);
			changed = true;
		}
		if (self.active == id_hue)
		{
			*h = math::clamp((my - hue.y) / hue.h, 0.0f, 1.0f) * 360;
			changed = true;
		}
		if (self.active == id_alpha)
		{
			*a = math::clamp((mx - alpha.x) / alpha.w, 0.0f, 1.0f);
			changed = true;
		}
	}
	// The square: white to the pure hue across, then darkened to black downwards.
	self.r.rect_gradient_h(sq, gfx::rgba(255, 255, 255), gfx::hsv(*h, 1, 1));
	self.r.rect_gradient(sq, gfx::rgba(0, 0, 0, 0), gfx::rgba(0, 0, 0, 255));
	self.r.rounded_rect(sq, 2, self.theme.border, 1);
	self.picker_ring(sq.x + *s * sq.w, sq.y + (1 - *v) * sq.h, 7);
	// The hue strip in six bands.
	for (int k = 0; k < 6; k++)
	{
		float y0 = hue.y + hue.h * (float)k / 6;
		self.r.rect_gradient({ hue.x, y0, hue.w, hue.h / 6 }, gfx::hsv((float)k * 60, 1, 1), gfx::hsv((float)(k + 1) * 60, 1, 1));
	}
	float hy = hue.y + *h / 360 * hue.h;
	self.r.rect({ hue.x - 3, hy - 3, hue.w + 6, 6 }, gfx::rgba(0, 0, 0, 160));
	self.r.rect({ hue.x - 2, hy - 2, hue.w + 4, 4 }, gfx::rgba(255, 255, 255));
	// Opacity over a checkerboard.
	Color c = gfx::hsv(*h, *s, *v);
	self.checkerboard(alpha);
	self.r.rect_gradient_h(alpha, c.with_alpha(0), c.with_alpha(1));
	self.r.rounded_rect(alpha, 2, self.theme.border, 1);
	float ax = alpha.x + *a * alpha.w;
	self.r.rect({ ax - 3, alpha.y - 3, 6, alpha.h + 6 }, gfx::rgba(0, 0, 0, 160));
	self.r.rect({ ax - 2, alpha.y - 2, 4, alpha.h + 4 }, gfx::rgba(255, 255, 255));
	return changed;
}

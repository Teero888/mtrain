// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx;
import std::math;

<* An axis-aligned rectangle in logical units (top-left origin, y grows downwards). *>
struct Rect
{
	float x, y, w, h;
}

fn Rect rect(float x, float y, float w, float h) => { x, y, w, h };
fn float Rect.right(self) => self.x + self.w;
fn float Rect.bottom(self) => self.y + self.h;
fn bool Rect.contains(self, float px, float py) => px >= self.x && py >= self.y && px < self.x + self.w && py < self.y + self.h;
fn Rect Rect.shrink(self, float d) => { self.x + d, self.y + d, self.w - 2 * d, self.h - 2 * d };
fn Rect Rect.intersect(self, Rect o)
{
	float x0 = math::max(self.x, o.x);
	float y0 = math::max(self.y, o.y);
	float x1 = math::min(self.right(), o.right());
	float y1 = math::min(self.bottom(), o.bottom());
	return { x0, y0, math::max(0.0f, x1 - x0), math::max(0.0f, y1 - y0) };
}

<* 8-bit RGBA colour. *>
struct Color
{
	char r, g, b, a;
}

fn Color rgba(int r, int g, int b, int a = 255) => { (char)r, (char)g, (char)b, (char)a };

<* Parse "#rrggbb" or "#rrggbbaa" (the leading # is optional). *>
fn Color? parse_hex(String s)
{
	if (s.len > 0 && s[0] == '#') s = s[1..];
	if (s.len != 6 && s.len != 8) return INVALID_COLOR~;
	char[4] v = { 0, 0, 0, 255 };
	for (sz i = 0; i < s.len / 2; i++)
	{
		int hi = hex_digit(s[i * 2])!;
		int lo = hex_digit(s[i * 2 + 1])!;
		v[i] = (char)(hi * 16 + lo);
	}
	return { v[0], v[1], v[2], v[3] };
}

fn String Color.to_hex(self, Allocator allocator)
{
	return string::format(allocator, "#%02x%02x%02x%02x", self.r, self.g, self.b, self.a);
}

faultdef INVALID_COLOR;

fn int? hex_digit(char c) @private
{
	switch
	{
		case c >= '0' && c <= '9': return c - '0';
		case c >= 'a' && c <= 'f': return c - 'a' + 10;
		case c >= 'A' && c <= 'F': return c - 'A' + 10;
	}
	return INVALID_COLOR~;
}

fn Color Color.with_alpha(self, float a) => { self.r, self.g, self.b, (char)math::clamp(a * 255.0f, 0.0f, 255.0f) };

fn Color Color.mix(self, Color o, float t)
{
	t = math::clamp(t, 0.0f, 1.0f);
	return {
		(char)((float)self.r + ((float)o.r - (float)self.r) * t),
		(char)((float)self.g + ((float)o.g - (float)self.g) * t),
		(char)((float)self.b + ((float)o.b - (float)self.b) * t),
		(char)((float)self.a + ((float)o.a - (float)self.a) * t),
	};
}

fn uint Color.pack(self) => (uint)self.r | (uint)self.g << 8 | (uint)self.b << 16 | (uint)self.a << 24;

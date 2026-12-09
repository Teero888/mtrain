// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx;
import opengl, std::io, std::math;

faultdef SHADER_COMPILE_FAILED, SHADER_LINK_FAILED;

<* Shape kinds understood by the fragment shader. *>
enum ShapeKind : char
{
	SOLID,        // flat colour (per-vertex colours interpolate -> gradients)
	ROUNDED_RECT, // signed-distance rounded box, optional outline (shape.w = thickness)
	SDF_GLYPH,    // single-channel distance field from the bound texture (red channel)
	TEXTURE,      // RGBA texture modulated by the vertex colour
}

struct Vertex
{
	float x, y;   // position (logical units)
	float u, v;   // texture coordinate, or local coordinate relative to the shape centre
	uint color;   // packed RGBA8
	float[4] shape; // ROUNDED_RECT: half width, half height, radius, outline thickness (0 = filled)
	float kind;   // ShapeKind
}

const int MAX_QUADS = 16384;
// Attribute offsets below are hard-coded (no offsetof in C3); keep them in sync with Vertex.
$assert(Vertex::size == 40);
const int MAX_VERTS = MAX_QUADS * 4;
const int MAX_CLIP_DEPTH = 32;

// OpenGL 3.3 core on desktop (D05), OpenGL ES 3.0 on Android (gfx::gles): the same shaders under another header.
const String GLSL_CORE = "#version 330 core\n";
const String GLSL_ES = "#version 300 es\nprecision highp float;\nprecision highp int;\n";

const String VERTEX_SHADER = `layout(location = 0) in vec2 a_pos;
layout(location = 1) in vec2 a_uv;
layout(location = 2) in vec4 a_color;
layout(location = 3) in vec4 a_shape;
layout(location = 4) in float a_kind;
uniform vec2 u_viewport;
out vec2 v_uv;
out vec4 v_color;
out vec4 v_shape;
flat out int v_kind;
void main()
{
	gl_Position = vec4(a_pos.x / u_viewport.x * 2.0 - 1.0, 1.0 - a_pos.y / u_viewport.y * 2.0, 0.0, 1.0);
	v_uv = a_uv;
	v_color = a_color;
	v_shape = a_shape;
	v_kind = int(a_kind + 0.5);
}
`;

const String FRAGMENT_SHADER = `in vec2 v_uv;
in vec4 v_color;
in vec4 v_shape;
flat in int v_kind;
uniform sampler2D u_tex;
out vec4 o_color;
float sd_round_box(vec2 p, vec2 b, float r)
{
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void main()
{
	if (v_kind == 0)
	{
		o_color = v_color;
	}
	else if (v_kind == 1)
	{
		float d = sd_round_box(v_uv, v_shape.xy, v_shape.z);
		// fwidth(d) is about zero across the middle of a thin shape (d is symmetric there, so both rows of a 2x2
		// pixel block get the same value): a line under a pixel thick lost its anti-aliasing and vanished. The local
		// coordinates are linear, so their derivative is the pixel size everywhere.
		float aa = max(max(fwidth(d), min(fwidth(v_uv.x), fwidth(v_uv.y))), 1e-4) * 0.75;
		float a = 1.0 - smoothstep(-aa, aa, d);
		if (v_shape.w > 0.0) a *= smoothstep(-aa, aa, d + v_shape.w);
		o_color = vec4(v_color.rgb, v_color.a * a);
	}
	else if (v_kind == 2)
	{
		float dist = texture(u_tex, v_uv).r;
		float w = max(fwidth(dist), 1e-4) * 0.75;
		float a = smoothstep(0.5 - w, 0.5 + w, dist);
		o_color = vec4(v_color.rgb, v_color.a * a);
	}
	else
	{
		o_color = texture(u_tex, v_uv) * v_color;
	}
}
`;

<* When set (unit tests), no OpenGL calls are made; geometry is still generated and counted. *>
bool headless = false;

struct Renderer
{
	uint vao, vbo, ibo, program, white_tex;
	int u_viewport, u_tex;
	Vertex* verts;
	int vcount;
	uint cur_tex;
	float scale;          // framebuffer pixels per logical unit (D61)
	int fb_w, fb_h;       // the area drawn into, in pixels
	int origin_x, origin_y; // where that area sits in the framebuffer (OpenGL: from the bottom left)
	int full_w, full_h;   // the whole framebuffer (0: the same as the area)
	float view_w, view_h; // viewport in logical units
	Rect[MAX_CLIP_DEPTH] clip_stack;
	int clip_depth;
	long draw_calls;      // per frame
	long quads;           // per frame
	bool clip_dirty;      // the clip stack changed since the scissor was last set
	int[4] scissor;       // the scissor box set in OpenGL (x, y, w, h; w < 0: none)
	bool count_area;      // fill per frame in `area` (profiling: --frame-report)
	double[4] area;       // per ShapeKind, the framebuffer pixels its quads cover this frame (before clipping)
}

fn uint? compile_shader(uint type, String src) @private
{
	uint s = gl::createShader(type);
	ZString zs = src.zstr_tcopy();
	gl::shaderSource(s, 1, (char**)&zs, null);
	gl::compileShader(s);
	int ok;
	gl::getShaderiv(s, GL_COMPILE_STATUS, &ok);
	if (!ok)
	{
		char[1024] log;
		int len;
		gl::getShaderInfoLog(s, log.len, &len, &log);
		io::eprintfn("shader compile error: %s", (String)log[:len]);
		return SHADER_COMPILE_FAILED~;
	}
	return s;
}

fn uint? link_program(String vs_src, String fs_src)
{
	uint vs = compile_shader(GL_VERTEX_SHADER, vs_src)!;
	uint fs = compile_shader(GL_FRAGMENT_SHADER, fs_src)!;
	uint p = gl::createProgram();
	gl::attachShader(p, vs);
	gl::attachShader(p, fs);
	gl::linkProgram(p);
	gl::deleteShader(vs);
	gl::deleteShader(fs);
	int ok;
	gl::getProgramiv(p, GL_LINK_STATUS, &ok);
	if (!ok)
	{
		char[1024] log;
		int len;
		gl::getProgramInfoLog(p, log.len, &len, &log);
		io::eprintfn("shader link error: %s", (String)log[:len]);
		return SHADER_LINK_FAILED~;
	}
	return p;
}

fn void? Renderer.init(&self)
{
	*self = {};
	self.scale = 1;
	self.verts = mem::new_array(Vertex, MAX_VERTS);
	if (headless) return;
	String header = gles ? GLSL_ES : GLSL_CORE;
	self.program = link_program(string::tformat("%s%s", header, VERTEX_SHADER), string::tformat("%s%s", header, FRAGMENT_SHADER))!;
	self.u_viewport = gl::getUniformLocation(self.program, "u_viewport");
	self.u_tex = gl::getUniformLocation(self.program, "u_tex");

	gl::genVertexArrays(1, &self.vao);
	gl::bindVertexArray(self.vao);
	gl::genBuffers(1, &self.vbo);
	gl::bindBuffer(GL_ARRAY_BUFFER, self.vbo);
	gl::bufferData(GL_ARRAY_BUFFER, Vertex::size * MAX_VERTS, null, GL_STREAM_DRAW);

	// Static index buffer: every 4 vertices form a quad (0,1,2, 2,3,0).
	uint[] idx = mem::new_array(uint, MAX_QUADS * 6);
	defer free(idx);
	for (uint q = 0; q < MAX_QUADS; q++)
	{
		uint b = q * 4;
		idx[q * 6 + 0] = b;
		idx[q * 6 + 1] = b + 1;
		idx[q * 6 + 2] = b + 2;
		idx[q * 6 + 3] = b + 2;
		idx[q * 6 + 4] = b + 3;
		idx[q * 6 + 5] = b;
	}
	gl::genBuffers(1, &self.ibo);
	gl::bindBuffer(GL_ELEMENT_ARRAY_BUFFER, self.ibo);
	gl::bufferData(GL_ELEMENT_ARRAY_BUFFER, uint::size * idx.len, idx.ptr, GL_STATIC_DRAW);

	int stride = Vertex::size;
	gl::enableVertexAttribArray(0);
	gl::vertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, stride, (void*)(sz)0);
	gl::enableVertexAttribArray(1);
	gl::vertexAttribPointer(1, 2, GL_FLOAT, GL_FALSE, stride, (void*)(sz)8);
	gl::enableVertexAttribArray(2);
	gl::vertexAttribPointer(2, 4, GL_UNSIGNED_BYTE, GL_TRUE, stride, (void*)(sz)16);
	gl::enableVertexAttribArray(3);
	gl::vertexAttribPointer(3, 4, GL_FLOAT, GL_FALSE, stride, (void*)(sz)20);
	gl::enableVertexAttribArray(4);
	gl::vertexAttribPointer(4, 1, GL_FLOAT, GL_FALSE, stride, (void*)(sz)36);
	gl::bindVertexArray(0);

	char[4] white = { 255, 255, 255, 255 };
	self.white_tex = create_texture(1, 1, TextureFormat.RGBA, &white);
}

fn void Renderer.destroy(&self)
{
	if (headless)
	{
		free(self.verts);
		return;
	}
	gl::deleteBuffers(1, &self.vbo);
	gl::deleteBuffers(1, &self.ibo);
	gl::deleteVertexArrays(1, &self.vao);
	gl::deleteProgram(self.program);
	gl::deleteTextures(1, &self.white_tex);
	free(self.verts);
}

enum TextureFormat : char
{
	RGBA,
	R8,
}

<* Creates a texture with linear filtering and edge clamping. pixels may be null. *>
fn uint create_texture(int w, int h, TextureFormat format, void* pixels)
{
	if (headless) return 1;
	uint tex;
	gl::genTextures(1, &tex);
	gl::bindTexture(GL_TEXTURE_2D, tex);
	gl::pixelStorei(GL_UNPACK_ALIGNMENT, 1);
	switch (format)
	{
		case RGBA: gl::texImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
		case R8: gl::texImage2D(GL_TEXTURE_2D, 0, GL_R8, w, h, 0, GL_RED, GL_UNSIGNED_BYTE, pixels);
	}
	gl::texParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
	gl::texParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
	gl::texParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
	gl::texParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
	return tex;
}

fn void update_texture_r8(uint tex, int x, int y, int w, int h, void* pixels)
{
	if (headless) return;
	gl::bindTexture(GL_TEXTURE_2D, tex);
	gl::pixelStorei(GL_UNPACK_ALIGNMENT, 1);
	gl::texSubImage2D(GL_TEXTURE_2D, 0, x, y, w, h, GL_RED, GL_UNSIGNED_BYTE, pixels);
}

fn void delete_texture(uint tex)
{
	if (!headless) gl::deleteTextures(1, &tex);
}

<* Draws into part of the framebuffer from now on: x, y_top from its top left, in pixels (Android: the safe area,
   clear of the camera cutout). The default is all of it. *>
fn void Renderer.set_area(&self, int full_w, int full_h, int x, int y_top, int w, int h)
{
	self.full_w = full_w;
	self.full_h = full_h;
	self.origin_x = x;
	self.origin_y = full_h - (y_top + h);
}

<* Starts a frame: sets the viewport, clears it and resets per-frame stats. *>
fn void Renderer.begin_frame(&self, int fb_w, int fb_h, float scale, Color clear)
{
	self.fb_w = fb_w;
	self.fb_h = fb_h;
	self.scale = scale > 0 ? scale : 1;
	self.view_w = fb_w / self.scale;
	self.view_h = fb_h / self.scale;
	self.vcount = 0;
	self.clip_depth = 0;
	self.clip_dirty = false;
	self.scissor = { 0, 0, -1, 0 };
	self.draw_calls = 0;
	self.quads = 0;
	self.area = {};
	self.cur_tex = self.white_tex;
	if (headless) return;
	gl::disable(GL_SCISSOR_TEST);
	gl::clearColor(clear.r / 255.0f, clear.g / 255.0f, clear.b / 255.0f, clear.a / 255.0f);
	gl::clear(GL_COLOR_BUFFER_BIT); // the whole framebuffer, also outside the area (a phone's cutout)
	gl::viewport(self.origin_x, self.origin_y, fb_w, fb_h);
	gl::enable(GL_BLEND);
	gl::blendFuncSeparate(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA, GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
}

fn void Renderer.end_frame(&self) => self.flush();

fn void Renderer.flush(&self)
{
	if (self.vcount == 0) return;
	if (self.count_area)
	{
		// Quads are parallelograms here (rectangles, rotated segments): twice a corner triangle.
		for (int i = 0; i + 3 < self.vcount; i += 4)
		{
			Vertex* q = &self.verts[i];
			float a = math::abs((q[1].x - q[0].x) * (q[3].y - q[0].y) - (q[1].y - q[0].y) * (q[3].x - q[0].x));
			self.area[(int)(q[0].kind + 0.5f)] += (double)(a * self.scale * self.scale);
		}
	}
	if (headless)
	{
		self.draw_calls++;
		self.vcount = 0;
		return;
	}
	gl::useProgram(self.program);
	gl::uniform2f(self.u_viewport, self.view_w, self.view_h);
	gl::uniform1i(self.u_tex, 0);
	gl::activeTexture(GL_TEXTURE0);
	gl::bindTexture(GL_TEXTURE_2D, self.cur_tex);
	gl::bindVertexArray(self.vao);
	gl::bindBuffer(GL_ARRAY_BUFFER, self.vbo);
	// A new store each flush, just as big as needed: rewriting the one the GPU still draws from made mobile drivers
	// (Adreno) copy the whole 2.6 MB buffer on every flush, about 9 fps on a phone.
	gl::bufferData(GL_ARRAY_BUFFER, Vertex::size * self.vcount, self.verts, GL_STREAM_DRAW);
	gl::drawElements(GL_TRIANGLES, self.vcount / 4 * 6, GL_UNSIGNED_INT, null);
	gl::bindVertexArray(0);
	self.draw_calls++;
	self.vcount = 0;
}

<* Binds tex for the quads that follow (a draw call ends when it changes). Shapes (SOLID, ROUNDED_RECT) don't sample a
   texture, so they keep whichever is bound: text and boxes in between then share a draw call. *>
fn void Renderer.use_texture(&self, uint tex)
{
	if (tex == self.cur_tex) return;
	self.flush();
	self.cur_tex = tex;
}

<* Appends one quad (4 vertices, clockwise from top-left). *>
fn Vertex* Renderer.alloc_quad(&self)
{
	if (self.clip_dirty) self.sync_clip();
	if (self.vcount + 4 > MAX_VERTS) self.flush();
	Vertex* v = &self.verts[self.vcount];
	self.vcount += 4;
	self.quads++;
	return v;
}

fn void Renderer.rect(&self, Rect r, Color c)
{
	self.rect_gradient(r, c, c);
}

<* Vertical gradient from top to bottom colour. *>
fn void Renderer.rect_gradient(&self, Rect r, Color top, Color bottom) => self.rect_corners(r, top, top, bottom, bottom);

<* Horizontal gradient from left to right colour. *>
fn void Renderer.rect_gradient_h(&self, Rect r, Color left, Color right) => self.rect_corners(r, left, right, right, left);

<* A rectangle with a colour per corner (top left, top right, bottom right, bottom left), blended between them. *>
fn void Renderer.rect_corners(&self, Rect r, Color tl, Color tr, Color br, Color bl)
{
	Vertex* v = self.alloc_quad();
	v[0] = { .x = r.x, .y = r.y, .color = tl.pack(), .kind = ShapeKind.SOLID.ordinal };
	v[1] = { .x = r.x + r.w, .y = r.y, .color = tr.pack(), .kind = ShapeKind.SOLID.ordinal };
	v[2] = { .x = r.x + r.w, .y = r.y + r.h, .color = br.pack(), .kind = ShapeKind.SOLID.ordinal };
	v[3] = { .x = r.x, .y = r.y + r.h, .color = bl.pack(), .kind = ShapeKind.SOLID.ordinal };
}

<*
 A thick curve as one filled shape: the band between points[i] ± half_widths[i] along the normal, as quads that
 share their edges (nothing overlaps, so it is even when translucent), with a one-pixel fringe fading to
 transparent along both long edges for anti-aliasing. n points (2..MAX_CURVE).
*>
const int MAX_CURVE = 64;

fn void Renderer.curve(&self, float[2][] points, float[] half_widths, Color c)
{
	int n = math::min((int)points.len, MAX_CURVE);
	if (n < 2) return;
	float fringe = 1.0f / math::max(self.scale, 0.5f);
	float[2][MAX_CURVE] out;
	float[2][MAX_CURVE] inn;
	float[2][MAX_CURVE] out_f;
	float[2][MAX_CURVE] inn_f;
	for (int i = 0; i < n; i++)
	{
		// Normal from the neighbours (central difference).
		int a = math::max(i - 1, 0);
		int b = math::min(i + 1, n - 1);
		float dx = points[b][0] - points[a][0];
		float dy = points[b][1] - points[a][1];
		float len = math::sqrt(dx * dx + dy * dy);
		float nx = len > 1e-6f ? -dy / len : 0;
		float ny = len > 1e-6f ? dx / len : 1;
		// The core shrinks by half a fringe so the edge lands where the curve's edge is.
		float hw = math::max(half_widths[i] - fringe * 0.5f, 0.0f);
		float hf = hw + fringe;
		out[i] = { points[i][0] + nx * hw, points[i][1] + ny * hw };
		inn[i] = { points[i][0] - nx * hw, points[i][1] - ny * hw };
		out_f[i] = { points[i][0] + nx * hf, points[i][1] + ny * hf };
		inn_f[i] = { points[i][0] - nx * hf, points[i][1] - ny * hf };
	}
	uint col = c.pack();
	uint clear = c.with_alpha(0).pack();
	float k = (float)ShapeKind.SOLID.ordinal;
	for (int i = 0; i + 1 < n; i++)
	{
		Vertex* v = self.alloc_quad();
		v[0] = { .x = out[i][0], .y = out[i][1], .color = col, .kind = k };
		v[1] = { .x = out[i + 1][0], .y = out[i + 1][1], .color = col, .kind = k };
		v[2] = { .x = inn[i + 1][0], .y = inn[i + 1][1], .color = col, .kind = k };
		v[3] = { .x = inn[i][0], .y = inn[i][1], .color = col, .kind = k };
		v = self.alloc_quad();
		v[0] = { .x = out_f[i][0], .y = out_f[i][1], .color = clear, .kind = k };
		v[1] = { .x = out_f[i + 1][0], .y = out_f[i + 1][1], .color = clear, .kind = k };
		v[2] = { .x = out[i + 1][0], .y = out[i + 1][1], .color = col, .kind = k };
		v[3] = { .x = out[i][0], .y = out[i][1], .color = col, .kind = k };
		v = self.alloc_quad();
		v[0] = { .x = inn[i][0], .y = inn[i][1], .color = col, .kind = k };
		v[1] = { .x = inn[i + 1][0], .y = inn[i + 1][1], .color = col, .kind = k };
		v[2] = { .x = inn_f[i + 1][0], .y = inn_f[i + 1][1], .color = clear, .kind = k };
		v[3] = { .x = inn_f[i][0], .y = inn_f[i][1], .color = clear, .kind = k };
	}
}

<*
 Anti-aliased rounded rectangle. thickness > 0 draws only an outline of that width.
 A big one is drawn in parts: only the strips along its edges work out the rounded shape per pixel; the inside of a
 filled one is a plain quad and that of an outline is not drawn at all (panels and their borders cover much of the
 screen, which is what weak GPUs feel).
*>
fn void Renderer.rounded_rect(&self, Rect r, float radius, Color c, float thickness = 0)
{
	float hw = r.w * 0.5f;
	float hh = r.h * 0.5f;
	radius = math::min(radius, math::min(hw, hh));
	// How far in from the edge the shape's anti-aliased border and the corners reach (2 units: 2 pixels or more).
	float edge = math::max(radius, thickness) + 2;
	if (r.w > edge * 2 + 16 && r.h > edge * 2 + 16)
	{
		Rect inner = { r.x + edge, r.y + edge, r.w - edge * 2, r.h - edge * 2 };
		// Top and bottom strips over the whole width, left and right strips between them.
		self.rounded_rect_part(r, radius, { r.x, r.y, r.w, edge }, c, thickness);
		self.rounded_rect_part(r, radius, { r.x, inner.bottom(), r.w, edge }, c, thickness);
		self.rounded_rect_part(r, radius, { r.x, inner.y, edge, inner.h }, c, thickness);
		self.rounded_rect_part(r, radius, { inner.right(), inner.y, edge, inner.h }, c, thickness);
		if (thickness <= 0) self.rect(inner, c);
		return;
	}
	// Pad by one unit so the anti-aliased edge is not cut off by the quad.
	float pad = 1.0f;
	float[4] shape = { hw, hh, radius, thickness };
	float cx = r.x + hw;
	float cy = r.y + hh;
	uint col = c.pack();
	float k = (float)ShapeKind.ROUNDED_RECT.ordinal;
	Vertex* v = self.alloc_quad();
	v[0] = { cx - hw - pad, cy - hh - pad, -hw - pad, -hh - pad, col, shape, k };
	v[1] = { cx + hw + pad, cy - hh - pad, hw + pad, -hh - pad, col, shape, k };
	v[2] = { cx + hw + pad, cy + hh + pad, hw + pad, hh + pad, col, shape, k };
	v[3] = { cx - hw - pad, cy + hh + pad, -hw - pad, hh + pad, col, shape, k };
}

<* The part of an anti-aliased rounded rectangle `whole` (an outline with thickness > 0) that lies in `part` (a cell of a
   pattern clipped to the rounded shape, a strip of a big one). Parts that share edges join without seams; a side of
   part on whole's edge is padded by one unit so the anti-aliasing outside it is drawn too. *>
fn void Renderer.rounded_rect_part(&self, Rect whole, float radius, Rect part, Color c, float thickness = 0)
{
	float hw = whole.w * 0.5f;
	float hh = whole.h * 0.5f;
	radius = math::min(radius, math::min(hw, hh));
	float[4] shape = { hw, hh, radius, thickness };
	float cx = whole.x + hw;
	float cy = whole.y + hh;
	float pad = 1.0f;
	float px0 = part.x <= whole.x ? part.x - pad : part.x;
	float py0 = part.y <= whole.y ? part.y - pad : part.y;
	float px1 = part.right() >= whole.right() ? part.right() + pad : part.right();
	float py1 = part.bottom() >= whole.bottom() ? part.bottom() + pad : part.bottom();
	float x0 = px0 - cx;
	float y0 = py0 - cy;
	float x1 = px1 - cx;
	float y1 = py1 - cy;
	uint col = c.pack();
	float k = (float)ShapeKind.ROUNDED_RECT.ordinal;
	Vertex* v = self.alloc_quad();
	v[0] = { px0, py0, x0, y0, col, shape, k };
	v[1] = { px1, py0, x1, y0, col, shape, k };
	v[2] = { px1, py1, x1, y1, col, shape, k };
	v[3] = { px0, py1, x0, y1, col, shape, k };
}

fn void Renderer.circle(&self, float cx, float cy, float radius, Color c, float thickness = 0)
{
	self.rounded_rect({ cx - radius, cy - radius, radius * 2, radius * 2 }, radius, c, thickness);
}

<* Anti-aliased straight bar with square ends from (x0, y0) to (x1, y1) (stems, beams, barlines). *>
fn void Renderer.bar(&self, float x0, float y0, float x1, float y1, float width, Color c) => self.segment(x0, y0, x1, y1, width, c, false);

<* Anti-aliased line with round caps (a rotated capsule). *>
fn void Renderer.line(&self, float x0, float y0, float x1, float y1, float width, Color c) => self.segment(x0, y0, x1, y1, width, c, true);

fn void Renderer.segment(&self, float x0, float y0, float x1, float y1, float width, Color c, bool round)
{
	float dx = x1 - x0;
	float dy = y1 - y0;
	float len = math::sqrt(dx * dx + dy * dy);
	if (len < 1e-4f) return;
	float ux = dx / len;
	float uy = dy / len;
	float hw = width * 0.5f;
	float half_len = len * 0.5f + (round ? hw : 0); // round caps extend past the ends
	float pad = 1.0f;
	float ex = half_len + pad;
	float ey = hw + pad;
	float cx = (x0 + x1) * 0.5f;
	float cy = (y0 + y1) * 0.5f;
	float[4] shape = { half_len, hw, round ? hw : 0, 0 };
	uint col = c.pack();
	float k = (float)ShapeKind.ROUNDED_RECT.ordinal;
	Vertex* v = self.alloc_quad();
	// Corners in local (along, across) space, rotated into place.
	float[2][4] local = { { -ex, -ey }, { ex, -ey }, { ex, ey }, { -ex, ey } };
	for (int i = 0; i < 4; i++)
	{
		float lx = local[i][0];
		float ly = local[i][1];
		v[i] = { cx + lx * ux - ly * uy, cy + lx * uy + ly * ux, lx, ly, col, shape, k };
	}
}

<* Textured quad. kind selects plain RGBA texturing or SDF glyph rendering. *>
fn void Renderer.textured_quad(&self, uint tex, Rect dst, Rect uv, Color tint, ShapeKind kind = TEXTURE)
{
	self.use_texture(tex);
	uint col = tint.pack();
	float k = (float)kind.ordinal;
	Vertex* v = self.alloc_quad();
	v[0] = { .x = dst.x, .y = dst.y, .u = uv.x, .v = uv.y, .color = col, .kind = k };
	v[1] = { .x = dst.x + dst.w, .y = dst.y, .u = uv.x + uv.w, .v = uv.y, .color = col, .kind = k };
	v[2] = { .x = dst.x + dst.w, .y = dst.y + dst.h, .u = uv.x + uv.w, .v = uv.y + uv.h, .color = col, .kind = k };
	v[3] = { .x = dst.x, .y = dst.y + dst.h, .u = uv.x, .v = uv.y + uv.h, .color = col, .kind = k };
}

<* Restrict drawing to r (intersected with the current clip). *>
fn void Renderer.push_clip(&self, Rect r)
{
	if (self.clip_depth > 0) r = r.intersect(self.clip_stack[self.clip_depth - 1]);
	if (self.clip_depth < MAX_CLIP_DEPTH) self.clip_stack[self.clip_depth++] = r;
	self.apply_clip();
}

fn void Renderer.pop_clip(&self)
{
	if (self.clip_depth > 0) self.clip_depth--;
	self.apply_clip();
}

fn Rect Renderer.current_clip(&self) => self.clip_depth > 0 ? self.clip_stack[self.clip_depth - 1] : { 0, 0, self.view_w, self.view_h };

<* The clip stack changed: the scissor is set when the next quad comes (a push and pop with nothing drawn in between, or
   a clip as big as the one before, then costs no draw call). *>
fn void Renderer.apply_clip(&self) => self.clip_dirty = true;

<* Sets the scissor for the clip stack's top, ending the draw call first if the box in pixels changes. *>
fn void Renderer.sync_clip(&self)
{
	self.clip_dirty = false;
	int[4] want = { 0, 0, -1, 0 };
	if (self.clip_depth > 0)
	{
		Rect r = self.clip_stack[self.clip_depth - 1];
		int x = (int)math::floor(r.x * self.scale);
		int y = (int)math::floor(r.y * self.scale);
		int w = (int)math::ceil(r.w * self.scale);
		int h = (int)math::ceil(r.h * self.scale);
		want = { self.origin_x + x, self.origin_y + self.fb_h - (y + h), math::max(w, 0), math::max(h, 0) };
	}
	if (want == self.scissor) return;
	self.flush();
	self.scissor = want;
	if (headless) return;
	if (want[2] < 0)
	{
		gl::disable(GL_SCISSOR_TEST);
		return;
	}
	gl::enable(GL_SCISSOR_TEST);
	gl::scissor(want[0], want[1], want[2], want[3]);
}

<* Reads the current back buffer as top-down RGBA8 (after flushing). *>
fn char[] Renderer.read_pixels(&self, Allocator allocator)
{
	self.flush();
	int w = self.fb_w;
	int h = self.fb_h;
	char[] raw = alloc::alloc_array(allocator, char, (sz)w * h * 4);
	if (headless)
	{
		raw[..] = 0;
		return raw;
	}
	gl::pixelStorei(GL_PACK_ALIGNMENT, 1);
	gl::readPixels(0, 0, w, h, GL_RGBA, GL_UNSIGNED_BYTE, raw.ptr);
	// OpenGL rows are bottom-up; flip in place.
	sz row = (sz)w * 4;
	char[] tmp = mem::new_array(char, row);
	defer free(tmp);
	for (int y = 0; y < h / 2; y++)
	{
		char[] a = raw[(sz)y * row : row];
		char[] b = raw[(sz)(h - 1 - y) * row : row];
		tmp[..] = a[..];
		a[..] = b[..];
		b[..] = tmp[..];
	}
	return raw;
}

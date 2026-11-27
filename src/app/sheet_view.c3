// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::engrave, mtrain::score, mtrain::importer, mtrain::library, mtrain::i18n;
import glfw, std::io, std::math, std::time::clock;

<*
 Draws an engraving (staff-space units) with its origin (x = 0, staff 1 top line) at screen (ox, oy), sp
 logical units per staff space, culled to the engraving x range [x0, x1].
*>
fn void draw_engraving(Renderer* r, Fonts* fonts, Engraving* e, float ox, float oy, float sp, float x0, float x1, Color ink)
{
	draw_engraving_inks(r, fonts, e, ox, oy, sp, x0, x1, { ink, ink, ink, ink, ink });
}

<* D197: notes outside the player's keyboard (lo..hi) drawn in `ink`: their noteheads, accidentals, dots, ties and
   fingering (stems, flags and beams are shared with the chord). *>
struct OutOfRange
{
	Score* score;
	int lo;
	int hi;
	Color ink;
}

fn bool OutOfRange.covers(&self, Item* it)
{
	switch (it.what)
	{
		case NOTEHEAD: case ACCIDENTAL: case DOT: case TIE: case FINGERING:
			if (it.ref < 0 || it.ref >= self.score.notes.len()) return false;
			int m = self.score.notes[it.ref].midi;
			return m < self.lo || m > self.hi;
		default:
			return false;
	}
}

<* As draw_engraving, with a colour per staff (index 0: what belongs to the whole system, e.g. barlines). *>
fn void draw_engraving_inks(Renderer* r, Fonts* fonts, Engraving* e, float ox, float oy, float sp, float x0, float x1, Color[5] inks,
                            OutOfRange* outside = null)
{
	// Staff lines over the visible part.
	float lx0 = ox + math::max(x0, 0.0f) * sp;
	float lx1 = ox + math::min(x1, e.width) * sp;
	if (lx1 > lx0)
	{
		for (int st = 0; st < e.staves; st++)
		{
			for (int l = 0; l < 5; l++)
			{
				float y = oy + (e.staff_y[st] + l) * sp;
				r.bar(lx0, y, lx1, y, engrave::STAFF_LINE_THICKNESS * sp, inks[st + 1]);
			}
		}
	}
	for (sz i = e.first_visible(x0); i < e.items.len(); i++)
	{
		Item* it = &e.items[i];
		if (it.min_x > x1) break;
		if (it.max_x < x0) continue;
		draw_item(r, fonts, e, it, ox, oy, sp, outside && outside.covers(it) ? outside.ink : inks[math::min((int)it.staff, 4)]);
	}
}

<* One engraved item at the engraving's placement (ox, oy: where x = 0, y = 0 lands; sp: pixels per staff space). *>
fn void draw_item(Renderer* r, Fonts* fonts, Engraving* e, Item* it, float ox, float oy, float sp, Color ink)
{
	float ax = ox + it.x * sp;
	float ay = oy + it.y * sp;
	switch (it.kind)
	{
		case GLYPH:
			if (it.turned)
			{
				r.glyph_turned(&fonts.music, it.sym.cp, ax, ay, 4 * sp * it.scale, ink);
			}
			else
			{
				r.glyph(&fonts.music, it.sym.cp, ax, ay, 4 * sp * it.scale, ink);
			}
		case BAR:
			r.bar(ax, ay, ox + it.x2 * sp, oy + it.y2 * sp, it.thick * sp, ink);
		case TIE:
			draw_tie(r, ax, ay, ox + it.x2 * sp, oy + it.y2 * sp, it.bend * sp, sp, ink);
		case SLUR:
			draw_slur(r, ax, ay, ox + it.x2 * sp, oy + it.y2 * sp, it.bend * sp, sp, ink);
		case TEXT:
			// D150: Edwin; the item's y is the baseline, Renderer.text takes the top of the line box.
			Font* f = &fonts.text[it.style];
			float size = it.thick * sp;
			r.text(f, e.texts[it.text], ax, ay - f.ascender(size), size, ink);
	}
}

<*
 A tie as a quadratic curve, thin at the ends and thickest in the middle (SMuFL tie thicknesses), drawn as one
 filled shape (Renderer.curve), so it stays even when translucent.
*>
fn void draw_tie(Renderer* r, float x0, float y0, float x1, float y1, float bend, float sp, Color ink)
{
	float cx = (x0 + x1) / 2;
	float cy = (y0 + y1) / 2 + bend * 2; // control point of a quadratic curve with height `bend`
	const int N = 32;
	float[2][N + 1] pts;
	float[N + 1] hw;
	for (int i = 0; i <= N; i++)
	{
		float t = (float)i / N;
		float u = 1 - t;
		pts[i] = { u * u * x0 + 2 * u * t * cx + t * t * x1, u * u * y0 + 2 * u * t * cy + t * t * y1 };
		float w = engrave::TIE_ENDPOINT_THICKNESS + (engrave::TIE_MIDPOINT_THICKNESS - engrave::TIE_ENDPOINT_THICKNESS) * (1 - (2 * t - 1) * (2 * t - 1));
		hw[i] = w * sp / 2;
	}
	r.curve(&pts, &hw, ink);
}

<*
 A slur: a cubic curve with its control points over the first and last quarter of its length (flatter than a
 tie's arc over long distances), thin at the ends and thickest in the middle (SMuFL slur thicknesses).
*>
fn void draw_slur(Renderer* r, float x0, float y0, float x1, float y1, float bend, float sp, Color ink)
{
	// A cubic whose two control points stand h off the chord peaks at 0.75 h.
	float h = bend / 0.75f;
	float dx = x1 - x0;
	float dy = y1 - y0;
	float s = 0.25f;
	float[2] c1 = { x0 + dx * s, y0 + dy * s + h };
	float[2] c2 = { x1 - dx * s, y1 - dy * s + h };
	const int N = 40;
	float[2][N + 1] pts;
	float[N + 1] hw;
	for (int i = 0; i <= N; i++)
	{
		float t = (float)i / N;
		float u = 1 - t;
		float a = u * u * u;
		float b = 3 * u * u * t;
		float c = 3 * u * t * t;
		float d = t * t * t;
		pts[i] = { a * x0 + b * c1[0] + c * c2[0] + d * x1, a * y0 + b * c1[1] + c * c2[1] + d * y1 };
		float w = engrave::SLUR_ENDPOINT_THICKNESS + (engrave::SLUR_MIDPOINT_THICKNESS - engrave::SLUR_ENDPOINT_THICKNESS) * (1 - (2 * t - 1) * (2 * t - 1));
		hw[i] = w * sp / 2;
	}
	r.curve(&pts, &hw, ink);
}


// ---------------------------------------------------------------------------------------------
// Test screen (milestone 2 step 1): the engraved piece in the horizontal scroll view.

struct SheetTestState
{
	Engraving eng;
	bool loaded;
	String source;      // what is shown (file path or library hash), owned
	bool fingering;     // engraved with fingering (D168)
	String error;       // owned
	float scroll;       // engraving x under the playhead
	float target;
	bool dragging;
	float drag_mx;
	double engrave_ms;
	bool approximate;   // D155: a MIDI recording without a beat grid
}

fn void SheetTestState.free(&self)
{
	if (self.loaded) self.eng.free();
	if (self.source.len) free(self.source);
	if (self.error.len) free(self.error);
	*self = {};
}

<* Loads and engraves path (if it isn't already the one shown). *>
fn void App.sheet_load(&self, String path)
{
	SheetTestState* st = &self.sheet_test;
	if (st.source == path && st.fingering == self.settings.show_fingering) return;
	st.free();
	st.source = path.copy(mem);
	st.fingering = self.settings.show_fingering;
	Score s;
	if (catch err = importer::import_file(&s, path))
	{
		s.free();
		st.error = string::format(mem, i18n::tr("common.read_failed"), path, err);
		return;
	}
	defer s.free();
	long t0 = (long)clock::now();
	engrave::engrave(&st.eng, &s, { .measure_numbers = true, .hide_fingering = !self.settings.show_fingering });
	st.approximate = s.approximate_notation();
	st.engrave_ms = (double)((long)clock::now() - t0) / 1e6;
	st.loaded = true;
	if (self.opt.sheet_measure > 0)
	{
		foreach (m : st.eng.measures)
		{
			if (m.measure + 1 >= self.opt.sheet_measure)
			{
				st.scroll = st.target = m.content_x;
				break;
			}
		}
	}
}

fn void App.draw_sheet_test(&self)
{
	Ui* u = &self.ui;
	SheetTestState* st = &self.sheet_test;
	u.background();
	// What to show: --sheet <file>, else the piece selected on the Library screen.
	String path = self.opt.sheet;
	if (path.len == 0 && self.library_screen.selected.len)
	{
		if (library::Entry* e = self.library.find(self.library_screen.selected)) path = e.file;
	}
	if (path.len) self.sheet_load(path);
	float w = self.r.view_w;
	float h = self.r.view_h;
	if (!st.loaded)
	{
		u.push_layout({ 40, 40, w - 80, h - 80 });
		u.heading(i18n::tr("screen.sheet"), 30);
		u.label(st.error.len ? st.error : i18n::tr("sheet.pick"), st.error.len ? u.theme.bad : u.theme.text_dim);
		u.pop_layout();
		return;
	}
	Engraving* e = &st.eng;
	// D138: by default a grand staff (two staves, 6.5 apart) takes about a third of the screen height. The size
	// comes from that nominal grand staff, so one staff, or staves pushed further apart (autoplace), keep the
	// same staff size.
	float staff_h = e.staff_y[e.staves - 1] + 4;
	float nominal_h = 2 * 4 + engrave::STAFF_GAP;
	float sp = h / 3 / nominal_h * self.settings.sheet_zoom;
	float playhead = w / 3;
	float oy = h / 2 - staff_h / 2 * sp;
	gfx::Rect area = { 12, 64, w - 24, h - 112 }; // inset so the focus ring's rounded corners fit on screen
	// Input: wheel scrolls, Ctrl+wheel zooms, drag scrolls, left/right (navigation) jump a measure.
	ulong id = u.id("##sheet");
	u.nav_item(id, area, "sheet");
	if (u.mouse_over(area))
	{
		if (u.in.scroll != 0)
		{
			if (u.in.mods & glfw::MOD_CONTROL)
			{
				float* z = &self.settings.sheet_zoom;
				*z = math::clamp(*z * (u.in.scroll > 0 ? 1.1f : 1 / 1.1f), 0.4f, 3.0f);
			}
			else
			{
				st.target -= u.in.scroll * 8;
			}
		}
		if (u.in.pressed)
		{
			st.dragging = true;
			st.drag_mx = u.in.mx;
		}
	}
	if (st.dragging)
	{
		if (!u.in.down)
		{
			st.dragging = false;
		}
		else
		{
			st.target -= (u.in.mx - st.drag_mx) / sp;
			st.scroll = st.target;
			st.drag_mx = u.in.mx;
		}
	}
	if (u.nav_take(id, RIGHT)) st.target = next_measure_x(e, st.target, 1);
	if (u.nav_take(id, LEFT)) st.target = next_measure_x(e, st.target, -1);
	if (u.key_pressed(glfw::KEY_HOME)) st.target = 0;
	if (u.key_pressed(glfw::KEY_END)) st.target = e.width;
	st.target = math::clamp(st.target, 0.0f, e.width);
	float k = 1 - math::exp(-20 * u.dt);
	st.scroll += (st.target - st.scroll) * k;
	if (math::abs(st.target - st.scroll) < 0.01f) st.scroll = st.target;

	float ox = playhead - st.scroll * sp;
	float x0 = (0 - ox) / sp;
	float x1 = (w - ox) / sp;
	// D144: light notation on the dark background, or dark ink on paper.
	Color ink = u.theme.text;
	if (self.settings.sheet_paper)
	{
		self.r.rounded_rect(area, 12, u.theme.paper);
		ink = u.theme.paper_ink;
	}
	self.r.push_clip(area);
	draw_engraving(&self.r, &self.fonts, e, ox, oy, sp, x0, x1, ink);
	self.r.rect({ playhead - 1, oy + (e.top - 1) * sp, 2, (e.bottom - e.top + 2) * sp }, u.theme.accent.with_alpha(0.7f));
	self.r.pop_clip();
	u.nav_ring(id, area, 12);
	@pool()
	{
		int shown = 0;
		foreach (m : e.measures) if (m.x <= st.scroll) shown = m.measure + 1;
		u.text_in(&self.fonts.bold, i18n::tr("screen.sheet"), { 40, 16, 400, 34 }, 26, u.theme.text);
		if (st.approximate) u.text_in(&self.fonts.regular, i18n::tr("sheet.approximate"), { 260, 22, w - 300, 24 }, 16, u.theme.bad);
		u.text_in(&self.fonts.regular, string::tformat(i18n::tr("sheet.info"), e.measures.len(), e.items.len(),
		          st.engrave_ms, shown, self.settings.sheet_zoom), { 40, h - 40, w - 300, 24 }, 14, u.theme.text_dim);
	};
}

<* x of the next (dir 1) or previous (dir -1) measure start from x. *>
fn float next_measure_x(Engraving* e, float x, int dir)
{
	if (dir > 0)
	{
		foreach (m : e.measures) if (m.content_x > x + 0.01f) return m.content_x;
		return e.width;
	}
	float best = 0;
	foreach (m : e.measures)
	{
		if (m.content_x >= x - 0.01f) break;
		best = m.content_x;
	}
	return best;
}

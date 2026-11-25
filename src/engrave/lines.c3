// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 What is placed around the notes once every measure is laid out (D33, like MuseScore's autoplace, D143):
 slurs shaped to clear the notes between their ends; then, outside what is already drawn (skylines per staff),
 ottava and trill lines, dynamics and hairpins in one row, words and metronome marks, and pedal marks (D166).
 Things that last over time are followed through the measures in playing order (repeats written out, D39).
*>
module mtrain::engrave;
import mtrain::score;
import std::math, std::collections::list, std::sort;

const float SKY_BIN = 0.25;        // skyline resolution (staff spaces)
const float SLUR_CLEAR = 0.4;      // slurs keep this far from the notes they pass
const float MAX_SLUR_LIFT = 2.5;   // a slur moves at most this far out to clear notes
const float AUTOPLACE_GAP = 0.5;   // marks outside the staff keep this far from what is there already
const float HAIRPIN_HEIGHT = 1.2;  // MuseScore's default opening
const float DYN_BASELINE = 2.3;    // a dynamic's baseline at least this far below the staff (measured from MuseScore)
const float HAIRPIN_BELOW = 2.45;  // a hairpin's middle at least this far below the staff (measured from MuseScore)
const float WORDS_SIZE = 2.0;      // staff / expression text (Edwin, MuseScore's 10 pt)
const float TEMPO_SIZE = 2.4;      // tempo text (Edwin bold, 12 pt)
const float MET_NOTE_SCALE = 0.65; // the note of a metronome mark, at text size
const float PEDAL_HOOK = 1.2;
const float OTTAVA_HOOK = 1.0;

<* Per staff: the highest (top) and lowest (bottom) point of what is drawn in each slice; ±1e9 = nothing. *>
struct Skyline
{
	float[] top;
	float[] bottom;
}

fn int Engraver.bin(&self, float x) => math::clamp((int)(x / SKY_BIN), 0, self.sky_bins - 1);

<* Skylines of what is drawn (with notes_only: only the notes and what belongs to them, voice > 0). *>
fn void Engraver.sky_init(&self, bool notes_only = false)
{
	self.sky_bins = (int)math::ceil(self.out.width / SKY_BIN) + 8;
	for (int st = 0; st < self.out.staves; st++)
	{
		self.sky[st].top = mem::new_array(float, self.sky_bins);
		self.sky[st].bottom = mem::new_array(float, self.sky_bins);
		self.sky[st].top[..] = 1e9;
		self.sky[st].bottom[..] = -1e9;
	}
	foreach (&it : self.out.items)
	{
		if (notes_only && it.voice == 0) continue;
		self.sky_add_item(it);
	}
}

fn void Engraver.sky_free(&self)
{
	for (int st = 0; st < self.out.staves; st++)
	{
		free(self.sky[st].top);
		free(self.sky[st].bottom);
	}
}

fn void Engraver.sky_add(&self, int staff, float x0, float x1, float y0, float y1)
{
	if (staff < 1 || staff > self.out.staves) return;
	Skyline* k = &self.sky[staff - 1];
	for (int b = self.bin(x0); b <= self.bin(x1); b++)
	{
		k.top[b] = math::min(k.top[b], y0);
		k.bottom[b] = math::max(k.bottom[b], y1);
	}
}

fn void Engraver.sky_add_item(&self, Item* it)
{
	if (it.staff < 1) return;
	if (it.kind == BAR && it.x != it.x2 && math::abs(it.y2 - it.y) > 0.01f)
	{
		// A sloped beam: its own height in each slice.
		float lo = math::min(it.x, it.x2);
		float hi = math::max(it.x, it.x2);
		for (float x = lo; x <= hi; x += SKY_BIN)
		{
			float y = it.y + (it.y2 - it.y) * (x - it.x) / (it.x2 - it.x);
			self.sky_add(it.staff, x, x, y - it.thick / 2, y + it.thick / 2);
		}
		return;
	}
	if (it.kind == SLUR || it.kind == TIE)
	{
		// Sample the curve (a slur's middle stands `bend` off the line between its ends).
		for (int i = 0; i <= 16; i++)
		{
			float t = (float)i / 16;
			float x = it.x + (it.x2 - it.x) * t;
			float y = it.y + (it.y2 - it.y) * t + it.bend * 4 * t * (1 - t);
			self.sky_add(it.staff, x - SKY_BIN, x + SKY_BIN, y - 0.12f, y + 0.12f);
		}
		return;
	}
	float y0;
	float y1;
	it.vext(&y0, &y1);
	self.sky_add(it.staff, it.min_x, it.max_x, y0, y1);
}

fn float Engraver.sky_top(&self, int staff, float x0, float x1)
{
	if (staff < 1 || staff > self.out.staves) return 1e9;
	float v = 1e9;
	for (int b = self.bin(x0); b <= self.bin(x1); b++) v = math::min(v, self.sky[staff - 1].top[b]);
	return v;
}

fn float Engraver.sky_bottom(&self, int staff, float x0, float x1)
{
	if (staff < 1 || staff > self.out.staves) return -1e9;
	float v = -1e9;
	for (int b = self.bin(x0); b <= self.bin(x1); b++) v = math::max(v, self.sky[staff - 1].bottom[b]);
	return v;
}

<* Top of what is above the staff (or the staff itself) over [x0, x1]. *>
fn float Engraver.outside_top(&self, int staff, float x0, float x1) => math::min(self.sky_top(staff, x0, x1), self.staff_top(staff));
fn float Engraver.outside_bottom(&self, int staff, float x0, float x1) => math::max(self.sky_bottom(staff, x0, x1), self.staff_top(staff) + 4);

// ---------------------------------------------------------------------------------------------
// Ticks to x through the measures in playing order

<* The first box from `from` on (in playing order) that holds tick; an end tick may also be a box's end. *>
fn int Engraver.box_of(&self, int from, long tick, bool end = false)
{
	Engraving* out = self.out;
	int n = (int)out.measures.len();
	for (int b = math::max(from, 0); b < n && b < from + 400; b++)
	{
		Measure* m = &self.s.measures[out.measures[b].measure];
		if (tick >= m.tick && tick < m.tick + m.length) return b;
		if (end && tick == m.tick + m.length) return b;
		// A jump backwards (repeat) before reaching it: give up.
		if (b > from && m.tick > tick) return -1;
	}
	return -1;
}

<* x of a tick inside box b; an end at the box's end is just before its barline. *>
fn float Engraver.x_in(&self, int b, long tick, bool end = false)
{
	Engraving* out = self.out;
	MeasureBox* box = &out.measures[b];
	Measure* m = &self.s.measures[box.measure];
	if (end && tick >= m.tick + m.length) return box.x + box.w - 0.6f;
	return out.x_at(box.play_tick + (tick - m.tick));
}

// ---------------------------------------------------------------------------------------------

fn void Engraver.late_marks(&self)
{
	self.draw_slurs();
	self.sky_init();
	defer self.sky_free();
	foreach (&om : self.outer) self.place_outer(om);
	self.draw_trill_lines();
	self.draw_ottavas();
	self.draw_dynamics();
	self.draw_words();
	self.draw_pedals();
}

// ---------------------------------------------------------------------------------------------
// Slurs

fn int compare_occ(NotePos* a, NotePos* b) @private
{
	if (a.note != b.note) return a.note < b.note ? -1 : 1;
	return a.x < b.x ? -1 : (a.x > b.x ? 1 : 0);
}

fn sz occ_first(NotePos[] occ, int note) @private
{
	sz lo = 0;
	sz hi = occ.len;
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (occ[mid].note < note) { lo = mid + 1; } else { hi = mid; }
	}
	return lo;
}

fn void Engraver.draw_slurs(&self)
{
	Score* s = self.s;
	if (s.slurs.len() == 0) return;
	NotePos[] occ = self.occ.array_view();
	sort::quicksort(occ, &compare_occ);
	foreach (si, &sl : s.slurs)
	{
		if (sl.from < 0 || sl.to < 0) continue;
		// Every drawn occurrence of the first note pairs with the next occurrence of the last one after it.
		for (sz i = occ_first(occ, sl.from); i < occ.len && occ[i].note == sl.from; i++)
		{
			NotePos* a = &occ[i];
			NotePos* b = null;
			for (sz j = occ_first(occ, sl.to); j < occ.len && occ[j].note == sl.to; j++)
			{
				if (occ[j].x > a.x && occ[j].box >= a.box && occ[j].box <= a.box + 64)
				{
					b = &occ[j];
					break;
				}
			}
			self.out.tag(SLUR, (int)si);
			self.draw_slur(a, b, sl.placement);
		}
	}
}

<* Where a slur on this side ends at a note: by the notehead, or past the stem end when the stem is on that side. *>
fn void slur_end(NotePos* p, bool above, bool start, float* x, float* y)
{
	bool stem_side = !p.stemless && p.up == above;
	float hc = p.x + p.head_w / 2;
	if (above)
	{
		if (stem_side)
		{
			// Start: just right of the stem; end: at the stem, both a bit below its end.
			*x = start ? p.stem_x + 0.2f : p.stem_x - 0.1f;
			*y = p.stem_tip + 0.3f;
			if (*y > p.top - 1.0f) *y = p.top - 1.0f;
		}
		else
		{
			*x = hc + (start ? 0.15f : -0.15f);
			*y = p.top - 0.75f * p.scale;
		}
	}
	else
	{
		if (stem_side)
		{
			*x = start ? p.stem_x + 0.1f : p.stem_x - 0.2f;
			*y = p.stem_tip - 0.3f;
			if (*y < p.bottom + 1.0f) *y = p.bottom + 1.0f;
		}
		else
		{
			*x = hc + (start ? 0.15f : -0.15f);
			*y = p.bottom + 0.75f * p.scale;
		}
	}
}

<*
 One slur from a (to b; none = a stub after a jump). It clears its own voice's notes, stems, beams and marks
 between its ends: first by bending more, then by moving outwards (at most MAX_SLUR_LIFT; past that it may cross).
*>
fn void Engraver.draw_slur(&self, NotePos* a, NotePos* b, char placement)
{
	// Side: the file's hint; else below when both ends have stems up, above otherwise; with several voices the
	// stem side of the first note.
	bool above;
	if (placement)
	{
		above = placement == 1;
	}
	else if (a.multi && !a.grace)
	{
		above = a.up;
	}
	else
	{
		bool b_up = b ? b.up || b.stemless : true;
		above = !((a.up && !a.stemless) && b_up);
	}
	float x0;
	float y0;
	float x1;
	float y1;
	slur_end(a, above, true, &x0, &y0);
	if (b)
	{
		slur_end(b, above, false, &x1, &y1);
	}
	else
	{
		// Continues after a jump or past the end: a stub.
		x1 = x0 + 3.0f;
		y1 = y0;
	}
	if (x1 < x0 + 0.8f) x1 = x0 + 0.8f;
	float len = x1 - x0;
	float d = above ? -1 : 1;
	float bend = d * math::min(0.45f + 0.09f * len, 2.0f);
	float max_bend = math::min(1.0f + 0.25f * len, 4.0f);
	// The outermost point of the voice's symbols in each slice between the ends.
	int bins = math::max((int)(len / SKY_BIN), 1);
	float[] edge = mem::new_array(float, bins);
	defer free(edge);
	edge[..] = above ? 1e9f : -1e9f;
	sz i0 = self.box_items[a.box];
	int last_box = b ? b.box : a.box;
	sz i1 = (sz)(last_box + 1) < self.box_items.len() ? self.box_items[(sz)(last_box + 1)] : self.out.items.len();
	char voice_b = b ? b.voice : a.voice;
	for (sz i = i0; i < i1; i++)
	{
		Item* it = &self.out.items[i];
		if (it.staff != a.staff || (it.voice != a.voice && it.voice != voice_b)) continue;
		if (it.max_x < x0 + 0.5f || it.min_x > x1 - 0.5f) continue;
		float iy0;
		float iy1;
		it.vext(&iy0, &iy1);
		bool sloped = it.kind == BAR && it.x != it.x2;
		for (int k = (int)((math::max(it.min_x, x0) - x0) / SKY_BIN); k < bins && x0 + (float)k * SKY_BIN <= it.max_x; k++)
		{
			float x = x0 + (float)k * SKY_BIN;
			if (x < x0 + 0.5f || x > x1 - 0.5f) continue;
			float t0 = iy0;
			float t1 = iy1;
			if (sloped)
			{
				float y = it.y + (it.y2 - it.y) * (math::clamp(x, math::min(it.x, it.x2), math::max(it.x, it.x2)) - it.x) / (it.x2 - it.x);
				t0 = y - it.thick / 2;
				t1 = y + it.thick / 2;
			}
			edge[k] = above ? math::min(edge[k], t0) : math::max(edge[k], t1);
		}
	}
	for (int pass = 0; pass < 2; pass++)
	{
		float lift = 0; // how much the whole slur must move outwards
		for (int k = 0; k < bins; k++)
		{
			if (math::abs(edge[k]) >= 1e8) continue;
			float t = (float)k * SKY_BIN / len;
			float line = y0 + (y1 - y0) * t;
			float f = 4 * t * (1 - t);
			float want = edge[k] + d * SLUR_CLEAR; // the curve must reach at least this far out
			float lack = (want - (line + bend * f)) * d; // > 0: not far enough out
			if (lack <= 0) continue;
			float nb = (want - line) / f;
			if (f > 0.35f && math::abs(nb) <= max_bend)
			{
				bend = nb;
			}
			else
			{
				lift = math::max(lift, lack);
			}
		}
		if (lift <= 0) break;
		lift = math::min(lift, MAX_SLUR_LIFT);
		y0 += d * lift;
		y1 += d * lift;
	}
	// A slur from one staff to the other belongs to the whole system (it must not push the staves apart).
	self.out.cur_staff = b && b.staff != a.staff ? 0 : a.staff;
	self.out.cur_voice = a.voice;
	self.out.slur(x0, y0, x1, y1, bend);
}

// ---------------------------------------------------------------------------------------------
// Accents, ornaments and fermatas: outside what is there (the chord's close marks, slurs), ornaments and
// fermatas also outside the staff.

fn void Engraver.place_outer(&self, OuterMark* om)
{
	Engraving* out = self.out;
	Sym g = om.sym;
	float w = g.x1 - g.x0;
	float x0 = om.cx - w / 2;
	float x1 = om.cx + w / 2;
	float gap = om.outside ? 0.4f : ARTIC_GAP;
	Sym ab = accidental_sym(om.acc_above);
	Sym bl = accidental_sym(om.acc_below);
	float ab_h = om.acc_above != NONE ? (ab.y1 - ab.y0) * ORN_ACC_SCALE + 0.15f : 0;
	float bl_h = om.acc_below != NONE ? (bl.y1 - bl.y0) * ORN_ACC_SCALE + 0.15f : 0;
	float staff_top = self.staff_top(om.staff);
	out.cur_staff = om.staff;
	out.cur_voice = om.voice;
	out.tag(om.what, om.ref);
	float top;
	float bottom;
	if (om.above)
	{
		float y = math::min(om.edge, self.sky_top(om.staff, x0, x1)) - gap;
		if (om.outside) y = math::min(y, staff_top - STAFF_MARK_GAP);
		bottom = y;
		y -= bl_h;
		float base = y + g.y0;   // its bottom on y
		out.glyph(g, om.cx - w / 2 - g.x0, base, om.note);
		top = base - g.y1 - ab_h;
		out.tag(ORNAMENT_ACCIDENTAL, om.ref);
		if (om.acc_below != NONE)
		{
			out.glyph(bl, om.cx - bl.width() * ORN_ACC_SCALE / 2 - bl.x0 * ORN_ACC_SCALE, bottom + bl.y0 * ORN_ACC_SCALE, om.note, ORN_ACC_SCALE);
		}
		if (om.acc_above != NONE)
		{
			out.glyph(ab, om.cx - ab.width() * ORN_ACC_SCALE / 2 - ab.x0 * ORN_ACC_SCALE, base - g.y1 - 0.15f + ab.y0 * ORN_ACC_SCALE, om.note, ORN_ACC_SCALE);
		}
		if (om.trill) self.trills.push({ om.note, om.box, om.cx + w / 2, base - (g.y0 + g.y1) / 2, om.staff });
	}
	else
	{
		float y = math::max(om.edge, self.sky_bottom(om.staff, x0, x1)) + gap;
		if (om.outside) y = math::max(y, staff_top + 4 + STAFF_MARK_GAP);
		top = y;
		y += ab_h;
		float base = y + g.y1;   // its top on y
		out.glyph(g, om.cx - w / 2 - g.x0, base, om.note);
		bottom = base - g.y0 + bl_h;
		out.tag(ORNAMENT_ACCIDENTAL, om.ref);
		if (om.acc_above != NONE)
		{
			out.glyph(ab, om.cx - ab.width() * ORN_ACC_SCALE / 2 - ab.x0 * ORN_ACC_SCALE, top + ab.y1 * ORN_ACC_SCALE, om.note, ORN_ACC_SCALE);
		}
		if (om.acc_below != NONE)
		{
			out.glyph(bl, om.cx - bl.width() * ORN_ACC_SCALE / 2 - bl.x0 * ORN_ACC_SCALE, base - g.y0 + 0.15f + bl.y1 * ORN_ACC_SCALE, om.note, ORN_ACC_SCALE);
		}
		if (om.trill) self.trills.push({ om.note, om.box, om.cx + w / 2, base - (g.y0 + g.y1) / 2, om.staff });
	}
	self.sky_add(om.staff, x0, x1, top, bottom);
}

// ---------------------------------------------------------------------------------------------
// Trill lines and ottavas

fn void Engraver.draw_trill_lines(&self)
{
	Score* s = self.s;
	foreach (&t : self.trills)
	{
		Note* n = &s.notes[t.note];
		foreach (spi, &sp : s.spans)
		{
			if (sp.tick > n.tick) break;
			if (sp.kind != TRILL_LINE || sp.tick != n.tick || sp.staff != n.staff) continue;
			int eb = self.box_of(t.box, sp.end, true);
			if (eb < 0) continue;
			float xe = self.x_in(eb, sp.end, true);
			if (xe < t.x + 1.0f) continue;
			// Wavy line from the sign to the end, centred on it.
			Sym g = WIGGLE_TRILL;
			float gy = t.y + (g.y0 + g.y1) / 2;
			self.out.cur_staff = t.staff;
			self.out.cur_voice = 0;
			self.out.tag(TRILL_LINE, (int)spi);
			for (float x = t.x + 0.2f; x + 0.88f <= xe; x += 0.88f) self.out.glyph(g, x - g.x0, gy);
			self.sky_add(t.staff, t.x, xe, t.y - 0.6f, t.y + 0.6f);
		}
	}
}

fn void Engraver.draw_ottavas(&self)
{
	Score* s = self.s;
	Engraving* out = self.out;
	foreach (spi, &sp : s.spans)
	{
		if (sp.kind != OTTAVA) continue;
		for (int b = 0; b < out.measures.len(); b++)
		{
			Measure* m = &s.measures[out.measures[b].measure];
			if (sp.tick < m.tick || sp.tick >= m.tick + m.length) continue;
			int eb = self.box_of(b, sp.end, true);
			if (eb < 0) eb = b;
			float x0 = self.x_in(b, sp.tick) - 0.3f;
			// The line ends after the last note under it.
			float x1 = self.x_in(eb, sp.end, true);
			foreach (&p : self.occ)
			{
				if (p.box < b || p.box > eb || p.staff != sp.staff) continue;
				Note* n = &s.notes[p.note];
				if (n.tick >= sp.tick && n.tick < sp.end && p.box >= b) x1 = math::max(x1, p.x + p.head_w);
			}
			bool above = sp.shift > 0;
			Sym g = math::abs(sp.shift) >= 2 ? QUINDICESIMA : OTTAVA; // "8" / "15", as MuseScore 4 prints them
			float w = g.x1 - g.x0;
			float h = g.y1 - g.y0;
			out.cur_staff = sp.staff;
			out.cur_voice = 0;
			out.tag(OTTAVA, (int)spi);
			float base;
			if (above)
			{
				base = self.outside_top(sp.staff, x0, x1) - AUTOPLACE_GAP + g.y0;
			}
			else
			{
				base = self.outside_bottom(sp.staff, x0, x1) + AUTOPLACE_GAP + g.y1;
			}
			out.glyph(g, x0 - g.x0, base);
			// Dashed line through the middle of the sign, a hook towards the staff at the end.
			float ly = base - (g.y0 + g.y1) / 2;
			float lx = x0 + w + 0.4f;
			for (float x = lx; x < x1; x += 0.9f) out.bar(x, ly, math::min(x + 0.5f, x1), ly, OCTAVE_LINE_THICKNESS);
			float hook = above ? OTTAVA_HOOK : -OTTAVA_HOOK;
			out.bar(x1, ly, x1, ly + hook, OCTAVE_LINE_THICKNESS);
			self.sky_add(sp.staff, x0, x1, base - g.y1, base - g.y0);
			(void)h;
		}
	}
}

// ---------------------------------------------------------------------------------------------
// Dynamics and hairpins: one row per staff side, aligned like MuseScore's (D143); below the upper staff of a
// grand staff they sit between the staves.

struct RowItem
{
	float x0, x1;
	float mid;     // vertical middle (staff spaces, y down)
	int dir;       // >= 0: index into Score.directions (a dynamic)
	int span;      // >= 0: index into Score.spans (a hairpin)
	char staff;
	bool above;
}

fn Sym dynamic_glyph(String t, bool* ok)
{
	*ok = true;
	switch (t)
	{
		case "p": return DYNAMIC_P;
		case "m": return DYNAMIC_M;
		case "f": return DYNAMIC_F;
		case "r": return DYNAMIC_R;
		case "s": return DYNAMIC_S;
		case "z": return DYNAMIC_Z;
		case "n": return DYNAMIC_N;
		case "pppppp": return DYNAMIC_PPPPPP;
		case "ppppp": return DYNAMIC_PPPPP;
		case "pppp": return DYNAMIC_PPPP;
		case "ppp": return DYNAMIC_PPP;
		case "pp": return DYNAMIC_PP;
		case "mp": return DYNAMIC_MP;
		case "mf": return DYNAMIC_MF;
		case "pf": return DYNAMIC_PF;
		case "ff": return DYNAMIC_FF;
		case "fff": return DYNAMIC_FFF;
		case "ffff": return DYNAMIC_FFFF;
		case "fffff": return DYNAMIC_FFFFF;
		case "ffffff": return DYNAMIC_FFFFFF;
		case "fp": return DYNAMIC_FP;
		case "fz": return DYNAMIC_FZ;
		case "sf": return DYNAMIC_SF;
		case "sfp": return DYNAMIC_SFP;
		case "sfpp": return DYNAMIC_SFPP;
		case "sfz": return DYNAMIC_SFZ;
		case "sfzp": return DYNAMIC_SFZP;
		case "sffz": return DYNAMIC_SFFZ;
		case "rf": return DYNAMIC_RF;
		case "rfz": return DYNAMIC_RFZ;
	}
	*ok = false;
	return DYNAMIC_P;
}

<* Width of a dynamic as drawn (one glyph, or letter by letter). *>
fn float dynamic_width(String t)
{
	bool ok;
	Sym g = dynamic_glyph(t, &ok);
	if (ok) return g.adv;
	float w = 0;
	for (sz i = 0; i < t.len; i++)
	{
		Sym l = dynamic_glyph(t[i:1], &ok);
		if (ok) w += l.adv;
	}
	return w;
}

fn void Engraver.draw_dynamic_text(&self, String t, float x, float base)
{
	bool ok;
	Sym g = dynamic_glyph(t, &ok);
	if (ok)
	{
		self.out.glyph(g, x, base);
		return;
	}
	for (sz i = 0; i < t.len; i++)
	{
		Sym l = dynamic_glyph(t[i:1], &ok);
		if (!ok) continue;
		self.out.glyph(l, x, base);
		x += l.adv;
	}
}

const float DYN_MID = 0.5; // a dynamic's vertical middle above its baseline (the x-height letters)

fn void Engraver.draw_dynamics(&self)
{
	Score* s = self.s;
	Engraving* out = self.out;
	List{RowItem} row;
	row.init(mem);
	defer row.free();
	for (int b = 0; b < out.measures.len(); b++)
	{
		MeasureBox* box = &out.measures[b];
		Measure* m = &s.measures[box.measure];
		foreach (i, &d : s.directions)
		{
			if (d.kind != DYNAMIC || d.tick < m.tick || d.tick >= m.tick + m.length) continue;
			// Centred on the notehead (MuseScore aligns a dynamic's middle with its note).
			float w = dynamic_width(d.text);
			float x = self.x_in(b, d.tick) + 0.65f - w / 2;
			row.push({ x, x + w, 0, (int)i, -1, d.staff, d.placement == 1 });
		}
		foreach (i, &sp : s.spans)
		{
			if ((sp.kind != CRESCENDO && sp.kind != DIMINUENDO) || sp.tick < m.tick || sp.tick >= m.tick + m.length) continue;
			int eb = self.box_of(b, sp.end, true);
			if (eb < 0) eb = b;
			float x0 = self.x_in(b, sp.tick);
			float x1 = self.x_in(eb, sp.end, true);
			row.push({ x0, x1, 0, -1, (int)i, sp.staff, sp.placement == 1 });
		}
	}
	sort::quicksort(row.array_view(), fn int(RowItem* a, RowItem* b) => a.x0 < b.x0 ? -1 : (a.x0 > b.x0 ? 1 : 0));
	// Hairpins start after a dynamic at their start and stop before one at their end.
	foreach (i, &h : row)
	{
		if (h.span < 0) continue;
		foreach (&d : row)
		{
			if (d.dir < 0 || d.staff != h.staff || d.above != h.above) continue;
			if (d.x0 <= h.x0 + 0.8f && d.x1 > h.x0 - 0.5f) h.x0 = math::max(h.x0, d.x1 + 0.4f);
			if (d.x0 < h.x1 + 0.5f && d.x0 >= h.x0) h.x1 = math::min(h.x1, d.x0 - 0.4f);
		}
		if (h.x1 < h.x0 + 1.0f) h.x1 = h.x0 + 1.0f;
	}
	// Each item's own height (MuseScore: a dynamic's baseline 2.3 below the staff, a hairpin's middle 2.45), then
	// chains of touching items share the outermost.
	foreach (&it : row)
	{
		int st = it.staff;
		bool dyn = it.span < 0;
		float half = dyn ? 1.0f : HAIRPIN_HEIGHT / 2;
		float off = dyn ? DYN_BASELINE - DYN_MID : HAIRPIN_BELOW;
		if (it.above)
		{
			it.mid = math::min(self.outside_top(st, it.x0, it.x1) - AUTOPLACE_GAP - half, self.staff_top(st) - off);
			continue;
		}
		it.mid = math::max(self.outside_bottom(st, it.x0, it.x1) + AUTOPLACE_GAP + half, self.staff_top(st) + 4 + off);
	}
	for (sz i = 0; i < row.len();)
	{
		sz j = i + 1;
		float x1 = row[i].x1;
		while (j < row.len() && row[j].staff == row[i].staff && row[j].above == row[i].above && row[j].x0 < x1 + 1.0f)
		{
			x1 = math::max(x1, row[j].x1);
			j++;
		}
		float mid = row[i].mid;
		for (sz k = i; k < j; k++) mid = row[i].above ? math::min(mid, row[k].mid) : math::max(mid, row[k].mid);
		for (sz k = i; k < j; k++) row[k].mid = mid;
		i = j;
	}
	foreach (&it : row)
	{
		out.cur_staff = it.staff;
		out.cur_voice = 0;
		if (it.dir >= 0)
		{
			Direction* d = &s.directions[it.dir];
			out.tag(DYNAMIC, it.dir);
			float base = it.mid + DYN_MID;
			self.draw_dynamic_text(d.text, it.x0, base);
			self.sky_add(it.staff, it.x0, it.x1, it.mid - 1.2f, it.mid + 1.0f);
			continue;
		}
		Span* sp = &s.spans[it.span];
		float h = HAIRPIN_HEIGHT / 2;
		bool cresc = sp.kind == CRESCENDO;
		float xa = it.x0;
		float xb = it.x1;
		float closed = cresc ? xa : xb;
		float open = cresc ? xb : xa;
		out.tag(HAIRPIN, it.span);
		out.bar(closed, it.mid, open, it.mid - h, HAIRPIN_THICKNESS);
		out.bar(closed, it.mid, open, it.mid + h, HAIRPIN_THICKNESS);
		self.sky_add(it.staff, xa, xb, it.mid - h, it.mid + h);
	}
}

// ---------------------------------------------------------------------------------------------
// Words and metronome marks

fn Sym met_sym(NoteType t)
{
	switch (t)
	{
		case WHOLE: return MET_WHOLE;
		case HALF: return MET_HALF;
		case EIGHTH: return MET_8TH;
		case N16TH: return MET_16TH;
		default: return MET_QUARTER;
	}
}

<* Width of a words or metronome direction as drawn, its text style and size. *>
fn float word_width(Direction* d, TextStyle* style, float* size)
{
	bool bold = d.tempo || (d.style & score::WORDS_BOLD);
	*style = bold ? TextStyle.BOLD : ((d.style & score::WORDS_ITALIC) ? TextStyle.ITALIC : TextStyle.ROMAN);
	*size = bold ? TEMPO_SIZE : WORDS_SIZE;
	if (d.kind == METRONOME)
	{
		*style = ROMAN;
		*size = TEMPO_SIZE;
		Sym g = met_sym(d.beat_unit);
		return g.adv * MET_NOTE_SCALE + (d.beat_dots ? 0.5f : 0) + text_width(string::tformat(" = %s", fmt_bpm(d.per_minute)), ROMAN, TEMPO_SIZE);
	}
	return text_width(d.text, *style, *size);
}

<* Words and metronome marks; those at one point of a staff follow each other on one line ("Allegro ♩ = 120"). *>
fn void Engraver.draw_words(&self)
{
	Score* s = self.s;
	Engraving* out = self.out;
	sz nd = s.directions.len();
	for (int b = 0; b < out.measures.len(); b++)
	{
		Measure* m = &s.measures[out.measures[b].measure];
		for (sz i = 0; i < nd; i++)
		{
			Direction* d = &s.directions[i];
			if (d.kind == DYNAMIC || d.tick < m.tick || d.tick >= m.tick + m.length) continue;
			// A group: this one and the next ones at the same point and staff (dynamics in between are skipped).
			bool first = true;
			for (sz j = i; j > 0; j--)
			{
				Direction* p = &s.directions[j - 1];
				if (p.tick != d.tick) break;
				if (p.kind != DYNAMIC && p.staff == d.staff && (p.placement == 2) == (d.placement == 2)) first = false;
			}
			if (!first) continue;
			float x = self.x_in(b, d.tick);
			float w = 0;
			float cap = 0;
			float desc = 0;
			for (sz j = i; j < nd && s.directions[j].tick == d.tick; j++)
			{
				Direction* e = &s.directions[j];
				if (e.kind == DYNAMIC || e.staff != d.staff || (e.placement == 2) != (d.placement == 2)) continue;
				TextStyle style;
				float size;
				w += word_width(e, &style, &size) + (w > 0 ? 0.6f : 0);
				cap = math::max(cap, TEXT_CAP_HEIGHT[style] * size + (e.kind == METRONOME ? 1.2f : 0));
				desc = math::max(desc, TEXT_DESCENT[style] * size);
			}
			int st = d.staff;
			bool above = d.placement != 2;
			float base = above ? self.outside_top(st, x, x + w) - AUTOPLACE_GAP - desc : self.outside_bottom(st, x, x + w) + AUTOPLACE_GAP + cap;
			out.cur_staff = st;
			out.cur_voice = 0;
			float cx = x;
			for (sz j = i; j < nd && s.directions[j].tick == d.tick; j++)
			{
				Direction* e = &s.directions[j];
				if (e.kind == DYNAMIC || e.staff != d.staff || (e.placement == 2) != (d.placement == 2)) continue;
				TextStyle style;
				float size;
				float ew = word_width(e, &style, &size);
				out.tag(e.kind == METRONOME ? What.METRONOME : What.WORDS, (int)j);
				if (e.kind == METRONOME)
				{
					Sym g = met_sym(e.beat_unit);
					out.glyph(g, cx, base, -1, MET_NOTE_SCALE);
					float tx = cx + g.adv * MET_NOTE_SCALE;
					if (e.beat_dots)
					{
						out.glyph(MET_DOT, tx + 0.15f, base, -1, MET_NOTE_SCALE);
						tx += 0.5f;
					}
					out.text(string::tformat(" = %s", fmt_bpm(e.per_minute)), tx, base, TEMPO_SIZE, ROMAN);
				}
				else
				{
					out.text(e.text, cx, base, size, style);
				}
				cx += ew + 0.6f;
			}
			self.sky_add(st, x, x + w, base - cap, base + desc);
		}
	}
}

fn String fmt_bpm(float v)
{
	if (math::abs(v - math::round(v)) < 0.01f) return string::tformat("%d", (int)math::round(v));
	return string::tformat("%.1f", v);
}

// ---------------------------------------------------------------------------------------------
// Pedal marks (D166)

struct PedalAtX
{
	int mark;  // index into Score.pedal_marks
	float x;
	PedalMarkKind kind;
	bool line;
	bool sign;
	char staff;
}

fn void Engraver.draw_pedals(&self)
{
	Score* s = self.s;
	Engraving* out = self.out;
	if (s.pedal_marks.len() == 0) return;
	// The marks in playing order with their x.
	List{PedalAtX} ev;
	ev.init(mem);
	defer ev.free();
	for (int b = 0; b < out.measures.len(); b++)
	{
		Measure* m = &s.measures[out.measures[b].measure];
		foreach (pi, &pm : s.pedal_marks)
		{
			// A mark written at the end of its measure (where the next one starts) stays in it.
			bool at_end = pm.tick == m.tick + m.length && pm.measure == out.measures[b].measure;
			bool inside = pm.tick >= m.tick && pm.tick < m.tick + m.length && !(pm.tick == m.tick && pm.measure != out.measures[b].measure && pm.measure >= 0 && pm.measure < out.measures[b].measure);
			if (!inside && !at_end) continue;
			ev.push({ (int)pi, self.x_in(b, pm.tick, at_end), pm.kind, pm.line, pm.sign, math::clamp(pm.staff, (char)1, (char)out.staves) });
		}
	}
	// Runs from a start to its stop, drawn on one height.
	for (sz i = 0; i < ev.len();)
	{
		if (ev[i].kind == STOP)
		{
			i++;
			continue;
		}
		sz j = i + 1;
		while (j < ev.len() && ev[j].kind == CHANGE) j++;
		bool closed = j < ev.len() && ev[j].kind == STOP;
		float x0 = ev[i].x - 0.4f;
		float x1 = closed ? ev[j].x : (j < ev.len() ? ev[j].x - 0.5f : out.width - 1);
		char st = ev[i].staff;
		// D166: the file's style; without one, "Ped." and a line.
		bool sign_only = ev[i].sign && !ev[i].line;
		bool line_only = ev[i].line && !ev[i].sign;
		Sym ped = PEDAL_PED;
		float top = self.outside_bottom(st, x0, x1 + 1) + AUTOPLACE_GAP;
		float base = top + ped.y1;      // baseline of "Ped." (it stands on it)
		float ly = base;                // the line runs along the bottom of the text
		out.cur_staff = st;
		out.cur_voice = 0;
		int run = ev[i].mark;
		out.tag(PEDAL, run);
		if (sign_only)
		{
			// Ped. at every press, ✱ at every release (a change: ✱ then Ped.).
			out.glyph(ped, x0, base);
			for (sz k = i + 1; k < j; k++)
			{
				out.tag(PEDAL_CHANGE, ev[k].mark);
				out.glyph(PEDAL_UP, ev[k].x - Sym.PEDAL_UP.width() - 0.2f, base);
				out.glyph(ped, ev[k].x, base);
			}
			out.tag(PEDAL_RELEASE, closed ? ev[j].mark : run);
			if (closed) out.glyph(PEDAL_UP, x1 - 0.2f, base);
		}
		else
		{
			// A line with a notch at each change and a hook up at the release; it starts with "Ped." (or, for a
			// plain bracket, a hook).
			float lx = x0;
			if (line_only)
			{
				out.bar(x0, ly - PEDAL_HOOK, x0, ly, PEDAL_LINE_THICKNESS);
			}
			else
			{
				out.glyph(ped, x0, base);
				lx = x0 + ped.width() + 0.3f;
			}
			for (sz k = i + 1; k < j; k++)
			{
				float cx = ev[k].x;
				out.tag(PEDAL, run);
				if (cx > lx + 0.4f) out.bar(lx, ly, cx - 0.4f, ly, PEDAL_LINE_THICKNESS);
				out.tag(PEDAL_CHANGE, ev[k].mark);
				out.bar(cx - 0.4f, ly, cx, ly - PEDAL_HOOK, PEDAL_LINE_THICKNESS);
				out.bar(cx, ly - PEDAL_HOOK, cx + 0.4f, ly, PEDAL_LINE_THICKNESS);
				lx = cx + 0.4f;
			}
			out.tag(PEDAL, run);
			if (x1 > lx) out.bar(lx, ly, x1, ly, PEDAL_LINE_THICKNESS);
			out.tag(PEDAL_RELEASE, closed ? ev[j].mark : run);
			if (closed) out.bar(x1, ly, x1, ly - PEDAL_HOOK, PEDAL_LINE_THICKNESS);
		}
		self.sky_add(st, x0, x1, top, base + 0.2f);
		i = closed ? j + 1 : j;
	}
}

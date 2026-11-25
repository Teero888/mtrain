// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The engraver's output (D09): positioned symbols for one long system (the horizontal scroll view, D125),
 in staff spaces with y pointing down; the top line of the first staff is y = 0. Independent of rendering,
 so layout can be snapshot-tested as text (D36).
*>
module mtrain::engrave;
import std::collections::list, std::math, std::sort;

enum ItemKind : char
{
	GLYPH, // a SMuFL glyph with its origin (baseline) at (x, y)
	BAR,   // a straight bar (stem, ledger line, barline, beam, bracket) from (x, y) to (x2, y2), thickness `thick`
	TIE,   // a tie/slur arc from (x, y) to (x2, y2) bulging by `bend` (negative = up)
	TEXT,  // text `text` (index into Engraving.texts) starting at x with its baseline at y, `thick` = font size (em)
	SLUR,  // a slur from (x, y) to (x2, y2): a cubic curve whose middle is `bend` from the line between the ends
}

struct Item
{
	ItemKind kind;
	Sym sym;
	float scale;   // GLYPH: size factor (1 = normal)
	float x, y;
	float x2, y2;
	float thick;
	float bend;
	int note;      // source note index for highlighting (-1 = none)
	int text;
	float min_x, max_x; // horizontal extent, for culling
	char staff;    // 1-based staff the item belongs to, 0 = the whole system (barlines, brace)
	char voice;    // voice of the notes/rests it belongs to, 0 = none
	TextStyle style; // TEXT: Edwin style (D150)
	bool turned;     // GLYPH: turned a quarter anticlockwise about (x, y) (arpeggio wiggles run upwards)
}

<* Vertical extent of an item. *>
fn void Item.vext(&self, float* y0, float* y1)
{
	switch (self.kind)
	{
		case GLYPH:
			if (self.turned)
			{
				*y0 = self.y - self.sym.x1 * self.scale;
				*y1 = self.y - self.sym.x0 * self.scale;
				return;
			}
			*y0 = self.y - self.sym.y1 * self.scale;
			*y1 = self.y - self.sym.y0 * self.scale;
		case BAR:
			*y0 = math::min(self.y, self.y2) - self.thick / 2;
			*y1 = math::max(self.y, self.y2) + self.thick / 2;
		case TIE:
		case SLUR:
			float mid = (self.y + self.y2) / 2 + self.bend;
			*y0 = math::min(math::min(self.y, self.y2), mid) - 0.1f;
			*y1 = math::max(math::max(self.y, self.y2), mid) + 0.1f;
		case TEXT:
			*y0 = self.y - TEXT_CAP_HEIGHT[self.style] * self.thick;
			*y1 = self.y + TEXT_DESCENT[self.style] * self.thick;
	}
}

<* Width of s in the text font (staff spaces for size in staff spaces); kerning is ignored. *>
fn float text_width(String s, TextStyle style, float size)
{
	float w = 0;
	foreach (c : s) w += c >= 32 && c < 127 ? TEXT_ADVANCE[style][(sz)c - 32] : 0.5f;
	return w * size;
}

<* One measure in playing order (repeats written out, D39). *>
struct MeasureBox
{
	int measure;    // index into Score.measures
	long play_tick; // start on the playback timeline
	long length;
	float x;        // left barline
	float content_x; // first column
	float w;
}

<* Playback tick -> x, for the playhead and for Wait mode. *>
struct Column
{
	long play_tick;
	float x;
}

<* Where a note was drawn (a note can appear several times when repeats are written out). *>
struct NoteHead
{
	int note;
	long play_tick;
	float x, y;
	Sym sym;      // the notehead glyph (for drawing it highlighted)
	float scale;  // 1, smaller for grace notes
}

struct Engraving
{
	List{Item} items;     // sorted by min_x
	List{String} texts;   // owned
	List{MeasureBox} measures;
	List{Column} columns; // sorted by play_tick
	List{NoteHead} heads;
	float width;
	float top, bottom;    // vertical extent of everything drawn
	float max_item_w;     // widest item (culling margin)
	float[4] staff_y;     // top line of each staff
	int staves;
	int cur_staff;        // staff and voice tags for items added next (set by the engraver)
	int cur_voice;
}

fn void Engraving.init(&self)
{
	*self = {};
	self.items.init(mem);
	self.texts.init(mem);
	self.measures.init(mem);
	self.columns.init(mem);
	self.heads.init(mem);
}

fn void Engraving.free(&self)
{
	self.items.free();
	foreach (t : self.texts) free(t);
	self.texts.free();
	self.measures.free();
	self.columns.free();
	self.heads.free();
}

fn int compare_items(Item* a, Item* b) @private => a.min_x < b.min_x ? -1 : (a.min_x > b.min_x ? 1 : 0);

<* Sorts the items for culling and computes the extents. Called once at the end of engraving. *>
fn void Engraving.finish(&self)
{
	self.top = 0;
	self.bottom = self.staff_y[self.staves - 1] + 4;
	self.max_item_w = 0;
	foreach (&it : self.items)
	{
		self.max_item_w = math::max(self.max_item_w, it.max_x - it.min_x);
		float y0;
		float y1;
		it.vext(&y0, &y1);
		self.top = math::min(self.top, y0);
		self.bottom = math::max(self.bottom, y1);
	}
	sort::quicksort(self.items.array_view(), &compare_items);
}

<*
 Autoplace (like MuseScore): the top-line distance staff 2 needs below staff 1 so that, in every 1-staff-space
 slice of the system, what hangs below staff 1 stays `clear` above what rises above staff 2.
*>
fn float Engraving.needed_staff_distance(&self, float clear)
{
	if (self.staves < 2 || self.width <= 0) return 0;
	int bins = (int)math::ceil(self.width) + 4;
	float[] low1 = mem::new_array(float, bins);   // lowest point of staff 1 per slice (relative to its top line)
	float[] high2 = mem::new_array(float, bins);  // highest point of staff 2 per slice (relative to its top line)
	defer { free(low1); free(high2); }
	for (int i = 0; i < bins; i++)
	{
		low1[i] = 4;
		high2[i] = 0;
	}
	foreach (&it : self.items)
	{
		if (it.staff != 1 && it.staff != 2) continue;
		float y0;
		float y1;
		it.vext(&y0, &y1);
		int b0 = math::clamp((int)math::floor(it.min_x), 0, bins - 1);
		int b1 = math::clamp((int)math::ceil(it.max_x), 0, bins - 1);
		for (int b = b0; b <= b1; b++)
		{
			if (it.staff == 1) { low1[b] = math::max(low1[b], y1 - self.staff_y[0]); }
			else { high2[b] = math::min(high2[b], y0 - self.staff_y[1]); }
		}
	}
	float need = 0;
	for (int b = 0; b < bins; b++) need = math::max(need, low1[b] - high2[b] + clear);
	return need;
}

<* Index of the first item that may reach x (items are sorted by min_x). *>
fn sz Engraving.first_visible(&self, float x)
{
	float from = x - self.max_item_w;
	sz lo = 0;
	sz hi = self.items.len();
	while (lo < hi)
	{
		sz mid = (lo + hi) / 2;
		if (self.items[mid].min_x < from) { lo = mid + 1; } else { hi = mid; }
	}
	return lo;
}

<* x of a playback tick, interpolated between columns. *>
fn float Engraving.x_at(&self, long play_tick)
{
	sz n = self.columns.len();
	if (n == 0) return 0;
	if (play_tick <= self.columns[0].play_tick) return self.columns[0].x;
	if (play_tick >= self.columns[n - 1].play_tick) return self.columns[n - 1].x;
	sz lo = 0;
	sz hi = n - 1;
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (self.columns[mid].play_tick <= play_tick) { lo = mid; } else { hi = mid; }
	}
	Column a = self.columns[lo];
	Column b = self.columns[hi];
	if (b.play_tick == a.play_tick) return a.x;
	return a.x + (b.x - a.x) * (float)(play_tick - a.play_tick) / (float)(b.play_tick - a.play_tick);
}

<* Playback tick at engraving x (the inverse of x_at), interpolated between columns. *>
fn long Engraving.tick_at_x(&self, float x)
{
	sz n = self.columns.len();
	if (n == 0) return 0;
	if (x <= self.columns[0].x) return self.columns[0].play_tick;
	if (x >= self.columns[n - 1].x) return self.columns[n - 1].play_tick;
	sz lo = 0;
	sz hi = n - 1;
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if (self.columns[mid].x <= x)
		{
			lo = mid;
		}
		else
		{
			hi = mid;
		}
	}
	Column a = self.columns[lo];
	Column b = self.columns[hi];
	if (b.x <= a.x) return a.play_tick;
	return a.play_tick + (long)((double)(b.play_tick - a.play_tick) * (double)(x - a.x) / (double)(b.x - a.x));
}

<* D36 layout snapshot: one line per item, positions rounded to 1/100 staff space. *>
fn String Engraving.dump(&self, Allocator allocator)
{
	DString d;
	d.init(allocator);
	d.appendf("width %.2f top %.2f bottom %.2f measures %d columns %d\n", self.width, self.top, self.bottom,
	          self.measures.len(), self.columns.len());
	foreach (m : self.measures) d.appendf("measure %d tick %d x %.2f w %.2f\n", m.measure, m.play_tick, m.x, m.w);
	foreach (&it : self.items)
	{
		switch (it.kind)
		{
			case GLYPH: d.appendf("glyph %s %.2f %.2f%s%s\n", it.sym, it.x, it.y, it.scale != 1 ? string::tformat(" x%.2f", it.scale) : "",
			                      it.turned ? " turned" : "");
			case BAR: d.appendf("bar %.2f %.2f %.2f %.2f %.2f\n", it.x, it.y, it.x2, it.y2, it.thick);
			case TIE: d.appendf("tie %.2f %.2f %.2f %.2f %.2f\n", it.x, it.y, it.x2, it.y2, it.bend);
			case SLUR: d.appendf("slur %.2f %.2f %.2f %.2f %.2f\n", it.x, it.y, it.x2, it.y2, it.bend);
			case TEXT: d.appendf("text \"%s\" %s %.2f %.2f %.2f\n", self.texts[it.text], it.style, it.x, it.y, it.thick);
		}
	}
	return d.str_view();
}

// ---------------------------------------------------------------------------------------------
// Builders

fn void Engraving.glyph(&self, Sym s, float x, float y, int note = -1, float scale = 1)
{
	self.items.push({ .kind = GLYPH, .sym = s, .scale = scale, .x = x, .y = y, .note = note,
	                  .min_x = x + s.x0 * scale, .max_x = x + s.x1 * scale, .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice });
}

<* A glyph turned a quarter anticlockwise about (x, y). *>
fn void Engraving.glyph_turned(&self, Sym s, float x, float y, float scale = 1)
{
	self.items.push({ .kind = GLYPH, .sym = s, .scale = scale, .x = x, .y = y, .note = -1, .turned = true,
	                  .min_x = x - s.y1 * scale, .max_x = x - s.y0 * scale, .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice });
}

fn void Engraving.slur(&self, float x, float y, float x2, float y2, float bend)
{
	self.items.push({ .kind = SLUR, .x = x, .y = y, .x2 = x2, .y2 = y2, .bend = bend, .note = -1,
	                  .min_x = math::min(x, x2), .max_x = math::max(x, x2), .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice });
}

fn void Engraving.bar(&self, float x, float y, float x2, float y2, float thick, int note = -1)
{
	self.items.push({ .kind = BAR, .x = x, .y = y, .x2 = x2, .y2 = y2, .thick = thick, .note = note,
	                  .min_x = math::min(x, x2) - thick, .max_x = math::max(x, x2) + thick, .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice });
}

fn void Engraving.tie(&self, float x, float y, float x2, float y2, float bend)
{
	self.items.push({ .kind = TIE, .x = x, .y = y, .x2 = x2, .y2 = y2, .bend = bend, .note = -1,
	                  .min_x = math::min(x, x2), .max_x = math::max(x, x2), .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice });
}

<* Text with its baseline at y; returns its width. *>
fn float Engraving.text(&self, String s, float x, float y, float size, TextStyle style)
{
	float w = text_width(s, style, size);
	self.texts.push(s.copy(mem));
	self.items.push({ .kind = TEXT, .x = x, .y = y, .thick = size, .text = (int)self.texts.len() - 1, .note = -1,
	                  .min_x = x, .max_x = x + w, .staff = (char)self.cur_staff, .voice = (char)self.cur_voice,
	                  .style = style });
	return w;
}

fn float Sym.width(self) => self.x1 - self.x0;

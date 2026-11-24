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
	TEXT,  // text `text` (index into Engraving.texts) at (x, y) = top-left, `thick` = font size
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
		float y0 = math::min(it.y, it.kind == GLYPH || it.kind == TEXT ? it.y : it.y2);
		float y1 = math::max(it.y, it.kind == GLYPH || it.kind == TEXT ? it.y : it.y2);
		if (it.kind == GLYPH)
		{
			y0 = it.y - it.sym.y1 * it.scale;
			y1 = it.y - it.sym.y0 * it.scale;
		}
		self.top = math::min(self.top, y0);
		self.bottom = math::max(self.bottom, y1);
	}
	sort::quicksort(self.items.array_view(), &compare_items);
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
			case GLYPH: d.appendf("glyph %s %.2f %.2f%s\n", it.sym, it.x, it.y, it.scale != 1 ? string::tformat(" x%.2f", it.scale) : "");
			case BAR: d.appendf("bar %.2f %.2f %.2f %.2f %.2f\n", it.x, it.y, it.x2, it.y2, it.thick);
			case TIE: d.appendf("tie %.2f %.2f %.2f %.2f %.2f\n", it.x, it.y, it.x2, it.y2, it.bend);
			case TEXT: d.appendf("text \"%s\" %.2f %.2f %.2f\n", self.texts[it.text], it.x, it.y, it.thick);
		}
	}
	return d.str_view();
}

// ---------------------------------------------------------------------------------------------
// Builders

fn void Engraving.glyph(&self, Sym s, float x, float y, int note = -1, float scale = 1)
{
	self.items.push({ .kind = GLYPH, .sym = s, .scale = scale, .x = x, .y = y, .note = note,
	                  .min_x = x + s.x0 * scale, .max_x = x + s.x1 * scale });
}

fn void Engraving.bar(&self, float x, float y, float x2, float y2, float thick, int note = -1)
{
	self.items.push({ .kind = BAR, .x = x, .y = y, .x2 = x2, .y2 = y2, .thick = thick, .note = note,
	                  .min_x = math::min(x, x2) - thick, .max_x = math::max(x, x2) + thick });
}

fn void Engraving.tie(&self, float x, float y, float x2, float y2, float bend)
{
	self.items.push({ .kind = TIE, .x = x, .y = y, .x2 = x2, .y2 = y2, .bend = bend, .note = -1,
	                  .min_x = math::min(x, x2), .max_x = math::max(x, x2) });
}

fn void Engraving.text(&self, String s, float x, float y, float size, float approx_w)
{
	self.texts.push(s.copy(mem));
	self.items.push({ .kind = TEXT, .x = x, .y = y, .thick = size, .text = (int)self.texts.len() - 1, .note = -1,
	                  .min_x = x, .max_x = x + approx_w });
}

fn float Sym.width(self) => self.x1 - self.x0;

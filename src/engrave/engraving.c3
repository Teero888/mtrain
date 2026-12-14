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

<*
 D186: what an engraved item is, for the symbol info (D178). `Item.ref` says what it belongs to: an index into
 Score.measures, notes, rests, slurs, directions, spans or pedal_marks, as noted per group (-1 = nothing).
*>
enum What : char (String key)
{
	NONE { "none" },
	// The system (ref -1)
	BRACE { "brace" },
	SYSTEM_LINE { "system_line" },
	// Measures (ref: Score.measures; a clef's sign comes from its glyph, its staff from the item)
	CLEF { "clef" },
	KEY_SIG { "key_sig" },
	TIME_SIG { "time_sig" },
	BARLINE { "barline" },
	REPEAT_START { "repeat_start" },
	REPEAT_END { "repeat_end" },
	VOLTA { "volta" },
	SEGNO { "segno" },
	CODA { "coda" },
	JUMP { "jump" },
	BAR_NUMBER { "bar_number" },
	// Notes (ref: Score.notes; stems, flags, beams, ledger lines and tuplets: the chord's first note)
	NOTEHEAD { "notehead" },
	ACCIDENTAL { "accidental" },
	DOT { "dot" },
	STEM { "stem" },
	FLAG { "flag" },
	BEAM { "beam" },
	LEDGER_LINE { "ledger_line" },
	TIE { "tie" },
	TUPLET { "tuplet" },
	GRACE_SLASH { "grace_slash" },
	ARTICULATION { "articulation" },
	ORNAMENT { "ornament" },
	ORNAMENT_ACCIDENTAL { "ornament_accidental" },
	ARPEGGIO { "arpeggio" },
	TREMOLO { "tremolo" },
	FINGERING { "fingering" },
	// Rests (ref: Score.rests)
	REST { "rest" },
	REST_DOT { "rest_dot" },
	REST_FERMATA { "rest_fermata" },
	// Slurs (ref: Score.slurs)
	SLUR { "slur" },
	// Directions (ref: Score.directions)
	DYNAMIC { "dynamic" },
	WORDS { "words" },
	METRONOME { "metronome" },
	// Lines (ref: Score.spans)
	HAIRPIN { "hairpin" },
	OTTAVA { "ottava" },
	TRILL_LINE { "trill_line" },
	// Pedal marks (ref: Score.pedal_marks, the press that starts the run)
	PEDAL { "pedal" },
	PEDAL_CHANGE { "pedal_change" },
	PEDAL_RELEASE { "pedal_release" },
}

struct Item
{
	ItemKind kind;
	What what;     // D186: what it is and what it belongs to (`ref`), for the symbol info
	int ref;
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
	What cur_what;        // D186: what the items added next are, and what they belong to
	int cur_ref;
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
fn float Engraving.x_at(&self, long play_tick) => self.x_at_pos((double)play_tick);

<* The same between two ticks: what moves has to use this, as a file may have as few as 1 or 2 ticks a quarter. *>
fn float Engraving.x_at_pos(&self, double play_tick)
{
	sz n = self.columns.len();
	if (n == 0) return 0;
	if (play_tick <= (double)self.columns[0].play_tick) return self.columns[0].x;
	if (play_tick >= (double)self.columns[n - 1].play_tick) return self.columns[n - 1].x;
	sz lo = 0;
	sz hi = n - 1;
	while (hi - lo > 1)
	{
		sz mid = (lo + hi) / 2;
		if ((double)self.columns[mid].play_tick <= play_tick) { lo = mid; } else { hi = mid; }
	}
	Column a = self.columns[lo];
	Column b = self.columns[hi];
	if (b.play_tick == a.play_tick) return a.x;
	return a.x + (b.x - a.x) * (float)((play_tick - (double)a.play_tick) / (double)(b.play_tick - a.play_tick));
}

<*
 D392: how far right of its column's x (its noteheads' left edge) a note's middle is. The playhead goes through the
 middle of the noteheads, so a note played when the line is on it is on time, however fast the sheet moves there.
*>
fn float head_middle() => Sym.NOTEHEAD_BLACK.width() / 2;

<* D392: where the playhead is at a playback tick (fractional, so it glides). *>
fn float Engraving.playhead_x(&self, double play_tick) => self.x_at_pos(play_tick) + head_middle();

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
			case GLYPH: d.appendf("glyph %s %.2f %.2f%s%s", it.sym, it.x, it.y, it.scale != 1 ? string::tformat(" x%.2f", it.scale) : "",
			                      it.turned ? " turned" : "");
			case BAR: d.appendf("bar %.2f %.2f %.2f %.2f %.2f", it.x, it.y, it.x2, it.y2, it.thick);
			case TIE: d.appendf("tie %.2f %.2f %.2f %.2f %.2f", it.x, it.y, it.x2, it.y2, it.bend);
			case SLUR: d.appendf("slur %.2f %.2f %.2f %.2f %.2f", it.x, it.y, it.x2, it.y2, it.bend);
			case TEXT: d.appendf("text \"%s\" %s %.2f %.2f %.2f", self.texts[it.text], it.style, it.x, it.y, it.thick);
		}
		d.appendf(" {%s %d}\n", it.what.key, it.ref); // D186
	}
	return d.str_view();
}

// ---------------------------------------------------------------------------------------------
// Builders

<* D186: what the items added from now on are and what they belong to. *>
fn void Engraving.tag(&self, What what, int ref = -1)
{
	self.cur_what = what;
	self.cur_ref = ref;
}

fn void Engraving.glyph(&self, Sym s, float x, float y, int note = -1, float scale = 1)
{
	self.items.push({ .kind = GLYPH, .sym = s, .scale = scale, .x = x, .y = y, .note = note,
	                  .min_x = x + s.x0 * scale, .max_x = x + s.x1 * scale, .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice, .what = self.cur_what, .ref = self.cur_ref });
}

<* A glyph turned a quarter anticlockwise about (x, y). *>
fn void Engraving.glyph_turned(&self, Sym s, float x, float y, float scale = 1)
{
	self.items.push({ .kind = GLYPH, .sym = s, .scale = scale, .x = x, .y = y, .note = -1, .turned = true,
	                  .min_x = x - s.y1 * scale, .max_x = x - s.y0 * scale, .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice, .what = self.cur_what, .ref = self.cur_ref });
}

fn void Engraving.slur(&self, float x, float y, float x2, float y2, float bend)
{
	self.items.push({ .kind = SLUR, .x = x, .y = y, .x2 = x2, .y2 = y2, .bend = bend, .note = -1,
	                  .min_x = math::min(x, x2), .max_x = math::max(x, x2), .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice, .what = self.cur_what, .ref = self.cur_ref });
}

fn void Engraving.bar(&self, float x, float y, float x2, float y2, float thick, int note = -1)
{
	self.items.push({ .kind = BAR, .x = x, .y = y, .x2 = x2, .y2 = y2, .thick = thick, .note = note,
	                  .min_x = math::min(x, x2) - thick, .max_x = math::max(x, x2) + thick, .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice, .what = self.cur_what, .ref = self.cur_ref });
}

fn void Engraving.tie(&self, float x, float y, float x2, float y2, float bend)
{
	self.items.push({ .kind = TIE, .x = x, .y = y, .x2 = x2, .y2 = y2, .bend = bend, .note = -1,
	                  .min_x = math::min(x, x2), .max_x = math::max(x, x2), .staff = (char)self.cur_staff,
	                  .voice = (char)self.cur_voice, .what = self.cur_what, .ref = self.cur_ref });
}

<* Text with its baseline at y; returns its width. *>
fn float Engraving.text(&self, String s, float x, float y, float size, TextStyle style)
{
	float w = text_width(s, style, size);
	self.texts.push(s.copy(mem));
	self.items.push({ .kind = TEXT, .x = x, .y = y, .thick = size, .text = (int)self.texts.len() - 1, .note = -1,
	                  .min_x = x, .max_x = x + w, .staff = (char)self.cur_staff, .voice = (char)self.cur_voice,
	                  .style = style, .what = self.cur_what, .ref = self.cur_ref });
	return w;
}

fn float Sym.width(self) => self.x1 - self.x0;

// ---------------------------------------------------------------------------------------------
// Symbol hit test (D186)

const float CURVE_SAMPLES = 24;

<* Distance from (px, py) to the segment (ax, ay)-(bx, by). *>
fn float segment_distance(float px, float py, float ax, float ay, float bx, float by)
{
	float dx = bx - ax;
	float dy = by - ay;
	float len2 = dx * dx + dy * dy;
	float t = len2 > 0 ? math::clamp(((px - ax) * dx + (py - ay) * dy) / len2, 0.0f, 1.0f) : 0;
	float ex = ax + t * dx - px;
	float ey = ay + t * dy - py;
	return math::sqrt(ex * ex + ey * ey);
}

<* Distance from (px, py) to a box (0 inside). *>
fn float box_distance(float px, float py, float x0, float y0, float x1, float y1)
{
	float dx = math::max(math::max(x0 - px, px - x1), 0.0f);
	float dy = math::max(math::max(y0 - py, py - y1), 0.0f);
	return math::sqrt(dx * dx + dy * dy);
}

<* How far (x, y) is from what the item draws (staff spaces, 0 on it), and the size of its box for ties. *>
fn float Item.distance(&self, float x, float y, float* area)
{
	float y0;
	float y1;
	self.vext(&y0, &y1);
	*area = (self.max_x - self.min_x) * (y1 - y0);
	switch (self.kind)
	{
		case BAR:
			return math::max(segment_distance(x, y, self.x, self.y, self.x2, self.y2) - self.thick / 2, 0.0f);
		case TIE:
		case SLUR:
			// Both curves are the line between the ends lifted by 4 t (1 - t) bend (see draw_tie / draw_slur).
			float best = 1e9;
			float px = self.x;
			float py = self.y;
			for (int i = 1; i <= (int)CURVE_SAMPLES; i++)
			{
				float t = (float)i / CURVE_SAMPLES;
				float qx = self.x + (self.x2 - self.x) * t;
				float qy = self.y + (self.y2 - self.y) * t + 4 * t * (1 - t) * self.bend;
				best = math::min(best, segment_distance(x, y, px, py, qx, qy));
				px = qx;
				py = qy;
			}
			return math::max(best - 0.1f, 0.0f);
		default:
			return box_distance(x, y, self.min_x, y0, self.max_x, y1);
	}
}

<*
 The tagged item at (x, y) (staff spaces) within `reach`, or -1: the nearest one. Among items the point is on,
 symbols (glyphs, text) before lines (a notehead before the ledger line or slur through it), then the smallest.
*>
fn int Engraving.item_at(&self, float x, float y, float reach)
{
	int best = -1;
	float best_d = 1e9;
	float best_area = 1e9;
	bool best_line = true;
	for (sz i = self.first_visible(x - reach); i < self.items.len(); i++)
	{
		Item* it = &self.items[i];
		if (it.min_x > x + reach) break;
		if (it.what == NONE || it.max_x < x - reach) continue;
		float area;
		float d = it.distance(x, y, &area);
		if (d > reach) continue;
		bool line = it.kind != GLYPH && it.kind != TEXT;
		// On several items: symbols before lines, then the smallest; otherwise the nearest.
		bool better;
		if (d < 0.001f && best_d < 0.001f)
		{
			better = line != best_line ? !line : area <= best_area;
		}
		else
		{
			better = d < best_d - 0.001f || (d <= best_d + 0.001f && area <= best_area);
		}
		if (better)
		{
			best = (int)i;
			best_d = d;
			best_area = area;
			best_line = line;
		}
	}
	return best;
}

const float SYMBOL_GAP = 1.5; // the parts of one symbol (dashes of a line, digits) are at most this far apart

<*
 The items that make up the symbol of item `hit`: the same kind of thing belonging to the same reference, in a
 chain of parts that follow each other closely (a repeated passage draws the same note again further on).
*>
fn void Engraving.symbol_items(&self, sz hit, List{sz}* result)
{
	result.clear();
	Item* h = &self.items[hit];
	result.push(hit);
	if (h.what == NONE || (h.ref < 0 && h.what != BRACE && h.what != SYSTEM_LINE)) return;
	float x0 = h.min_x;
	float x1 = h.max_x;
	// Grow the chain to both sides until no further part touches it.
	bool grew = true;
	while (grew)
	{
		grew = false;
		for (sz i = self.first_visible(x0 - SYMBOL_GAP); i < self.items.len(); i++)
		{
			Item* it = &self.items[i];
			if (it.min_x > x1 + SYMBOL_GAP) break;
			if (it.what != h.what || it.ref != h.ref || (it.staff != h.staff && !same_symbol_any_staff(h.what))) continue;
			if (it.max_x < x0 - SYMBOL_GAP) continue;
			bool known = false;
			foreach (k : *result) if (k == i) known = true;
			if (known) continue;
			result.push(i);
			if (it.min_x < x0 || it.max_x > x1) grew = true;
			x0 = math::min(x0, it.min_x);
			x1 = math::max(x1, it.max_x);
		}
	}
}

<* Symbols that are one thing over all staves (a key signature is drawn on each staff but read once). *>
fn bool same_symbol_any_staff(What w)
{
	switch (w)
	{
		case KEY_SIG: case TIME_SIG: case BARLINE: case REPEAT_START: case REPEAT_END: case BRACE: case SYSTEM_LINE:
		case ARPEGGIO: case SLUR: case BEAM: case STEM:
			return true;
		default:
			return false;
	}
}

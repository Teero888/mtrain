// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Marks that belong to a chord (D33, placed like MuseScore's defaults, D143): articulations next to the notes
 (on the notehead side; with several voices on the stem side), fingering outside them, ornaments and fermatas
 outside the staff; single-note tremolo strokes on the stem; arpeggios and two-note tremolos per column.
*>
module mtrain::engrave;
import mtrain::score;
import std::math;

const float ARTIC_GAP = 0.3;       // notehead or stem end to the first articulation, and between articulations
const float STAFF_MARK_GAP = 0.6;  // ornaments and fermatas keep at least this far outside the staff
const float FINGER_SIZE = 1.6;     // fingering (Edwin roman, MuseScore's 8 pt)
const float ORN_ACC_SCALE = 0.6;   // accidentals printed with ornaments

<* Where a note was drawn (for slurs, drawn once everything else is). *>
struct NotePos
{
	int note;
	int box;
	float x;       // left edge of its notehead
	float y;
	float head_w;
	char staff;
	char voice;
	bool up;
	bool stemless;
	bool grace;
	float stem_x;
	float stem_tip;
	float top;     // highest and lowest notehead of its chord
	float bottom;
	float scale;
	bool multi;    // its staff has several voices in its measure
}

<* A trill sign, for the wavy line that may follow it. *>
struct TrillOcc
{
	int note;
	int box;
	float x;  // right edge of the sign
	float y;  // middle of the sign
	char staff;
}

struct ArpOcc
{
	int chord;
}

fn void Engraver.note_positions(&self, Chord* c, int box)
{
	float top = self.ni[c.start].y;
	float bottom = self.ni[(sz)(c.start + c.count - 1)].y;
	for (int k = 0; k < c.count; k++)
	{
		NoteInfo* inf = &self.ni[(sz)(c.start + k)];
		float hx = c.x + (inf.disp > 0 ? c.head_w - STEM_THICKNESS : (inf.disp < 0 ? -(c.head_w - STEM_THICKNESS) : 0));
		self.occ.push({ .note = self.cn[(sz)(c.start + k)], .box = box, .x = hx, .y = inf.y, .head_w = c.head_w,
		                .staff = c.staff, .voice = c.voice, .up = c.up, .stemless = c.stemless, .grace = c.grace,
		                .stem_x = c.stem_x, .stem_tip = c.stem_tip, .top = top, .bottom = bottom, .scale = c.scale,
		                .multi = self.multi[math::clamp((int)c.staff, 1, 4) - 1] });
	}
}

<* A glyph of an "Above"/"Below" pair: drawn with its inner edge at y_edge, centred on cx; returns its outer edge. *>
fn float Engraver.stack_glyph(&self, Sym above, Sym below, bool up, float cx, float y_edge, int note)
{
	Sym g = up ? above : below;
	float w = g.x1 - g.x0;
	float x = cx - w / 2 - g.x0;
	// SMuFL: "Above" glyphs stand on their baseline, "Below" glyphs hang from it.
	self.out.tag(ARTICULATION, note);
	self.out.glyph(g, x, y_edge, note);
	return up ? y_edge - g.y1 : y_edge - g.y0;
}

<* Staccato-like marks inside the staff sit in a space, never on a line. *>
fn float Engraver.in_space(&self, int staff, float centre, bool up)
{
	float top = self.staff_top(staff);
	float rel = centre - top;
	if (rel < -0.25f || rel > 4.25f) return centre;
	float sp = math::floor(rel) + 0.5f; // the space at or above
	if (up)
	{
		if (sp > rel + 0.01f) sp -= 1;
	}
	else
	{
		if (sp < rel - 0.01f) sp += 1;
	}
	return top + sp;
}

<*
 A mark placed outside the chord's other marks and outside slurs once everything else is laid out (lines.c3):
 accents, ornaments (with their accidentals) and fermatas.
*>
struct OuterMark
{
	Sym sym;
	float cx;         // centre
	char staff;
	char voice;
	bool above;
	float edge;       // the chord's (or rest's) edge on that side, after the marks next to it
	bool outside;     // ornaments and fermatas stay outside the staff
	int note;
	int box;
	What what;            // D186: ARTICULATION, ORNAMENT or REST_FERMATA
	int ref;              // the note (or rest) it belongs to
	Accidental acc_above; // ornaments: accidental for the upper / lower note
	Accidental acc_below;
	bool trill;
}

fn void Engraver.chord_marks(&self, Chord* c)
{
	Score* s = self.s;
	Engraving* out = self.out;
	out.cur_staff = c.staff;
	out.cur_voice = c.voice;
	uint arts = 0;
	uint orns = 0;
	int note = self.cn[c.start];
	Accidental acc_above = NONE;
	Accidental acc_below = NONE;
	for (int k = 0; k < c.count; k++)
	{
		Note* n = &s.notes[self.cn[(sz)(c.start + k)]];
		arts |= n.articulations;
		orns |= n.ornaments;
		if (n.orn_acc_above != NONE) acc_above = n.orn_acc_above;
		if (n.orn_acc_below != NONE) acc_below = n.orn_acc_below;
	}
	int si = math::clamp((int)c.staff, 1, 4) - 1;
	bool multi = self.multi[si];
	float top_note = self.ni[c.start].y;
	float bot_note = self.ni[(sz)(c.start + c.count - 1)].y;
	float head_cx = c.x + c.head_w / 2;
	// The chord's edge on each side: past the stem end on the stem side.
	float edge_up = c.up && !c.stemless ? math::min(c.stem_tip, top_note - 0.5f) : top_note - 0.5f;
	float edge_down = !c.up && !c.stemless ? math::max(c.stem_tip, bot_note + 0.5f) : bot_note + 0.5f;
	// Side of the articulations: the notehead side; with several voices the stem side.
	bool up = multi ? c.up || c.stemless : (c.stemless || !c.up);
	bool on_stem = !c.stemless && (up == c.up);
	float cx = on_stem ? c.stem_x : head_cx;
	float edge = up ? edge_up : edge_down;
	float d = up ? -1 : 1;
	edge += d * ARTIC_GAP * 0.5f;
	// Next to the notes: staccato / staccatissimo, then tenuto.
	if (arts & (score::ART_STACCATO | score::ART_STACCATISSIMO))
	{
		bool tiss = (arts & score::ART_STACCATISSIMO) != 0;
		Sym g = tiss ? (up ? STACCATISSIMO_ABOVE : STACCATISSIMO_BELOW) : (up ? STACCATO_ABOVE : STACCATO_BELOW);
		float h = g.y1 - g.y0;
		float centre = edge + d * (ARTIC_GAP * 0.5f + h / 2);
		if (!tiss) centre = self.in_space(c.staff, centre, up);
		float base = centre - d * h / 2;
		edge = self.stack_glyph(tiss ? STACCATISSIMO_ABOVE : STACCATO_ABOVE, tiss ? STACCATISSIMO_BELOW : STACCATO_BELOW,
		                        up, cx, base, note);
		edge += d * ARTIC_GAP * 0.5f;
	}
	if (arts & score::ART_TENUTO)
	{
		Sym g = up ? TENUTO_ABOVE : TENUTO_BELOW;
		float h = g.y1 - g.y0;
		float centre = self.in_space(c.staff, edge + d * (ARTIC_GAP * 0.5f + h / 2), up);
		edge = self.stack_glyph(TENUTO_ABOVE, TENUTO_BELOW, up, cx, centre - d * h / 2, note) + d * ARTIC_GAP * 0.5f;
	}
	if (up) { edge_up = edge; } else { edge_down = edge; }
	// Fingering (D168): stacked next to the notes, above (the lowest staff of a grand staff: below).
	if (!self.opt.hide_fingering)
	{
		bool fup = multi ? c.up : !(self.out.staves > 1 && c.staff == self.out.staves);
		float fe = fup ? edge_up - 0.2f : edge_down + 0.2f;
		float th = TEXT_CAP_HEIGHT[TextStyle.ROMAN] * FINGER_SIZE;
		bool fingered = false;
		// Above: the highest note's finger on top; below: the lowest note's at the bottom.
		for (int q = 0; q < c.count; q++)
		{
			int k = fup ? c.count - 1 - q : q;
			Note* n = &s.notes[self.cn[(sz)(c.start + k)]];
			if (!n.fingering) continue;
			out.tag(FINGERING, self.cn[(sz)(c.start + k)]);
			String t = string::tformat("%d", n.fingering);
			float tw = text_width(t, ROMAN, FINGER_SIZE);
			float base = fup ? fe - 0.15f : fe + 0.15f + th;
			out.text(t, head_cx - tw / 2, base, FINGER_SIZE, ROMAN);
			fe = fup ? base - th : base;
			fingered = true;
		}
		if (fingered)
		{
			if (fup) { edge_up = fe; } else { edge_down = fe; }
		}
	}
	// Accents, then ornaments, then fermatas: placed later, outside slurs (lines.c3).
	int box = (int)self.out.measures.len() - 1;
	OuterMark proto = { .staff = c.staff, .voice = c.voice, .note = note, .box = box, .what = ARTICULATION, .ref = note };
	if (arts & (score::ART_ACCENT | score::ART_STRESS))
	{
		OuterMark om = proto;
		om.above = up;
		om.sym = (arts & score::ART_ACCENT) ? (up ? ACCENT_ABOVE : ACCENT_BELOW) : (up ? STRESS_ABOVE : STRESS_BELOW);
		om.cx = cx;
		om.edge = up ? edge_up : edge_down;
		self.outer.push(om);
	}
	if (arts & score::ART_MARCATO)
	{
		// Above (below for a lower voice), on the stem or notehead.
		bool mup = !multi || c.up;
		OuterMark om = proto;
		om.above = mup;
		om.sym = mup ? MARCATO_ABOVE : MARCATO_BELOW;
		om.cx = mup == c.up && !c.stemless ? c.stem_x : head_cx;
		om.edge = mup ? edge_up : edge_down;
		self.outer.push(om);
	}
	bool oup = !multi || c.up || c.stemless;
	Sym orn = (Sym)0;
	bool has_orn = true;
	if (orns & score::ORN_TRILL) { orn = TRILL; }
	else if (orns & (score::ORN_TURN | score::ORN_DELAYED_TURN)) { orn = TURN; }
	else if (orns & (score::ORN_INVERTED_TURN | score::ORN_INVERTED_DELAYED_TURN)) { orn = TURN_INVERTED; }
	else if (orns & score::ORN_INVERTED_MORDENT) { orn = MORDENT_UPPER; }
	else if (orns & score::ORN_MORDENT) { orn = MORDENT_LOWER; }
	else { has_orn = false; }
	if (has_orn)
	{
		OuterMark om = proto;
		om.above = oup;
		om.sym = orn;
		om.what = ORNAMENT;
		om.cx = head_cx;
		om.edge = oup ? edge_up : edge_down;
		om.outside = true;
		om.acc_above = acc_above;
		om.acc_below = acc_below;
		om.trill = orn == TRILL;
		if (orns & (score::ORN_DELAYED_TURN | score::ORN_INVERTED_DELAYED_TURN))
		{
			// Between this note and the next column.
			float next = (sz)(c.col + 1) < self.cols.len() ? self.cols[(sz)(c.col + 1)].x : c.x + c.head_w + 3;
			om.cx = (c.x + c.head_w + next) / 2;
		}
		self.outer.push(om);
	}
	if (arts & score::ART_FERMATA)
	{
		OuterMark om = proto;
		om.above = oup;
		om.sym = oup ? FERMATA_ABOVE : FERMATA_BELOW;
		om.cx = head_cx;
		om.edge = oup ? edge_up : edge_down;
		om.outside = true;
		self.outer.push(om);
	}
	// Single-note tremolo: strokes on the stem (above or below a stemless note).
	Note* first = &s.notes[note];
	if (first.tremolo && first.tremolo_type == 0)
	{
		Sym g = tremolo_sym(first.tremolo);
		float ty;
		float tx;
		if (c.stemless)
		{
			tx = head_cx;
			ty = top_note - 1.6f - (g.y1 - g.y0) / 2;
		}
		else
		{
			tx = c.stem_x;
			float near = c.up ? top_note - 0.5f : bot_note + 0.5f;
			ty = (near + c.stem_tip) / 2;
			if (c.group >= 0) ty = near + (c.stem_tip - near) * 0.4f;
		}
		out.tag(TREMOLO, note);
		out.glyph(g, tx, ty, note);
	}
}

fn Sym tremolo_sym(int strokes)
{
	switch (strokes)
	{
		case 1: return TREMOLO_1;
		case 2: return TREMOLO_2;
		case 3: return TREMOLO_3;
		default: return TREMOLO_4;
	}
}

<* Arpeggios (one wiggle over the chords it joins, across staves when the file links them) and two-note tremolos. *>
fn void Engraver.column_marks(&self, int ci, long play_tick)
{
	Score* s = self.s;
	Engraving* out = self.out;
	Col* col = &self.cols[ci];
	foreach (i, &c : self.chords)
	{
		if (c.grace || c.col != ci || !c.arpeggio) continue;
		// The first chord of a linked group draws it.
		bool first = true;
		for (sz j = 0; j < i; j++)
		{
			Chord* d = &self.chords[j];
			if (!d.grace && d.col == ci && d.arpeggio && c.arp_number && d.arp_number == c.arp_number) first = false;
		}
		if (!first) continue;
		float top = self.ni[c.start].y;
		float bottom = self.ni[(sz)(c.start + c.count - 1)].y;
		char staff = c.staff;
		uint bits = c.arpeggio;
		foreach (&d : self.chords)
		{
			if (d.grace || d.col != ci || !d.arpeggio || &d == &c || !c.arp_number || d.arp_number != c.arp_number) continue;
			top = math::min(top, self.ni[d.start].y);
			bottom = math::max(bottom, self.ni[(sz)(d.start + d.count - 1)].y);
			if (d.staff != staff) staff = 0;
			bits |= d.arpeggio;
		}
		top -= 0.5f;
		bottom += 0.5f;
		out.cur_staff = staff;
		out.cur_voice = c.voice;
		out.tag(ARPEGGIO, self.cn[c.start]);
		float xc = col.x - col.left + ARPEGGIO_W / 2 - 0.15f;
		if (bits & score::ORN_NON_ARPEGGIO && !(bits & score::ORN_ARPEGGIO))
		{
			out.bar(xc, top, xc, bottom, BRACKET_THICKNESS);
			out.bar(xc, top, xc + 0.45f, top, BRACKET_THICKNESS);
			out.bar(xc, bottom, xc + 0.45f, bottom, BRACKET_THICKNESS);
			continue;
		}
		// Wiggle segments turned upright, from the bottom up (an arrow at the end it rolls to).
		Sym seg = WIGGLE_ARPEGGIO;
		float px = xc + (seg.y1 + seg.y0) / 2;
		float step = 0.88f;
		int n = math::max(1, (int)math::ceil((bottom - top) / step));
		float y = top + (float)n * step;
		for (int k = 0; k < n; k++)
		{
			Sym g = seg;
			if (k == n - 1 && (bits & score::ORN_ARPEGGIO_UP)) g = WIGGLE_ARPEGGIO_UP_ARROW;
			if (k == 0 && (bits & score::ORN_ARPEGGIO_DOWN)) g = WIGGLE_ARPEGGIO_DOWN_ARROW;
			out.glyph_turned(g, px, y);
			y -= step;
		}
	}
	// Two-note tremolos: strokes between the two notes (the second is the next chord of the voice).
	foreach (i, &c : self.chords)
	{
		if (c.grace || c.col != ci) continue;
		Note* a = &s.notes[self.cn[c.start]];
		if (a.tremolo_type != 1) continue;
		Chord* b = null;
		for (sz j = i + 1; j < self.chords.len(); j++)
		{
			Chord* d = &self.chords[j];
			if (d.grace || d.voice != c.voice || d.col < 0) continue;
			if (s.notes[self.cn[d.start]].tremolo_type == 2) b = d;
			break;
		}
		if (!b) continue;
		out.cur_staff = c.staff;
		out.cur_voice = c.voice;
		out.tag(TREMOLO, self.cn[c.start]);
		float ya = (self.ni[c.start].y + self.ni[(sz)(c.start + c.count - 1)].y) / 2;
		float yb = (self.ni[b.start].y + self.ni[(sz)(b.start + b.count - 1)].y) / 2;
		float xa;
		float xb;
		if (c.stemless || b.stemless)
		{
			xa = c.x + c.head_w + 0.4f;
			xb = b.x - 0.4f;
		}
		else
		{
			// Between the stems, on the stem side, not touching half-note stems.
			bool open = c.type == HALF || c.type == WHOLE;
			xa = c.stem_x + (open ? 0.3f : 0);
			xb = b.stem_x - (open ? 0.3f : 0);
			float dir = c.up ? -1 : 1;
			ya = (ya + c.stem_tip) / 2 + dir * 0.5f;
			yb = (yb + b.stem_tip) / 2 + dir * 0.5f;
		}
		float rise = math::clamp(yb - ya, -1.0f, 1.0f);
		float mid = (ya + yb) / 2;
		int strokes = math::max((int)a.tremolo, 1);
		float step = BEAM_THICKNESS + BEAM_SPACING;
		for (int k = 0; k < strokes; k++)
		{
			float off = ((float)k - (float)(strokes - 1) / 2) * step;
			out.bar(xa, mid - rise / 2 + off, xb, mid + rise / 2 + off, BEAM_THICKNESS, self.cn[c.start]);
		}
	}
	(void)play_tick;
}

<* A fermata over (or, for a lower voice, under) a rest (placed with the other outer marks). *>
fn void Engraver.rest_fermata(&self, RestItem* r, float rx)
{
	int si = math::clamp((int)r.staff, 1, 4) - 1;
	bool up = !self.multi[si] || r.voice == 1 || r.voice == 5;
	OuterMark om = { .sym = up ? FERMATA_ABOVE : FERMATA_BELOW, .cx = rx + (r.sym.x0 + r.sym.x1) / 2, .staff = r.staff,
	                 .voice = r.voice, .above = up, .edge = up ? r.y - r.sym.y1 : r.y - r.sym.y0, .outside = true,
	                 .note = -1, .box = (int)self.out.measures.len() - 1, .what = REST_FERMATA, .ref = r.rest };
	self.outer.push(om);
}

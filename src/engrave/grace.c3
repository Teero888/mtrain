// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Grace notes (D33): small notes (GRACE_SCALE) in front of their main note, or after it (grace notes at the end of
 a voice in a measure). They take room in front of their column (after what sticks out left of it, like
 accidentals and arpeggios), or on its right.
*>
module mtrain::engrave;
import mtrain::score;
import std::math;

<* Width of a grace chord and what sticks out left of it (accidentals); sets its notes' accidentals. *>
fn void Engraver.grace_chord_width(&self, Chord* c)
{
	Score* s = self.s;
	float sc = c.scale;
	c.head_w = notehead(c.type).width() * sc;
	float acc = 0;
	for (int k = 0; k < c.count; k++)
	{
		NoteInfo* inf = &self.ni[(sz)(c.start + k)];
		Note* n = &s.notes[self.cn[(sz)(c.start + k)]];
		inf.disp = 0;
		inf.has_acc = false;
		Accidental a = s.has_accidentals ? n.accidental : NONE;
		if (a == NONE) continue;
		inf.has_acc = true;
		inf.acc = accidental_sym(a);
		inf.cautionary = false;
		float w = (inf.acc.width() + ACC_GAP) * sc;
		inf.acc_x = -w;
		acc = math::max(acc, w);
	}
	float right = c.head_w;
	if (c.flags > 0 && c.group < 0 && c.up && !c.stemless) right = c.head_w + 0.75f * sc;
	c.gl = acc;
	c.gw = acc + right;
}

<* Room for grace notes before and after each column (Col.grace / Col.after). *>
fn void Engraver.grace_room(&self)
{
	foreach (&c : self.chords) if (c.grace) self.grace_chord_width(c);
	foreach (ci, &col : self.cols)
	{
		foreach (i, &c : self.chords)
		{
			if (!c.grace || c.col != ci) continue;
			// First chord of its group (staff, voice, before/after): the group's total width.
			bool first = true;
			for (sz j = 0; j < i; j++)
			{
				Chord* d = &self.chords[j];
				if (d.grace && d.col == ci && d.staff == c.staff && d.voice == c.voice && d.grace_after == c.grace_after) first = false;
			}
			if (!first) continue;
			float w = 0;
			int n = 0;
			foreach (&d : self.chords)
			{
				if (!d.grace || d.col != ci || d.staff != c.staff || d.voice != c.voice || d.grace_after != c.grace_after) continue;
				w += d.gw;
				n++;
			}
			w += (float)(n - 1) * GRACE_GAP + GRACE_MAIN_GAP;
			if (c.grace_after)
			{
				col.after = math::max(col.after, w);
			}
			else
			{
				col.grace = math::max(col.grace, w);
			}
		}
		col.right += col.after;
	}
}

<* x of every grace chord, once the columns are spaced. *>
fn void Engraver.place_graces(&self)
{
	foreach (ci, &col : self.cols)
	{
		foreach (i, &c : self.chords)
		{
			if (!c.grace || c.col != ci) continue;
			bool first = true;
			for (sz j = 0; j < i; j++)
			{
				Chord* d = &self.chords[j];
				if (d.grace && d.col == ci && d.staff == c.staff && d.voice == c.voice && d.grace_after == c.grace_after) first = false;
			}
			if (!first) continue;
			float w = 0;
			int n = 0;
			foreach (&d : self.chords)
			{
				if (!d.grace || d.col != ci || d.staff != c.staff || d.voice != c.voice || d.grace_after != c.grace_after) continue;
				w += d.gw;
				n++;
			}
			w += (float)(n - 1) * GRACE_GAP;
			float x = c.grace_after ? col.x + col.right - col.after + GRACE_MAIN_GAP : col.x - col.left - GRACE_MAIN_GAP - w;
			foreach (&d : self.chords)
			{
				if (!d.grace || d.col != ci || d.staff != c.staff || d.voice != c.voice || d.grace_after != c.grace_after) continue;
				d.x = x + d.gl;
				x += d.gw + GRACE_GAP;
			}
		}
	}
}

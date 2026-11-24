// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx;
import std::io;

<* Visual test for step (b): Nunito at several sizes and weights, music symbols (Leland, D148) on a staff. *>
fn void draw_text_test(Renderer* r, Fonts* fonts)
{
	r.rect_gradient({ 0, 0, r.view_w, r.view_h }, gfx::rgba(34, 28, 58), gfx::rgba(12, 12, 20));
	Color white = gfx::rgba(255, 255, 255);
	Color pink = gfx::rgba(255, 102, 170);
	float y = 24;
	r.text(&fonts.bold, "mtrain: SDF text test", 32, y, 44, white);
	y += 60;
	float[6] sizes = { 12, 16, 20, 28, 40, 64 };
	foreach (s : sizes)
	{
		r.text(&fonts.regular, string::tformat("%d px  The quick brown fox jumps over the lazy dog 0123456789", (int)s), 32, y, s, white);
		y += fonts.regular.line_height(s);
	}
	r.text(&fonts.semibold, "SemiBold: Hungarian Rhapsody No. 2 · Lento a capriccio", 32, y + 4, 24, pink);
	y += 40;
	r.text(&fonts.regular, "Umlaute & Unicode: äöü ß é ñ – „Grüße“ ♪", 32, y, 24, white);
	y += 36;
	// D117 fallbacks: Noto Sans Symbols (arrows, notes), Symbols 2 (checks, triangles), installed fonts (CJK).
	r.text(&fonts.regular, "Fallbacks: ← ↑ → ↓ ♪ ♫ · ✓ ✗ ▶ ◀ ★ · ピアノ練習 钢琴 · Kerning: AV To LT", 32, y, 24, white);
	y += 80; // the treble clef reaches well above the staff

	// A five-line staff with SMuFL symbols. SMuFL: 1 em = 4 staff spaces.
	float em = 96;
	float space = em / 4;
	float x0 = 32;
	float base = y + 3 * space + 20; // y of the bottom staff line
	for (int i = 0; i < 5; i++)
	{
		r.rect({ x0, base - i * space - 0.8f, 1100, 1.6f }, white);
	}
	float x = x0 + 12;
	// The G clef sits on the 2nd line from the bottom.
	x += r.glyph(&fonts.music, 0xE050, x, base - space, em, white) + 16;          // gClef
	x += r.glyph(&fonts.music, 0xE262, x, base - 4 * space, em, white) + 4;       // accidentalSharp (F5)
	x += r.glyph(&fonts.music, 0xE262, x, base - 2.5f * space, em, white) + 24;   // accidentalSharp (C5)
	x += r.glyph(&fonts.music, 0xE084, x, base - 3 * space, em, white);           // timeSig4
	r.glyph(&fonts.music, 0xE084, x - fonts.music.factor(em) * 0, base - space, em, white);
	x += 60;
	uint[8] heads = { 0xE0A2, 0xE0A3, 0xE0A4, 0xE0A4, 0xE0A4, 0xE0A3, 0xE0A4, 0xE0A2 };
	float[8] steps = { 0, 1, 2, 3, 4, 5, 6, 7 };
	for (int i = 0; i < 8; i++)
	{
		// Steps upwards from E4 (bottom line), half a space each.
		r.glyph(&fonts.music, heads[i], x, base - steps[i] * space * 0.5f, em, white);
		x += 70;
	}
	r.glyph(&fonts.music, 0xE4E5, x, base - 2 * space, em, white);  // restQuarter
	x += 50;
	r.glyph(&fonts.music, 0xE260, x, base - 1.5f * space, em, white); // accidentalFlat
	x += 30;
	r.glyph(&fonts.music, 0xE0A4, x, base - 1.5f * space, em, white);
	x += 60;
	r.rect({ x, base - 4 * space, 2, 4 * space }, white); // barline
	r.text(&fonts.regular, string::tformat("atlas glyphs: %d / %d / %d / %d", fonts.regular.glyphs.len(),
		fonts.semibold.glyphs.len(), fonts.bold.glyphs.len(), fonts.music.glyphs.len()), 32, r.view_h - 40, 16,
		gfx::rgba(180, 180, 200));
}

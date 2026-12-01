// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::fit_left_test;
import mtrain::app, mtrain::gfx;

<* Settings' folder rows: a long path keeps as much of its end as fits after "…", and a short one stays whole. *>
fn void fit_left_keeps_the_end() @test
{
	gfx::headless = true;
	GlyphAtlas atlas;
	atlas.init();
	defer atlas.destroy();
	Font f;
	f.load("Nunito-Regular", "resources/fonts/Nunito-Regular.ttf", &atlas)!!;
	defer f.destroy();
	String p = "/home/someone/.local/share/mtrain/profiles/1/pieces/übung-nr-3";
	assert(app::fit_left(&f, p, 14, 1000) == p);
	foreach (width : (float[3]){ 60, 120, 200 })
	{
		String t = app::fit_left(&f, p, 14, width);
		assert(f.measure(t, 14) <= width, "%s is too wide for %f", t, width);
		assert(t.starts_with("…") && p.ends_with(t[3..]), "%s", t);
		// One character more would not fit.
		sz start = p.len - (t.len - 3);
		sz before = start - 1;
		while ((p[before] & 0xC0) == 0x80) before--;
		assert(f.measure(string::tformat("…%s", p[before..]), 14) > width, "%s could be longer", t);
	}
	assert(app::fit_left(&f, p, 14, 1) == "…");
}

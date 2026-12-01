// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx_test;
import mtrain::gfx, mtrain::gfx::png, std::compression::deflate, std::io, std::io::path;

fn void color_hex_roundtrip() @test
{
	Color c = gfx::parse_hex("#ff66aa")!!;
	assert(c.r == 0xff && c.g == 0x66 && c.b == 0xaa && c.a == 255);
	Color d = gfx::parse_hex("10203040")!!;
	assert(d.r == 0x10 && d.g == 0x20 && d.b == 0x30 && d.a == 0x40);
	String s = d.to_hex(tmem);
	assert(s == "#10203040", "got %s", s);
	assert(@catch(gfx::parse_hex("#12345")));
	assert(@catch(gfx::parse_hex("#gg0000")));
}

fn bool near(char a, char b) => (int)a - (int)b <= 1 && (int)b - (int)a <= 1;

<* D188: the picker's HSV conversion goes there and back. *>
fn void color_hsv_roundtrip() @test
{
	Color red = gfx::hsv(0, 1, 1);
	assert(red.r == 255 && red.g == 0 && red.b == 0 && red.a == 255);
	Color half = gfx::hsv(240, 1, 0.5f, 0.5f);
	assert(half.r == 0 && half.g == 0 && half.b == 128 && half.a == 128, "%d %d %d %d", half.r, half.g, half.b, half.a);
	foreach (c : (Color[*]){ gfx::rgba(255, 102, 170), gfx::rgba(102, 204, 255), gfx::rgba(36, 30, 60), gfx::rgba(120, 220, 140) })
	{
		float h;
		float s;
		float v;
		c.to_hsv(&h, &s, &v);
		Color b = gfx::hsv(h, s, v);
		assert(near(b.r, c.r) && near(b.g, c.g) && near(b.b, c.b),
		       "%s -> %s", c.to_hex(tmem), b.to_hex(tmem));
	}
	float h = 123;
	float s;
	float v;
	gfx::rgba(128, 128, 128).to_hsv(&h, &s, &v);
	assert(h == 123 && s == 0, "a grey keeps the hue it had");
	assert(gfx::rgba(0, 0, 0, 120).fade(0.5f).a == 60);
}

fn void color_mix_and_pack() @test
{
	Color a = gfx::rgba(0, 0, 0, 0);
	Color b = gfx::rgba(200, 100, 50, 250);
	Color m = a.mix(b, 0.5f);
	assert(m.r == 100 && m.g == 50 && m.b == 25 && m.a == 125);
	assert(a.mix(b, 2.0f).r == 200); // t is clamped
	assert(gfx::rgba(1, 2, 3, 4).pack() == 0x04030201);
}

fn void rect_intersect() @test
{
	Rect r = gfx::rect(0, 0, 10, 10).intersect(gfx::rect(5, 5, 10, 10));
	assert(r.x == 5 && r.y == 5 && r.w == 5 && r.h == 5);
	Rect none = gfx::rect(0, 0, 10, 10).intersect(gfx::rect(20, 20, 5, 5));
	assert(none.w == 0 && none.h == 0);
	assert(gfx::rect(0, 0, 10, 10).contains(9.9f, 0));
	assert(!gfx::rect(0, 0, 10, 10).contains(10, 0));
}

fn void utf8_decoding() @test
{
	String s = "aä€𝄞";
	sz i = 0;
	assert(gfx::next_codepoint(s, &i) == 'a');
	assert(gfx::next_codepoint(s, &i) == 0xE4);
	assert(gfx::next_codepoint(s, &i) == 0x20AC);
	assert(gfx::next_codepoint(s, &i) == 0x1D11E);
	assert(i == s.len);
	char[2] bad = { 0xFF, 'x' };
	i = 0;
	assert(gfx::next_codepoint((String)&bad, &i) == 0xFFFD);
	assert(gfx::next_codepoint((String)&bad, &i) == 'x');
}

fn uint be32(char[] b) => (uint)b[0] << 24 | (uint)b[1] << 16 | (uint)b[2] << 8 | (uint)b[3];

fn void png_encode_roundtrip() @test
{
	char[2 * 3 * 4] px;
	foreach (i, &p : px) *p = (char)(i * 7);
	char[] data = png::encode_rgba(tmem, 2, 3, &px)!!;
	char[8] sig = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n' };
	assert(data[:8] == sig[..]);
	assert((String)data[12:4] == "IHDR");
	assert(be32(data[16:4]) == 2 && be32(data[20:4]) == 3);
	// IDAT follows IHDR (8 + 4+4+13+4 bytes in).
	sz pos = 8 + 25;
	uint idat_len = be32(data[pos:4]);
	assert((String)data[pos + 4:4] == "IDAT");
	char[] z = data[pos + 8 : idat_len];
	// Skip the 2-byte zlib header and 4-byte Adler-32 trailer, inflate the raw deflate stream.
	char[] raw = deflate::decompress(tmem, z[2 : z.len - 6])!!;
	assert(raw.len == 3 * (1 + 2 * 4));
	for (int y = 0; y < 3; y++)
	{
		assert(raw[y * 9] == 0); // filter type None
		assert(raw[y * 9 + 1 : 8] == px[y * 8 : 8]);
	}
}

fn void nunito_is_kerned() @test
{
	// D116: Nunito kerns through GPOS pair adjustments, which stb_truetype 1.28 reads (AV = -55/1000 em).
	gfx::headless = true;
	GlyphAtlas atlas;
	atlas.init();
	defer atlas.destroy();
	Font f;
	f.load("Nunito-Regular", "resources/fonts/Nunito-Regular.ttf", &atlas)!!;
	defer f.destroy();
	float size = 100;
	float av = f.measure("AV", size);
	float apart = f.measure("A", size) + f.measure("V", size);
	float d = av - (apart - 5.5f);
	assert(d < 0.01f && d > -0.01f, "AV %f vs A + V %f", av, apart);
	assert(f.measure("To", size) < f.measure("T", size) + f.measure("o", size), "To is tightened");
	// The second time comes from the kerning cache, with the same result.
	assert(f.measure("AV", size) == av);
	// Caret placement uses the same kerned positions: the boundary after "A" in "AV" is at A's advance.
	assert(f.index_at("AV", size, f.measure("A", size) - 1) == 1);
}

struct FallbackFonts
{
	GlyphAtlas atlas;
	Font nunito;
	Font symbols;
	Font symbols2;
	FontChain chain;
}

fn void FallbackFonts.init(&self, bool use_system, String cache_dir = "")
{
	gfx::headless = true;
	self.atlas.init();
	self.nunito.load("Nunito-Regular", "resources/fonts/Nunito-Regular.ttf", &self.atlas)!!;
	self.symbols.load("NotoSansSymbols", "resources/fonts/NotoSansSymbols-Regular.ttf", &self.atlas)!!;
	self.symbols2.load("NotoSansSymbols2", "resources/fonts/NotoSansSymbols2-Regular.ttf", &self.atlas)!!;
	self.chain.init(&self.atlas, cache_dir, use_system);
	self.chain.bundled.push(&self.symbols);
	self.chain.bundled.push(&self.symbols2);
	self.nunito.chain = &self.chain;
}

fn void FallbackFonts.destroy(&self)
{
	self.chain.destroy();
	self.nunito.destroy();
	self.symbols.destroy();
	self.symbols2.destroy();
	self.atlas.destroy();
}

fn void bundled_fallback_fonts() @test
{
	FallbackFonts ff;
	ff.init(false);
	defer ff.destroy();
	Font* n = &ff.nunito;
	assert(n.glyph('A').owner == n);
	assert(n.glyph(0x2190).owner == &ff.symbols, "D117: arrows from Noto Sans Symbols");
	assert(n.glyph(0x266A).owner == &ff.symbols, "and music notes");
	assert(n.glyph(0x2713).owner == &ff.symbols2, "check marks from Noto Sans Symbols 2");
	assert(n.glyph(0x2190).w > 0 && n.glyph(0x2190).advance > 0, "the borrowed glyph was rendered");
	// No kerning across fonts: "A" + arrow is exactly the sum of both advances.
	float size = 100;
	float sum = n.measure("A", size) + n.measure("←", size);
	float d = n.measure("A←", size) - sum;
	assert(d < 0.01f && d > -0.01f, "%f", d);
	// Nothing has it and system fonts are off: the font's own 'missing' box.
	Glyph* hira = n.glyph(0x3042);
	assert(hira.owner == n && hira.index == 0);
}

fn void borrowed_glyphs_stay_out_of_the_cache() @test
{
	String dir = "build/test-tmp/glyph-cache";
	if (file::is_dir(dir)) (void)path::rmtree(path::tnew(dir)!!);
	FallbackFonts ff;
	ff.init(false);
	ff.nunito.glyph('A');
	ff.nunito.glyph(0x2190);
	ff.nunito.save_cache(dir)!!;
	ff.symbols.save_cache(dir)!!;
	ff.destroy();
	FallbackFonts again;
	again.init(false);
	defer again.destroy();
	assert(again.nunito.load_cache(dir)!! == 1, "only Nunito's own glyph");
	assert(again.symbols.load_cache(dir)!! == 1, "the arrow is cached by the font it came from");
	assert(again.nunito.glyph(0x2190).owner == &again.symbols);
}

fn void installed_fonts_through_fontconfig() @test
{
	FallbackFonts ff;
	ff.init(true);
	defer ff.destroy();
	Glyph* g = ff.nunito.glyph(0x3042); // あ: no bundled font has it
	if (g.owner == &ff.nunito)
	{
		io::printn("no installed font with U+3042 found; skipping");
		return;
	}
	assert(g.owner.name.starts_with("sys-") && g.w > 0, "rendered from %s", g.owner.name);
	assert(ff.chain.system.len() == 1);
	assert(ff.nunito.glyph(0x3044).owner == g.owner, "い comes from the same, already loaded font");
	assert(ff.chain.system.len() == 1);
}

<* Tall big-variant glyphs mixed with small ones: small glyphs reuse the rows of their size. *>
fn void atlas_packs_mixed_heights() @test
{
	gfx::headless = true;
	GlyphAtlas* a = mem::new(GlyphAtlas);
	defer { a.destroy(); free(a); }
	a.init();
	char[] bmp = mem::new_array(char, 300 * 1100);
	defer free(bmp);
	// 11 tall glyphs (a brace at 4x) between 2000 text-sized ones: about 55 % of the atlas area.
	for (int i = 0; i < 2011; i++)
	{
		bool tall = i % 200 == 0;
		int w = tall ? 260 : 40 + i % 23;
		int h = tall ? 1050 : 50 + i % 17;
		assert(@ok(a.add(w, h, bmp.ptr)), "glyph %d didn't fit (%d shelves, next row at %d)", i, a.shelf_count, a.next_y);
	}
	assert(a.next_y < gfx::ATLAS_SIZE * 3 / 4, "rows used: %d of %d", a.next_y, gfx::ATLAS_SIZE);
}

fn void midi_that_keeps_the_monitor_on() @test
{
	assert(gfx::is_player_activity(NOTE_ON) && gfx::is_player_activity(CONTROL) && gfx::is_player_activity(PITCH_BEND));
	assert(!gfx::is_player_activity(SYSEX), "devices may send SysEx on their own");
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx_test;
import mtrain::gfx, mtrain::gfx::png, std::compression::deflate;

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
	// Caret placement uses the same kerned positions: the boundary after "A" in "AV" is at A's advance.
	assert(f.index_at("AV", size, f.measure("A", size) - 1) == 1);
}

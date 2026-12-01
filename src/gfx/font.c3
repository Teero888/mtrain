// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Signed-distance-field text (D06, D78): glyphs are rendered with stb_truetype on first use into a shared
 single-channel atlas and cached on disk (~/.cache/mtrain/glyphs) so later startups skip the SDF work.
 Characters a font lacks come from its fallback chain (D117): bundled symbol fonts, then installed fonts.
*>
module mtrain::gfx;
import std::io, std::collections::map, std::collections::list, std::hash::fnv64a, std::math, std::core::string::conv, libc;
import mtrain::store::paths;

// csrc/font_shim.c
alias MtFont = void;
extern fn MtFont* mt_font_load(char* data, int len, int index);
extern fn CInt mt_fc_find(uint codepoint, char* path, CInt path_len, CInt* index);
extern fn void mt_font_free(MtFont* f);
extern fn float mt_font_scale_for_em(MtFont* f, float pixels);
extern fn void mt_font_vmetrics(MtFont* f, int* ascent, int* descent, int* line_gap);
extern fn int mt_font_glyph_index(MtFont* f, int codepoint);
extern fn void mt_font_glyph_hmetrics(MtFont* f, int glyph, int* advance, int* lsb);
extern fn int mt_font_kern(MtFont* f, int g1, int g2);
extern fn char* mt_font_glyph_sdf(MtFont* f, float scale, int glyph, int padding, char onedge, float dist_scale,
                                  int* w, int* h, int* xoff, int* yoff);
extern fn void mt_font_free_bitmap(char* bitmap);

const int SDF_BASE_PX = 64;   // D78: glyphs rasterised at 64 px per em
const int SDF_PADDING = 8;    // D78: 8 px spread
const char SDF_ONEDGE = 128;
// Glyphs drawn larger than SDF_BIG_ABOVE device pixels per em use a second distance field rasterised at
// SDF_BIG_FACTOR times the resolution, cached under the codepoint with BIG_GLYPH set. Without it, thin parts of
// big symbols (the tip of a grand staff brace) break up when the 64 px field is magnified.
const uint BIG_GLYPH = 0x8000_0000;
const int SDF_BIG_FACTOR = 4;
const float SDF_BIG_ABOVE = 1.5f * SDF_BASE_PX;
const float SDF_DIST_SCALE = 128.0f / SDF_PADDING;
const int ATLAS_SIZE = 4096;   // 16 MB: room for the big variants of a whole piece's symbols at HiDPI
const int MAX_SHELVES = 512;
const uint CACHE_MAGIC = 0x46445353; // "SSDF"
// 2: own SDF generator (csrc/font_shim.c); 3: big variants (BIG_GLYPH); 4: glyphs lost to a full atlas are
// never saved (version 3 caches could hold them as blank); 5: distances only to the outline's real boundary (no specks
// where contours overlap).
const uint CACHE_VERSION = 5;

faultdef FONT_LOAD_FAILED, ATLAS_FULL, BAD_CACHE;

<* A row of the atlas: glyphs up to its height go side by side. *>
struct Shelf
{
	int y;
	int h;
	int x;   // next free column
}

<* Shelf-packed single-channel texture shared by all fonts. *>
struct GlyphAtlas
{
	uint tex;
	Shelf[MAX_SHELVES] shelves;
	int shelf_count;
	int next_y;    // where the next shelf starts
	char[] pixels; // CPU mirror (used to write the disk cache)
}

fn void GlyphAtlas.init(&self)
{
	*self = {};
	self.pixels = mem::new_array(char, (sz)ATLAS_SIZE * ATLAS_SIZE);
	self.tex = create_texture(ATLAS_SIZE, ATLAS_SIZE, R8, self.pixels.ptr);
}

fn void GlyphAtlas.destroy(&self)
{
	delete_texture(self.tex);
	free(self.pixels);
}

<*
 Reserves a w*h slot (with 1 px gap) and uploads the bitmap. Returns the slot position. The glyph goes into the
 lowest existing shelf it fits (so tall big-variant glyphs don't waste the rows of small ones); a new shelf,
 a little taller than the glyph, only when none fits.
*>
fn int[2]? GlyphAtlas.add(&self, int w, int h, char* bitmap)
{
	if (w + 1 > ATLAS_SIZE || h + 1 > ATLAS_SIZE) return ATLAS_FULL~;
	int best = -1;
	for (int i = 0; i < self.shelf_count; i++)
	{
		Shelf* s = &self.shelves[i];
		if (h + 1 > s.h || s.x + w + 1 > ATLAS_SIZE) continue;
		if (s.h > (h + 1) * 2 && h > 8) continue; // don't put a glyph into a shelf twice its height
		if (best < 0 || s.h < self.shelves[best].h) best = i;
	}
	if (best < 0)
	{
		int sh = h + 1 + (h + 1) / 8; // a little headroom for similar glyphs
		if (self.next_y + h + 1 > ATLAS_SIZE || self.shelf_count == MAX_SHELVES) return ATLAS_FULL~;
		sh = math::min(sh, ATLAS_SIZE - self.next_y);
		self.shelves[self.shelf_count] = { self.next_y, sh, 0 };
		best = self.shelf_count++;
		self.next_y += sh;
	}
	Shelf* s = &self.shelves[best];
	int x = s.x;
	int y = s.y;
	s.x += w + 1;
	for (int row = 0; row < h; row++)
	{
		sz dst = (sz)(y + row) * ATLAS_SIZE + x;
		self.pixels[dst : w] = bitmap[(sz)row * w : w];
	}
	update_texture_r8(self.tex, x, y, w, h, bitmap);
	return { x, y };
}

struct Glyph
{
	Font* owner;   // the font it was rendered from (a fallback font for borrowed glyphs; not stored in caches)
	int index;     // glyph index in that font (0 = missing)
	float advance; // at SDF_BASE_PX
	int xoff, yoff, w, h; // bitmap offset from the pen on the baseline and size, at SDF_BASE_PX (0 size = blank;
	                      // big variants: at SDF_BIG_FACTOR * SDF_BASE_PX)
	int ax, ay;    // atlas position
	bool lost;     // it didn't fit into the atlas: not drawn, and never saved to the disk cache
}

struct KernSlot
{
	ulong key; // the kerns key with KERN_SLOT_USED set (0: empty)
	float kern;
}
const ulong KERN_SLOT_USED = 1UL << 63;
const usz KERN_SLOTS = 2048;

struct Font
{
	String name;
	char[] data;
	MtFont* handle;
	float base_scale; // font units -> SDF_BASE_PX pixels
	int ascent, descent, line_gap; // font units
	ulong data_hash;
	GlyphAtlas* atlas;
	HashMap{uint, Glyph} glyphs;
	HashMap{ulong, float} kerns; // (first glyph << 32 | second) -> kerning at SDF_BASE_PX (the GPOS lookup is slow)
	KernSlot[] kern_slots;       // a direct-mapped cache in front of kerns (text is measured and drawn every frame)
	Glyph[] ascii;               // 128 copies of the ASCII glyphs (owner null: not looked up yet), without the hash map
	bool cache_dirty;
	FontChain* chain; // fallbacks for characters this font lacks (null = none)
}

<* Loads a font file; face selects the font inside a collection (.ttc). *>
fn void? Font.load(&self, String name, String file_path, GlyphAtlas* atlas, int face = 0)
{
	*self = {};
	self.name = name.copy(mem);
	self.data = file::load(mem, file_path)!;
	self.handle = mt_font_load(self.data.ptr, (int)self.data.len, face);
	if (!self.handle)
	{
		free(self.data);
		return FONT_LOAD_FAILED~;
	}
	self.base_scale = mt_font_scale_for_em(self.handle, SDF_BASE_PX);
	mt_font_vmetrics(self.handle, &self.ascent, &self.descent, &self.line_gap);
	self.data_hash = fnv64a::hash(self.data);
	self.atlas = atlas;
	self.glyphs.init(mem);
	self.kerns.init(mem);
	self.kern_slots = mem::new_array(KernSlot, KERN_SLOTS);
	self.ascii = mem::new_array(Glyph, 128);
}

fn void Font.destroy(&self)
{
	self.glyphs.free();
	self.kerns.free();
	free(self.kern_slots);
	free(self.ascii);
	mt_font_free(self.handle);
	free(self.data);
	free(self.name);
}

<* Pixel scale factor relative to the atlas resolution for a font size (em) in logical units. *>
fn float Font.factor(&self, float size) @inline => size / SDF_BASE_PX;
fn float Font.ascender(&self, float size) => self.ascent * self.base_scale * self.factor(size);
fn float Font.descender(&self, float size) => self.descent * self.base_scale * self.factor(size); // negative
fn float Font.line_height(&self, float size) => (float)(self.ascent - self.descent + self.line_gap) * self.base_scale * self.factor(size);

fn bool Font.has(&self, uint codepoint) => mt_font_glyph_index(self.handle, (int)codepoint) != 0;

<*
 Finds or rasterises a glyph; a character the font lacks is borrowed from the fallback chain if possible.
 With BIG_GLYPH set in codepoint, the high-resolution variant (own glyphs only).
*>
fn Glyph* Font.glyph(&self, uint codepoint)
{
	if (codepoint < 128)
	{
		Glyph* a = &self.ascii[codepoint];
		if (a.owner) return a;
		*a = *self.glyph_lookup(codepoint);
		return a;
	}
	return self.glyph_lookup(codepoint);
}

fn Glyph* Font.glyph_lookup(&self, uint codepoint)
{
	if (try g = self.glyphs.get_ref(codepoint)) return g;
	bool big = (codepoint & BIG_GLYPH) != 0;
	Glyph g;
	g.owner = self;
	g.index = mt_font_glyph_index(self.handle, (int)(codepoint & ~BIG_GLYPH));
	if (big && g.index == 0) return self.glyph(codepoint & ~BIG_GLYPH);
	if (g.index == 0 && self.chain && codepoint >= 0x20)
	{
		if (Font* other = self.chain.find(codepoint))
		{
			// All fonts render at the same em size into the same atlas, so the glyph can be used as is.
			self.glyphs[codepoint] = *other.glyph(codepoint);
			return self.glyphs.get_ref(codepoint)!!;
		}
	}
	int adv, lsb;
	mt_font_glyph_hmetrics(self.handle, g.index, &adv, &lsb);
	g.advance = adv * self.base_scale;
	int w, h, xoff, yoff;
	char* bmp = mt_font_glyph_sdf(self.handle, self.base_scale * (big ? SDF_BIG_FACTOR : 1), g.index, SDF_PADDING,
	                              SDF_ONEDGE, SDF_DIST_SCALE, &w, &h, &xoff, &yoff);
	if (bmp)
	{
		defer mt_font_free_bitmap(bmp);
		if (try pos = self.atlas.add(w, h, bmp))
		{
			g.ax = pos[0];
			g.ay = pos[1];
			g.w = w;
			g.h = h;
			g.xoff = xoff;
			g.yoff = yoff;
		}
		else
		{
			io::eprintfn("glyph atlas full, U+%04X of %s not drawn", codepoint, self.name);
			g.lost = true;
		}
	}
	self.glyphs[codepoint] = g;
	self.cache_dirty = true;
	return self.glyphs.get_ref(codepoint)!!;
}

<* Decodes one UTF-8 codepoint at s[*i] and advances i (invalid bytes become U+FFFD). *>
fn uint next_codepoint(String s, sz* i)
{
	sz size = s.len - *i;
	Char32? c = conv::utf8_to_char32(&s[*i], &size);
	if (catch c)
	{
		*i += 1;
		return 0xFFFD;
	}
	*i += size;
	return (uint)c;
}

<* Kerning between two glyphs at SDF_BASE_PX, only when both come from this font (prev may be null). *>
fn float Font.kern(&self, Glyph* prev, Glyph* g) @inline
{
	if (!prev || prev.owner != self || g.owner != self) return 0;
	ulong key = (ulong)(uint)prev.index << 32 | (uint)g.index;
	KernSlot* slot = &self.kern_slots[(usz)((key * 0x9E3779B97F4A7C15UL) >> 53) & (KERN_SLOTS - 1)];
	if (slot.key == key | KERN_SLOT_USED) return slot.kern;
	float k;
	if (try cached = self.kerns.get(key))
	{
		k = cached;
	}
	else
	{
		k = mt_font_kern(self.handle, prev.index, g.index) * self.base_scale;
		self.kerns.set(key, k);
	}
	*slot = { key | KERN_SLOT_USED, k };
	return k;
}

<* Width of a single line of text at the given size. *>
fn float Font.measure(&self, String s, float size)
{
	float f = self.factor(size);
	float x = 0;
	Glyph* prev = null;
	for (sz i = 0; i < s.len;)
	{
		uint cp = next_codepoint(s, &i);
		Glyph* g = self.glyph(cp);
		x += (self.kern(prev, g) + g.advance) * f;
		prev = g;
	}
	return x;
}

<* Byte offset of the character boundary nearest to x (measured from the start of s), for caret placement. *>
fn sz Font.index_at(&self, String s, float size, float x)
{
	float f = self.factor(size);
	float pen = 0;
	Glyph* prev = null;
	for (sz i = 0; i < s.len;)
	{
		sz start = i;
		uint cp = next_codepoint(s, &i);
		Glyph* g = self.glyph(cp);
		pen += self.kern(prev, g) * f;
		float adv = g.advance * f;
		if (x < pen + adv * 0.5f) return start;
		pen += adv;
		prev = g;
	}
	return s.len;
}

<* Draws one glyph with its pen position on the baseline at (x, y). Returns the advance. *>
fn float Renderer.glyph(&self, Font* font, uint codepoint, float x, float y, float size, Color c)
{
	float f = font.factor(size);
	if (size * self.scale > SDF_BIG_ABOVE)
	{
		Glyph* big = font.glyph(codepoint | BIG_GLYPH);
		if (big.owner == font && big.w > 0)
		{
			float fb = f / SDF_BIG_FACTOR;
			Rect dst = { x + big.xoff * fb, y + big.yoff * fb, big.w * fb, big.h * fb };
			float inv = 1.0f / ATLAS_SIZE;
			Rect uv = { big.ax * inv, big.ay * inv, big.w * inv, big.h * inv };
			self.textured_quad(font.atlas.tex, dst, uv, c, SDF_GLYPH);
			return big.advance * f;
		}
	}
	Glyph* g = font.glyph(codepoint);
	if (g.w > 0)
	{
		Rect dst = { x + g.xoff * f, y + g.yoff * f, g.w * f, g.h * f };
		float inv = 1.0f / ATLAS_SIZE;
		Rect uv = { g.ax * inv, g.ay * inv, g.w * inv, g.h * inv };
		self.textured_quad(font.atlas.tex, dst, uv, c, SDF_GLYPH);
	}
	return g.advance * f;
}

<*
 Draws one glyph turned a quarter turn anticlockwise about its pen position (x, y): what runs to the right in the
 font runs upwards (arpeggio wiggles).
*>
fn void Renderer.glyph_turned(&self, Font* font, uint codepoint, float x, float y, float size, Color c)
{
	float f = font.factor(size);
	Glyph* g = font.glyph(codepoint);
	float k = 1;
	if (size * self.scale > SDF_BIG_ABOVE)
	{
		Glyph* big = font.glyph(codepoint | BIG_GLYPH);
		if (big.owner == font && big.w > 0)
		{
			g = big;
			k = 1.0f / SDF_BIG_FACTOR;
		}
	}
	if (g.w <= 0) return;
	float fk = f * k;
	float inv = 1.0f / ATLAS_SIZE;
	float u0 = g.ax * inv;
	float v0 = g.ay * inv;
	float u1 = (float)(g.ax + g.w) * inv;
	float v1 = (float)(g.ay + g.h) * inv;
	// Corners of the unturned quad relative to the pen, then (dx, dy) -> (dy, -dx).
	float l = g.xoff * fk;
	float t = g.yoff * fk;
	float r = l + g.w * fk;
	float b = t + g.h * fk;
	self.use_texture(font.atlas.tex);
	uint col = c.pack();
	float kind = (float)ShapeKind.SDF_GLYPH.ordinal;
	Vertex* v = self.alloc_quad();
	v[0] = { .x = x + t, .y = y - l, .u = u0, .v = v0, .color = col, .kind = kind };
	v[1] = { .x = x + t, .y = y - r, .u = u1, .v = v0, .color = col, .kind = kind };
	v[2] = { .x = x + b, .y = y - r, .u = u1, .v = v1, .color = col, .kind = kind };
	v[3] = { .x = x + b, .y = y - l, .u = u0, .v = v1, .color = col, .kind = kind };
}

<* Draws a single line of text; (x, y) is the top-left of the line box. Returns the width. *>
fn float Renderer.text(&self, Font* font, String s, float x, float y, float size, Color c)
{
	float f = font.factor(size);
	float baseline = y + font.ascender(size);
	float pen = x;
	Glyph* prev = null;
	for (sz i = 0; i < s.len;)
	{
		uint cp = next_codepoint(s, &i);
		Glyph* g = font.glyph(cp);
		pen += font.kern(prev, g) * f;
		pen += self.glyph(font, cp, pen, baseline, size, c);
		prev = g;
	}
	return pen - x;
}

// ---------------------------------------------------------------------------------------------
// Disk cache. Layout (little endian): magic, version, base_px, padding, font hash (u64), count,
// then per glyph: codepoint, index, advance (f32), xoff, yoff, w, h, w*h bytes.

fn String Font.cache_path(&self, Allocator allocator, String cache_dir)
{
	return string::format(allocator, "%s/glyphs/%s-%016x.sdf", cache_dir, self.name, self.data_hash);
}

fn void put_u32(ByteWriter* w, uint v) @private
{
	char[4] b = { (char)v, (char)(v >> 8), (char)(v >> 16), (char)(v >> 24) };
	(void)w.write(&b);
}

fn uint? get_u32(char[] data, sz* pos) @private
{
	if (*pos + 4 > data.len) return BAD_CACHE~;
	uint v = (uint)data[*pos] | (uint)data[*pos + 1] << 8 | (uint)data[*pos + 2] << 16 | (uint)data[*pos + 3] << 24;
	*pos += 4;
	return v;
}

<* Writes all rasterised glyphs if new ones were added since loading. *>
fn void? Font.save_cache(&self, String cache_dir)
{
	if (!self.cache_dirty) return;
	@pool()
	{
		String dir = string::tformat("%s/glyphs", cache_dir);
		paths::ensure_dir(dir)!;
		ByteWriter w;
		w.tinit();
		put_u32(&w, CACHE_MAGIC);
		put_u32(&w, CACHE_VERSION);
		put_u32(&w, SDF_BASE_PX);
		put_u32(&w, SDF_PADDING);
		put_u32(&w, (uint)self.data_hash);
		put_u32(&w, (uint)(self.data_hash >> 32));
		uint own = 0;
		self.glyphs.@each(; uint cp, Glyph g) { if (g.owner == self && !g.lost) own++; };
		put_u32(&w, own);
		self.glyphs.@each(; uint cp, Glyph g)
		{
			if (g.owner == self && !g.lost) // borrowed glyphs belong to (and are cached by) their fallback font
			{
				put_u32(&w, cp);
				put_u32(&w, (uint)g.index);
				put_u32(&w, bitcast(g.advance, uint));
				put_u32(&w, (uint)g.xoff);
				put_u32(&w, (uint)g.yoff);
				put_u32(&w, (uint)g.w);
				put_u32(&w, (uint)g.h);
				for (int row = 0; row < g.h; row++)
				{
					sz src = (sz)(g.ay + row) * ATLAS_SIZE + g.ax;
					(void)w.write(self.atlas.pixels[src : g.w]);
				}
			}
		};
		// Write to a temporary file and rename, so a crash never leaves a half-written cache.
		String final_path = self.cache_path(tmem, cache_dir);
		String tmp_path = string::tformat("%s.tmp", final_path);
		File f = file::open(tmp_path, "wb")!;
		f.write(w.array_view())!;
		f.close()!;
		paths::rename_replace(tmp_path, final_path)!;
		self.cache_dirty = false;
	};
}

<* Loads cached glyphs into the atlas; missing or stale caches are ignored. Returns the glyph count. *>
fn int? Font.load_cache(&self, String cache_dir)
{
	@pool()
	{
		char[] data = file::load_temp(self.cache_path(tmem, cache_dir))!;
		sz pos = 0;
		if (get_u32(data, &pos)! != CACHE_MAGIC) return BAD_CACHE~;
		if (get_u32(data, &pos)! != CACHE_VERSION) return BAD_CACHE~;
		if (get_u32(data, &pos)! != SDF_BASE_PX) return BAD_CACHE~;
		if (get_u32(data, &pos)! != SDF_PADDING) return BAD_CACHE~;
		ulong hash = (ulong)get_u32(data, &pos)! | (ulong)get_u32(data, &pos)! << 32;
		if (hash != self.data_hash) return BAD_CACHE~;
		uint count = get_u32(data, &pos)!;
		for (uint i = 0; i < count; i++)
		{
			uint cp = get_u32(data, &pos)!;
			Glyph g;
			g.owner = self;
			g.index = (int)get_u32(data, &pos)!;
			g.advance = bitcast(get_u32(data, &pos)!, float);
			g.xoff = (int)get_u32(data, &pos)!;
			g.yoff = (int)get_u32(data, &pos)!;
			int w = (int)get_u32(data, &pos)!;
			int h = (int)get_u32(data, &pos)!;
			if (w < 0 || h < 0 || pos + (sz)w * h > data.len) return BAD_CACHE~;
			if (w > 0 && h > 0)
			{
				int[2] slot = self.atlas.add(w, h, &data[pos])!;
				g.ax = slot[0];
				g.ay = slot[1];
				g.w = w;
				g.h = h;
			}
			pos += (sz)w * h;
			self.glyphs[cp] = g;
		}
		return (int)count;
	};
}

// ---------------------------------------------------------------------------------------------
// Fallback chain (D117)

<*
 Fallbacks shared by the UI fonts: the bundled fonts in order (Noto Sans Symbols, Noto Sans Symbols 2), then
 installed fonts found through fontconfig, loaded on first use. Answers are remembered per character.
*>
struct FontChain
{
	List{Font*} bundled;          // not owned
	List{Font*} system;           // loaded on demand, owned
	HashMap{uint, Font*} by_char; // character -> font that has it (null: none has it)
	GlyphAtlas* atlas;
	String cache_dir;             // glyph cache directory for the system fonts ("" = no disk cache)
	bool use_system;              // ask fontconfig (off in tests that must not depend on installed fonts)
}

fn void FontChain.init(&self, GlyphAtlas* atlas, String cache_dir = "", bool use_system = true)
{
	*self = { .atlas = atlas, .use_system = use_system };
	self.bundled.init(mem);
	self.system.init(mem);
	self.by_char.init(mem);
	self.cache_dir = cache_dir.copy(mem);
}

fn void FontChain.save_caches(&self)
{
	if (self.cache_dir.len == 0) return;
	foreach (f : self.system)
	{
		if (catch err = f.save_cache(self.cache_dir)) io::eprintfn("saving glyph cache for %s failed: %s", f.name, err);
	}
}

fn void FontChain.destroy(&self)
{
	self.save_caches();
	foreach (f : self.system)
	{
		f.destroy();
		free(f);
	}
	self.bundled.free();
	self.system.free();
	self.by_char.free();
	free(self.cache_dir);
}

<* The first fallback font that has the character, or null. *>
fn Font* FontChain.find(&self, uint codepoint)
{
	if (try f = self.by_char.get(codepoint)) return f;
	Font* found = null;
	foreach (f : self.bundled)
	{
		if (f.has(codepoint))
		{
			found = f;
			break;
		}
	}
	if (!found)
	{
		foreach (f : self.system)
		{
			if (f.has(codepoint))
			{
				found = f;
				break;
			}
		}
	}
	if (!found && self.use_system) found = self.load_system(codepoint);
	self.by_char[codepoint] = found;
	return found;
}

<* Asks fontconfig for an installed font with the character and loads it (once per file and face). *>
fn Font* FontChain.load_system(&self, uint codepoint)
{
	char[1024] buf;
	CInt face;
	if (!mt_fc_find(codepoint, &buf, (CInt)buf.len, &face)) return null;
	String path = ((ZString)&buf).str_view();
	@pool()
	{
		String base = path[(path.rindex_of_char('/') ?? 0) + 1..];
		String name = string::tformat("sys-%s-%d", base, face);
		foreach (f : self.system)
		{
			if (f.name == name) return f.has(codepoint) ? f : null; // already loaded, without this character
		}
		Font* f = mem::new(Font);
		if (catch err = f.load(name, path, self.atlas, face))
		{
			io::eprintfn("fallback font %s could not be loaded: %s", path, err);
			free(f);
			return null;
		}
		if (self.cache_dir.len) (void)f.load_cache(self.cache_dir);
		self.system.push(f);
		return f.has(codepoint) ? f : null;
	};
}

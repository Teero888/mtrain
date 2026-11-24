// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::store::paths, mtrain::engrave;
import std::io;

<*
 The fonts used by the app (D32 Nunito for UI, D148 Leland for music, D150 Edwin for text in the notation),
 sharing one glyph atlas. Characters
 Nunito lacks come from the fallback chain (D117): Noto Sans Symbols, Noto Sans Symbols 2, then installed fonts.
*>
struct Fonts
{
	GlyphAtlas atlas;
	Font regular;
	Font semibold;
	Font bold;
	Font music;
	Font symbols;   // arrows, music notes, ...
	Font symbols2;  // checkmarks, triangles, stars, ...
	Font[3] text;   // Edwin by engrave::TextStyle (roman, italic, bold)
	FontChain chain;
	String cache_dir;
}

fn void? Fonts.load(&self)
{
	*self = {};
	String res = paths::resource_dir(tmem)!;
	self.cache_dir = paths::dir(mem, CACHE)!;
	self.atlas.init();
	self.regular.load("Nunito-Regular", paths::join(tmem, res, "fonts/Nunito-Regular.ttf"), &self.atlas)!;
	self.semibold.load("Nunito-SemiBold", paths::join(tmem, res, "fonts/Nunito-SemiBold.ttf"), &self.atlas)!;
	self.bold.load("Nunito-Bold", paths::join(tmem, res, "fonts/Nunito-Bold.ttf"), &self.atlas)!;
	self.music.load("Leland", paths::join(tmem, res, "fonts/Leland.otf"), &self.atlas)!;
	self.symbols.load("NotoSansSymbols", paths::join(tmem, res, "fonts/NotoSansSymbols-Regular.ttf"), &self.atlas)!;
	self.symbols2.load("NotoSansSymbols2", paths::join(tmem, res, "fonts/NotoSansSymbols2-Regular.ttf"), &self.atlas)!;
	foreach (i, file : engrave::TEXT_FONT_FILES)
	{
		self.text[i].load(file[:file.len - 4], paths::join(tmem, res, string::tformat("fonts/%s", file)), &self.atlas)!;
	}
	self.chain.init(&self.atlas, self.cache_dir);
	self.chain.bundled.push(&self.symbols);
	self.chain.bundled.push(&self.symbols2);
	foreach (f : (Font*[6]){ &self.regular, &self.semibold, &self.bold, &self.text[0], &self.text[1], &self.text[2] }) f.chain = &self.chain;
	foreach (f : self.all())
	{
		if (try n = f.load_cache(self.cache_dir)) continue;
		// No usable cache yet: glyphs are rasterised lazily on first use.
	}
}

fn Font*[9] Fonts.all(&self) => { &self.regular, &self.semibold, &self.bold, &self.music, &self.symbols, &self.symbols2,
                                  &self.text[0], &self.text[1], &self.text[2] };

fn void Fonts.save_caches(&self)
{
	foreach (f : self.all())
	{
		if (catch err = f.save_cache(self.cache_dir)) io::eprintfn("saving glyph cache for %s failed: %s", f.name, err);
	}
}

fn void Fonts.destroy(&self)
{
	self.save_caches();
	self.chain.destroy(); // saves and frees the installed fonts it loaded
	foreach (f : self.all()) f.destroy();
	self.atlas.destroy();
	free(self.cache_dir);
}

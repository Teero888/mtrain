// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::store::paths;
import std::io;

<* The fonts used by the app (D32 Nunito for UI, D34 Bravura for music), sharing one glyph atlas. *>
struct Fonts
{
	GlyphAtlas atlas;
	Font regular;
	Font semibold;
	Font bold;
	Font music;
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
	self.music.load("Bravura", paths::join(tmem, res, "fonts/Bravura.otf"), &self.atlas)!;
	foreach (f : self.all())
	{
		if (try n = f.load_cache(self.cache_dir)) continue;
		// No usable cache yet: glyphs are rasterised lazily on first use.
	}
}

fn Font*[4] Fonts.all(&self) => { &self.regular, &self.semibold, &self.bold, &self.music };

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
	foreach (f : self.all()) f.destroy();
	self.atlas.destroy();
	free(self.cache_dir);
}

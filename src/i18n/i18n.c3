// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 String table (D43): English now, translatable later. UI text is looked up by key in
 resources/i18n/<language>.ini ([strings] section); missing keys fall back to English, then to the key itself.
*>
module mtrain::i18n;
import mtrain::store, mtrain::store::paths;
import std::io, std::collections::map;

HashMap{String, String} table @private;
HashMap{String, String} fallback @private;
bool loaded @private;

fn void load_into(HashMap{String, String}* map, String file) @private
{
	store::IniDoc doc;
	if (catch doc.load(file)) return;
	defer doc.free();
	foreach (&s : doc.sections)
	{
		if (s.name != "strings") continue;
		// The map copies (and later frees) String keys itself; values are ours.
		foreach (&e : s.entries) map.set(e.key, e.value.copy(mem));
	}
}

<* Loads the table for a language ("en", "de", ...) from the resource directory. *>
fn void load(String resource_dir, String language)
{
	unload();
	table.init(mem);
	fallback.init(mem);
	@pool()
	{
		load_into(&fallback, string::tformat("%s/i18n/en.ini", resource_dir));
		if (language != "en") load_into(&table, string::tformat("%s/i18n/%s.ini", resource_dir, language));
	};
	loaded = true;
}

fn void unload()
{
	if (!loaded) return;
	HashMap{String, String}*[2] maps = { &table, &fallback };
	foreach (map : maps)
	{
		map.@each(; String k, String v)
		{
			free(v);
		};
		map.free();
		*map = {}; // free() leaves the map marked initialised; load() initialises it again
	}
	loaded = false;
}

<* Translated text for key; falls back to English, then to the key itself. *>
fn String tr(String key)
{
	if (!loaded) return key;
	if (try v = table.get(key)) return v;
	if (try v = fallback.get(key)) return v;
	return key;
}

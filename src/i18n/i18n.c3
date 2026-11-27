// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 String table (D43, D284): UI text is looked up by key in resources/i18n/<language>.ini ([strings] section); missing
 keys fall back to English, then to the key itself. Every file there is a language, named by its language.name.
 Note names come from the table too (D282: German says H, Fis, B).
*>
module mtrain::i18n;
import mtrain::store, mtrain::store::paths, mtrain::store::dirs;
import std::io, std::collections::map, std::collections::list, std::sort;

HashMap{String, String} table @private;
HashMap{String, String} fallback @private;
bool loaded @private;
String current @private; // the loaded language's code (owned)

struct Language
{
	String code; // "de": its file's name
	String name; // "Deutsch"
}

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
	current = language.copy(mem);
	loaded = true;
}

<* The loaded language's code ("" before load). *>
fn String language() => loaded ? current : "";

<* The languages there are, English first, then by code (allocated with mem; free with free_languages). *>
fn Language[] languages(String resource_dir)
{
	List{Language} out;
	out.init(mem);
	@pool()
	{
		String folder = string::tformat("%s/i18n", resource_dir);
		if (try entries = dirs::list(folder, false))
		{
			defer dirs::free_entries(&entries);
			foreach (e : entries)
			{
				if (e.is_dir || !e.name.ends_with(".ini")) continue;
				String code = e.name[..^5];
				String name = code;
				store::IniDoc doc;
				if (catch doc.load(string::tformat("%s/%s", folder, e.name))) continue;
				defer doc.free();
				if (try n = doc.get("strings", "language.name")) name = n;
				out.push({ code.copy(mem), name.copy(mem) });
			}
		}
	};
	sort::quicksort(out.array_view(), fn int(Language* a, Language* b)
	{
		if (a.code == "en" || b.code == "en") return a.code == b.code ? 0 : (a.code == "en" ? -1 : 1);
		return a.code.compare_to(b.code);
	});
	Language[] result = out.to_array(mem);
	out.free();
	return result;
}

fn void free_languages(Language[] l)
{
	foreach (e : l)
	{
		free(e.code);
		free(e.name);
	}
	if (l.ptr) free(l);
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
	free(current);
	current = {};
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

<* The text for key, or `otherwise` where there is none (or nothing is loaded). *>
fn String tr_or(String key, String otherwise)
{
	String v = tr(key);
	return v == key ? otherwise : v;
}

// ---------------------------------------------------------------------------------------------
// Note names (D282): step 0..6 = C..B, alter -2..2

const String[7] STEP_LETTERS = { "c", "d", "e", "f", "g", "a", "b" };
const String[5] ALTER_KEYS = { "bb", "b", "n", "s", "ss" };
const int[7] STEP_SEMITONES = { 0, 2, 4, 5, 7, 9, 11 };

<* "F♯" / "Fis" (temp memory or the table's). *>
fn String note_name(int step, int alter)
{
	int s = (step % 7 + 7) % 7;
	int a = alter < -2 ? -2 : (alter > 2 ? 2 : alter);
	return tr(string::tformat("note.%s.%s", STEP_LETTERS[s], ALTER_KEYS[a + 2]));
}

<* A key's name before "major" / "minor": German writes minor keys small ("fis-Moll"). *>
fn String key_name(int step, int alter, bool minor)
{
	String n = note_name(step, alter);
	if (!minor || tr("note.minor_lowercase") != "1") return n;
	return n.to_lower_copy(tmem);
}

<* A MIDI note's name with its octave ("C#4" / "Cis4"; middle C = C4); `otherwise` where there are no names. *>
fn String midi_note(int midi, String otherwise)
{
	int pc = (midi % 12 + 12) % 12;
	String name = tr_or(string::tformat("note.midi.%d", pc), "");
	if (!name.len) return otherwise;
	return string::tformat("%s%d", name, midi / 12 - 1);
}

faultdef BAD_NOTE_NAME;

<* The MIDI note typed with the language's names ("Fis3", "es4", "H2"); capitals don't matter. *>
fn int? parse_midi_note(String text)
{
	String s = text.trim().to_lower_copy(tmem);
	for (int step = 0; step < 7; step++)
	{
		for (int alter = -2; alter <= 2; alter++)
		{
			String name = note_name(step, alter).to_lower_copy(tmem);
			if (!s.starts_with(name) || s.len == name.len) continue;
			// What is left must be the octave: "e" doesn't take "es4".
			int? octave = s[name.len..].to_int();
			if (catch octave) continue;
			int midi = (octave + 1) * 12 + STEP_SEMITONES[step] + alter;
			if (midi >= 0 && midi <= 127) return midi;
		}
	}
	return BAD_NOTE_NAME~;
}

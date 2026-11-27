// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::i18n_test;
import mtrain::i18n, mtrain::store;
import std::io, std::collections::list;

<* The % placeholders of a string, in order: "%s", "%.2f", "%%", ... joined by spaces (temp memory). *>
fn String placeholders(String s)
{
	DString out;
	out.tinit();
	for (sz i = 0; i < s.len; i++)
	{
		if (s[i] != '%') continue;
		sz j = i + 1;
		while (j < s.len && (s[j] == '+' || s[j] == '-' || s[j] == '.' || (s[j] >= '0' && s[j] <= '9'))) j++;
		out.appendf("%s ", s[i..math_min(j, s.len - 1)]);
		i = j;
	}
	return out.str_view();
}

fn sz math_min(sz a, sz b) => a < b ? a : b;

<* Every translation has exactly English's keys, and each text English's placeholders in the same order. *>
fn void translations_match_english() @test
{
	Language[] all = i18n::languages("resources");
	defer i18n::free_languages(all);
	assert(all.len >= 2 && all[0].code == "en" && all[0].name == "English", "English first");
	IniDoc en;
	en.load("resources/i18n/en.ini")!!;
	defer en.free();
	foreach (lang : all[1..])
	{
		IniDoc doc;
		doc.load(string::tformat("resources/i18n/%s.ini", lang.code))!!;
		defer doc.free();
		foreach (&e : en.section("strings").entries)
		{
			String t = doc.get("strings", e.key) ?? "";
			assert(t.len > 0, "%s: %s is missing", lang.code, e.key);
			assert(placeholders(t) == placeholders(e.value), "%s: %s: \"%s\" for \"%s\"", lang.code, e.key, t, e.value);
		}
		foreach (&e : doc.section("strings").entries)
		{
			if (catch en.get("strings", e.key)) assert(false, "%s: %s is not in English", lang.code, e.key);
		}
	}
}

fn void languages_switch() @test
{
	i18n::load("resources", "de");
	assert(i18n::language() == "de" && i18n::tr("menu.quit") == "Beenden");
	i18n::load("resources", "en");
	assert(i18n::language() == "en" && i18n::tr("menu.quit") == "Quit");
	i18n::unload();
	assert(i18n::language() == "" && i18n::tr("menu.quit") == "menu.quit");
}

<* D282: German note names, shown and typed. *>
fn void german_note_names() @test
{
	i18n::load("resources", "de");
	defer i18n::unload();
	assert(i18n::note_name(6, 0) == "H" && i18n::note_name(6, -1) == "B" && i18n::note_name(3, 1) == "Fis");
	assert(i18n::note_name(2, -1) == "Es" && i18n::note_name(5, -1) == "As");
	assert(i18n::key_name(3, 1, true) == "fis" && i18n::key_name(6, -1, false) == "B");
	assert(i18n::midi_note(60, "?") == "C4" && i18n::midi_note(70, "?") == "B4" && i18n::midi_note(71, "?") == "H4");
	for (int m = 0; m < 128; m++)
	{
		String shown = i18n::midi_note(m, "?");
		assert(i18n::parse_midi_note(shown)!! == m, "%s reads back as %d", shown, m);
	}
	assert(i18n::parse_midi_note("h2")!! == 47 && i18n::parse_midi_note("b4")!! == 70 && i18n::parse_midi_note("Es3")!! == 51);
	assert(i18n::parse_midi_note("his3")!! == 60, "His is C");
	assert(@catch(i18n::parse_midi_note("X4")) && @catch(i18n::parse_midi_note("C")) && @catch(i18n::parse_midi_note("C#4")),
	       "the international sign is left to the other parser");
}

fn void english_note_names_stay() @test
{
	i18n::load("resources", "en");
	defer i18n::unload();
	assert(i18n::note_name(6, -1) == "B♭" && i18n::note_name(3, 1) == "F♯" && i18n::key_name(3, 1, true) == "F♯");
	assert(i18n::midi_note(61, "?") == "C#4" && i18n::midi_note(71, "?") == "B4");
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* Symbol info (D178-D186): the hit test on the engraving, and an explanation for every symbol drawn. *>
module mtrain::help_test;
import mtrain::help, mtrain::engrave, mtrain::score, mtrain::importer, mtrain::i18n;
import std::io, std::math, std::collections::list;

fn void load_strings(String language = "en")
{
	i18n::load("resources", language);
}

fn bool has_key(String key) => i18n::tr(key) != key;

fn void every_topic_has_a_text() @test
{
	load_strings();
	defer i18n::unload();
	foreach (t : help::TOPICS)
	{
		assert(has_key(string::tformat("sym.%s.name", t)), "sym.%s.name missing", t);
		assert(has_key(string::tformat("sym.%s.text", t)), "sym.%s.text missing", t);
	}
	foreach (k : (String[]){ "breve", "whole", "half", "quarter", "eighth", "16th", "32nd", "64th", "128th" })
	{
		assert(has_key(string::tformat("sym.unit.%s", k)), "sym.unit.%s missing", k);
	}
}

<* Every item of a fixture explains itself: a known topic, its texts found, no fact left untranslated. *>
fn void check_fixture(String path)
{
	Score s;
	importer::import_file(&s, path)!!;
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s, { .measure_numbers = true });
	defer e.free();
	SymbolInfo info;
	defer info.free();
	foreach (i, &it : e.items)
	{
		assert(it.what != NONE, "%s: item %d has no tag", path, i);
		help::describe(&info, &s, &e, (int)i);
		assert(info.topic != "unknown", "%s: item %d (%s %d) has no topic", path, i, it.what.key, it.ref);
		assert(!info.name.starts_with("sym.") && !info.text.starts_with("sym."), "%s: %s untranslated", path, info.topic);
		foreach (f : info.facts)
		{
			assert(!f.contains("sym.") && !f.contains("term."), "%s: fact \"%s\" untranslated (%s)", path, f, info.topic);
		}
	}
}

<* D281, D282: in German too, with German note names and keys. *>
fn void symbols_in_german() @test
{
	load_strings("de");
	defer i18n::unload();
	check_fixture("test/data/engrave/notation.musicxml");
	check_fixture("test/data/features.musicxml");
}

fn void every_symbol_is_explained() @test
{
	load_strings();
	defer i18n::unload();
	check_fixture("test/data/engrave/notation.musicxml");
	check_fixture("test/data/features.musicxml");
	check_fixture("test/data/engrave/computed.musicxml");
	check_fixture("test/data/engrave/voices.musicxml");
}

fn bool has_fact(SymbolInfo* info, String part)
{
	foreach (f : info.facts) if (f.contains(part)) return true;
	return false;
}

fn void glossary_terms() @test
{
	load_strings();
	defer i18n::unload();
	SymbolInfo info;
	defer info.free();
	info.ready = true;
	info.facts.init(mem);
	help::glossary(&info, "poco rit.");
	assert(info.facts.len() == 2 && info.facts[0].starts_with("poco: ") && info.facts[1].starts_with("rit.: "),
	       "word by word, the full stop kept in what is shown");
	foreach (f : info.facts) free(f);
	info.facts.clear();
	help::glossary(&info, "a tempo");
	assert(info.facts.len() == 1 && info.facts[0].starts_with("a tempo: "), "longest match first");
	foreach (f : info.facts) free(f);
	info.facts.clear();
	help::glossary(&info, "Più mosso, cresc. bizarro");
	assert(info.facts.len() == 3, "two terms and the unknown word: %d", info.facts.len());
	assert(info.facts[0].starts_with("Più mosso: ") && info.facts[2].contains("bizarro"));
	foreach (f : info.facts) free(f);
	info.facts.clear();
	help::glossary(&info, "zzz");
	assert(info.facts.len() == 1 && info.facts[0] == i18n::tr("sym.fact.words_unknown"));
}

fn void notes_say_where_and_how_long() @test
{
	load_strings();
	defer i18n::unload();
	Score s;
	importer::import_file(&s, "test/data/engrave/computed.musicxml")!!;
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s);
	defer e.free();
	SymbolInfo info;
	defer info.free();
	bool seen = false;
	foreach (i, &it : e.items)
	{
		if (it.what != NOTEHEAD) continue;
		Note* n = &s.notes[it.ref];
		if (n.type != QUARTER || n.grace || n.dots || n.tuplet_actual) continue;
		help::describe(&info, &s, &e, (int)i);
		assert(info.topic == "note_quarter");
		assert(has_fact(&info, "Lasts 1 beat here"), "a quarter note in 4/4");
		assert(has_fact(&info, "Bar "), "where it is");
		seen = true;
		break;
	}
	assert(seen, "a plain quarter note in the fixture");
}

<* The middle of an item's box. *>
fn float[2] centre(Item* it)
{
	float y0;
	float y1;
	it.vext(&y0, &y1);
	return { (it.min_x + it.max_x) / 2, (y0 + y1) / 2 };
}

fn void hit_test_finds_the_symbol() @test
{
	Score s;
	importer::import_file(&s, "test/data/engrave/notation.musicxml")!!;
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s);
	defer e.free();
	int checked = 0;
	foreach (i, &it : e.items)
	{
		if (it.what != NOTEHEAD) continue;
		float[2] c = centre(it);
		int hit = e.item_at(c[0], c[1], 0.3f);
		assert(hit >= 0 && e.items[hit].what == NOTEHEAD && e.items[hit].ref == it.ref, "notehead %d found at its centre", it.ref);
		checked++;
	}
	assert(checked > 10);
	// A slur is found on its curve, nothing far away from everything.
	foreach (i, &it : e.items)
	{
		if (it.kind != SLUR) continue;
		float mx = (it.x + it.x2) / 2;
		float my = (it.y + it.y2) / 2 + it.bend;
		int hit = e.item_at(mx, my, 0.3f);
		assert(hit >= 0 && e.items[hit].what == SLUR, "slur at its middle");
		break;
	}
	assert(e.item_at(e.width / 2, -40, 0.5f) < 0, "nothing high above the system");
}

fn void symbol_parts_belong_together() @test
{
	Score s;
	importer::import_file(&s, "test/data/engrave/computed.musicxml")!!;
	defer s.free();
	Engraving e;
	engrave::engrave(&e, &s);
	defer e.free();
	// The opening key signature (D major: two sharps on each staff) is one symbol across both staves.
	List{sz} parts;
	parts.init(mem);
	defer parts.free();
	foreach (i, &it : e.items)
	{
		if (it.what != KEY_SIG) continue;
		e.symbol_items(i, &parts);
		break;
	}
	assert(parts.len() == 4, "both sharps on both staves: %d", parts.len());
	// A hairpin-free fixture still groups a time signature's digits.
	foreach (i, &it : e.items)
	{
		if (it.what != TIME_SIG) continue;
		e.symbol_items(i, &parts);
		break;
	}
	assert(parts.len() == 4, "4/4 on both staves: %d", parts.len());
}

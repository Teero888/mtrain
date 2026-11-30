// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 D287: composer names as files spell them ("Schubert", "Frans Liszt", "Mendelslsohn", "Rachmaninow") mapped to one
 name each, so song select can group pieces by composer (D289). A name is matched word by word: the first word that
 is a known surname (or a known misspelling of one) gives the composer. Names not in the table stay as they are.
*>
module mtrain::score;

struct KnownComposer @private
{
	String name;
	String[] keys; // folded (see fold_name): surnames and their spellings
}

const KnownComposer[*] KNOWN_COMPOSERS @private = {
	{ "Isaac Albéniz", { "albeniz" } },
	{ "Johann Sebastian Bach", { "bach" } },
	{ "Mily Balakirev", { "balakirev", "balakirew" } },
	{ "Ludwig van Beethoven", { "beethoven" } },
	{ "Alexander Borodin", { "borodin" } },
	{ "Johannes Brahms", { "brahms" } },
	{ "Friedrich Burgmüller", { "burgmuller", "burgmueller", "buergmueller", "burgmuler" } },
	{ "Frédéric Chopin", { "chopin" } },
	{ "Muzio Clementi", { "clementi" } },
	{ "Carl Czerny", { "czerny" } },
	{ "Claude Debussy", { "debussy" } },
	{ "Leopold Godowsky", { "godowsky" } },
	{ "Enrique Granados", { "granados" } },
	{ "Edvard Grieg", { "grieg" } },
	{ "George Frideric Handel", { "handel", "haendel" } },
	{ "Joseph Haydn", { "haydn" } },
	{ "Scott Joplin", { "joplin" } },
	{ "Heinrich Lichner", { "lichner" } },
	{ "Franz Liszt", { "liszt" } },
	{ "Felix Mendelssohn", { "mendelssohn", "mendelsohn", "mendelslsohn" } },
	{ "Moritz Moszkowski", { "moszkowski" } },
	{ "Wolfgang Amadeus Mozart", { "mozart" } },
	{ "Modest Mussorgsky", { "mussorgsky", "mussorgski", "moussorgsky" } },
	{ "Sergei Rachmaninoff", { "rachmaninoff", "rachmaninow", "rachmaninov" } },
	{ "Maurice Ravel", { "ravel" } },
	{ "Erik Satie", { "satie" } },
	{ "Domenico Scarlatti", { "scarlatti" } },
	{ "Franz Schubert", { "schubert" } },
	{ "Robert Schumann", { "schumann" } },
	{ "Alexander Scriabin", { "scriabin", "skrjabin" } },
	{ "Christian Sinding", { "sinding" } },
	{ "Pyotr Ilyich Tchaikovsky", { "tchaikovsky", "tschaikowsky", "tschaikowski", "tchaikowsky" } },
};

<* Lower case ASCII letters only, accents dropped and ü/ö/ä folded to u/o/a ("Burgmüller" → "burgmuller"). *>
fn String fold_name(String s, Allocator allocator)
{
	String b = s; // UTF-8: the Latin-1 letters are 0xC3 + one byte
	DString out;
	out.tinit();
	for (sz i = 0; i < b.len; i++)
	{
		char c = b[i];
		if (c >= 'A' && c <= 'Z') c += 32;
		if (c >= 'a' && c <= 'z')
		{
			out.append_char(c);
			continue;
		}
		if (c == 0xC3 && i + 1 < b.len)
		{
			char n = b[++i] | 0x20; // 0x80-0x9F (upper case) → 0xA0-0xBF
			switch
			{
				case n >= 0xA0 && n <= 0xA5: out.append_char('a');
				case n == 0xA7: out.append_char('c');
				case n >= 0xA8 && n <= 0xAB: out.append_char('e');
				case n >= 0xAC && n <= 0xAF: out.append_char('i');
				case n == 0xB1: out.append_char('n');
				case n >= 0xB2 && n <= 0xB6 || n == 0xB8: out.append_char('o');
				case n >= 0xB9 && n <= 0xBC: out.append_char('u');
				default: break;
			}
		}
	}
	return out.str_view().copy(allocator);
}

<* The known composer a word names ("" = none). *>
fn String known_surname(String word) @private
{
	@pool()
	{
		String f = fold_name(word, tmem);
		if (f.len < 3) return "";
		foreach (&k : KNOWN_COMPOSERS)
		{
			foreach (key : k.keys) if (f == key) return k.name;
		}
	};
	return "";
}

<* The known composer a name names (its first word that is a known surname), "" when none. *>
fn String known_composer(String name)
{
	foreach (word : name.tsplit(" "))
	{
		String k = known_surname(word.trim(" ,.;:()"));
		if (k.len) return k;
	}
	return "";
}

<* The name a composer is grouped and shown under: the known name, else the name as written (trimmed). *>
fn String canonical_composer(String name)
{
	String k = known_composer(name);
	return k.len ? k : name.trim();
}

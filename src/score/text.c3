// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Text whose encoding a file does not declare (MIDI meta events: titles, track names). Valid UTF-8 stays as it is;
 anything else is read as Windows-1252, the usual encoding of older MIDI files (Latin-1 plus the printable
 characters at 0x80-0x9F): "Fantasie \xFCber" becomes "Fantasie über".
*>
module mtrain::score;

<* True when b is well-formed UTF-8 (no overlong forms, surrogates or values past U+10FFFF). *>
fn bool is_utf8(char[] b)
{
	sz i = 0;
	while (i < b.len)
	{
		char c = b[i];
		if (c < 0x80)
		{
			i++;
			continue;
		}
		int n;
		uint cp;
		uint min;
		switch
		{
			case c >= 0xC2 && c <= 0xDF: n = 1; cp = c & 0x1F; min = 0x80;
			case c >= 0xE0 && c <= 0xEF: n = 2; cp = c & 0x0F; min = 0x800;
			case c >= 0xF0 && c <= 0xF4: n = 3; cp = c & 0x07; min = 0x10000;
			default: return false;
		}
		if (i + (sz)n >= b.len) return false;
		for (int k = 1; k <= n; k++)
		{
			char d = b[i + (sz)k];
			if ((d & 0xC0) != 0x80) return false;
			cp = cp << 6 | (d & 0x3F);
		}
		if (cp < min || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) return false;
		i += (sz)n + 1;
	}
	return true;
}

<* Windows-1252 at 0x80-0x9F (0 = undefined there; read as the Latin-1 control character). *>
const ushort[32] CP1252_HIGH = {
	0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0, 0x017D, 0,
	0, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E, 0x0178,
};

<* b as UTF-8: unchanged when it already is, else read as Windows-1252. *>
fn String text_to_utf8(char[] b, Allocator allocator)
{
	if (is_utf8(b)) return ((String)b).copy(allocator);
	DString d;
	d.tinit();
	foreach (c : b)
	{
		uint cp = c;
		if (c >= 0x80 && c < 0xA0 && CP1252_HIGH[c - 0x80]) cp = CP1252_HIGH[c - 0x80];
		d.append_char32(cp);
	}
	return d.str_view().copy(allocator); // a string of its own (a DString's view cannot be freed on its own)
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Small INI reader/writer (D22). Keeps sections and keys in file order and keeps comments written by mtrain,
 so files stay readable and diff-friendly when edited by hand.
   # comment / ; comment
   [section]
   key = value
 Values are trimmed; lines without '=' are ignored. Keys outside any section belong to section "".
*>
module mtrain::store;
import std::collections::list, std::io, libc;

struct IniEntry
{
	String key;
	String value;
}

struct IniSection
{
	String name;
	String comment; // written above the section header ("" = none)
	List{IniEntry} entries;
}

struct IniDoc
{
	List{IniSection} sections;
}

fn void IniDoc.init(&self)
{
	self.sections.init(mem);
}

fn void IniDoc.free(&self)
{
	foreach (&s : self.sections)
	{
		foreach (&e : s.entries)
		{
			free(e.key);
			free(e.value);
		}
		s.entries.free();
		free(s.name);
		if (s.comment.len) free(s.comment);
	}
	self.sections.free();
}

<* Parses INI text (into a freshly initialised doc). *>
fn void IniDoc.parse(&self, String text)
{
	self.init();
	IniSection* cur = null;
	foreach (raw_line : text.tsplit("\n"))
	{
		String line = raw_line.trim();
		if (line.len == 0 || line[0] == '#' || line[0] == ';') continue;
		if (line[0] == '[')
		{
			sz close = line.index_of_char(']') ?? line.len;
			cur = self.section(line[1:close - 1].trim());
			continue;
		}
		sz eq = line.index_of_char('=') ?? sz::max;
		if (eq == sz::max) continue;
		if (!cur) cur = self.section("");
		set_entry(cur, line[:eq].trim(), unquote(line[eq + 1..].trim()));
	}
}

fn String unquote(String v) @private
{
	if (v.len >= 2 && v[0] == '"' && v[^1] == '"') return v[1:v.len - 2];
	return v;
}

<* Finds or appends a section. *>
fn IniSection* IniDoc.section(&self, String name)
{
	foreach (&s : self.sections)
	{
		if (s.name == name) return s;
	}
	self.sections.push({ .name = name.copy(mem) });
	IniSection* s = &self.sections[^1];
	s.entries.init(mem);
	return s;
}

fn void IniDoc.set_comment(&self, String section, String comment)
{
	IniSection* s = self.section(section);
	if (s.comment.len) free(s.comment);
	s.comment = comment.copy(mem);
}

fn void set_entry(IniSection* s, String key, String value) @private
{
	foreach (&e : s.entries)
	{
		if (e.key == key)
		{
			free(e.value);
			e.value = value.copy(mem);
			return;
		}
	}
	s.entries.push({ key.copy(mem), value.copy(mem) });
}

fn void IniDoc.set(&self, String section, String key, String value) => set_entry(self.section(section), key, value);
fn void IniDoc.set_bool(&self, String section, String key, bool value) => self.set(section, key, value ? "true" : "false");
fn void IniDoc.set_int(&self, String section, String key, long value) => @pool() { self.set(section, key, string::tformat("%d", value)); }
fn void IniDoc.set_float(&self, String section, String key, double value) => @pool() { self.set(section, key, string::tformat("%.4g", value)); }

fn String? IniDoc.get(&self, String section, String key)
{
	foreach (&s : self.sections)
	{
		if (s.name != section) continue;
		foreach (&e : s.entries)
		{
			if (e.key == key) return e.value;
		}
	}
	return NOT_FOUND~;
}

faultdef NOT_FOUND, BAD_VALUE;

fn bool? IniDoc.get_bool(&self, String section, String key)
{
	String v = self.get(section, key)!;
	switch (v)
	{
		case "true": case "yes": case "on": case "1": return true;
		case "false": case "no": case "off": case "0": return false;
	}
	return BAD_VALUE~;
}

fn long? IniDoc.get_int(&self, String section, String key) => self.get(section, key)!.to_long();
fn double? IniDoc.get_float(&self, String section, String key) => self.get(section, key)!.to_double();

<* Serialises the document (allocated). *>
fn String IniDoc.to_string(&self, Allocator allocator)
{
	DString out;
	out.init(allocator);
	bool first = true;
	foreach (&s : self.sections)
	{
		if (!first) out.append("\n");
		first = false;
		if (s.comment.len)
		{
			foreach (l : s.comment.tsplit("\n")) out.appendf("# %s\n", l);
		}
		if (s.name.len) out.appendf("[%s]\n", s.name);
		foreach (&e : s.entries) out.appendf("%s = %s\n", e.key, e.value);
	}
	return out.str_view();
}

// ---------------------------------------------------------------------------------------------
// Files

<* Writes a file atomically: to "<path>.tmp", then renamed over path, so a crash never leaves half a file. *>
fn void? write_atomic(String path, char[] data)
{
	@pool()
	{
		String tmp = string::tformat("%s.tmp", path);
		File f = file::open(tmp, "wb")!;
		if (catch err = f.write(data))
		{
			(void)f.close();
			return err~;
		}
		f.close()!;
		if (libc::rename(tmp.zstr_tcopy(), path.zstr_tcopy()) != 0) return io::GENERAL_ERROR~;
	};
}

fn void? IniDoc.save(&self, String path)
{
	@pool()
	{
		write_atomic(path, self.to_string(tmem))!;
	};
}

fn void? IniDoc.load(&self, String path)
{
	@pool()
	{
		char[] data = file::load_temp(path)!;
		self.parse((String)data);
	};
}

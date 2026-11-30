// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 A MIDI file's title and composer (D287, D288), from the first track's meta events: its track names are the title
 (a work and a movement: "Sonate KV 330 – 1. Satz"), its first text event is usually the composer (piano-midi.de:
 "Frederic Chopin"; not when it is the sequencer's name from the copyright line or a tempo marking), else a
 known composer's "Name: " in front of the title ("Mendelssohn: Lieder ohne Worte ..."). A known composer's surname in front of
 the title is dropped ("Chopin Prelude No. 6" → "Prelude No. 6").
*>
module mtrain::importer;
import mtrain::score;
import std::collections::list;

<* Words a tempo or character marking starts with: a text event starting so is not a composer. *>
const String[*] MARKING_WORDS @private = {
	"allegro", "allegretto", "andante", "andantino", "adagio", "adagietto", "moderato", "presto", "prestissimo",
	"largo", "larghetto", "lento", "vivace", "vivo", "grave", "tempo", "assai", "molto", "poco", "piu", "con", "non",
	"maestoso", "sostenuto", "agitato", "animato", "cantabile", "scherzo", "rondo", "menuetto", "allegrissimo",
};

struct MidiMeta
{
	String title;    // temp memory; "" = none
	String composer; // temp memory, canonical (D287); "" = none
}

<* Reads the first track's names and text events. Never fails: a broken file just gives less. *>
fn MidiMeta midi_meta(char[] data, uint format)
{
	List{String} names;
	names.tinit();
	List{String} texts;
	texts.tinit();
	String copyright = "";
	bool has_notes = false;
	MidiReader r = { data, 0 };
	if (data.len < 14) return {};
	r.pos = 4;
	uint hlen = r.be(4) ?? 6;
	r.pos = 8 + (sz)hlen;
	// The first MTrk chunk.
	while (r.pos + 8 <= data.len && (String)data[r.pos:4] != "MTrk")
	{
		r.pos += 4;
		r.pos += (sz)(r.be(4) ?? (uint)data.len);
	}
	if (r.pos + 8 <= data.len)
	{
		r.pos += 4;
		uint len = r.be(4) ?? 0;
		sz end = r.pos + len < data.len ? r.pos + len : data.len;
		uint running = 0;
		while (r.pos < end)
		{
			if (catch r.varlen()) break;
			uint? st = r.u8();
			if (catch st) break;
			uint status = st;
			if (status < 0x80)
			{
				if (running == 0) break;
				r.pos--;
				status = running;
			}
			else if (status < 0xF0)
			{
				running = status;
			}
			switch (status & 0xF0)
			{
				case 0x90:
					r.pos += 1;
					if (r.pos < data.len && data[r.pos] > 0) has_notes = true;
					r.pos += 1;
				case 0x80:
				case 0xA0:
				case 0xB0:
				case 0xE0:
					r.pos += 2;
				case 0xC0:
				case 0xD0:
					r.pos += 1;
				default:
					if (status == 0xFF)
					{
						uint? mtype = r.u8();
						uint? mlen = r.varlen();
						if (catch mtype, mlen) break;
						if (r.pos + mlen > data.len) break;
						char[] m = data[r.pos:mlen];
						r.pos += mlen;
						String text = clean_text(score::text_to_utf8(m, tmem));
						switch (mtype)
						{
							case 0x01: if (text.len) texts.push(text);
							case 0x02: copyright = text;
							case 0x03: if (text.len) names.push(text);
							case 0x2F: r.pos = end;
							default: break;
						}
						running = 0;
					}
					else if (status == 0xF0 || status == 0xF7)
					{
						r.pos += (sz)(r.varlen() ?? (uint)data.len);
						running = 0;
					}
					else
					{
						r.pos = end;
					}
			}
		}
	}
	MidiMeta out;
	out.title = "";
	out.composer = "";
	// The title: the first track's names when it is a conductor track (format 1) or the only track (format 0).
	if (format == 0 || !has_notes)
	{
		if (names.len() > 0) out.title = names[0];
		if (names.len() > 1 && names[1] != names[0] && !is_hand_name(names[1]))
		{
			out.title = string::tformat("%s – %s", names[0], names[1]);
		}
	}
	// The composer: the first text event, if it can be one.
	if (texts.len() > 0 && could_be_composer(texts[0], copyright)) out.composer = score::canonical_composer(texts[0]);
	// Else a known composer's "Name: " in front of the title.
	if (try colon = out.title.index_of(": "))
	{
		String prefix = out.title[:colon];
		String known = prefix.len <= 40 ? score::known_composer(prefix) : "";
		if (out.composer.len == 0) out.composer = known;
		if (known.len && known == out.composer || prefix == out.composer) out.title = out.title[colon + 2..].trim();
	}
	// A known composer's surname in front of the title.
	if (out.composer.len)
	{
		if (try space = out.title.index_of_char(' '))
		{
			String first = out.title[:space];
			if (score::known_composer(first) == out.composer) out.title = out.title[space + 1..].trim();
		}
	}
	return out;
}

<* Whitespace runs as one space ("Etude  No. 12" → "Etude No. 12"), trimmed, also of punctuation left in front
   (": Sonate in C", where a name was cut away). *>
fn String clean_text(String s) @private
{
	DString d;
	d.tinit();
	bool space = false;
	s = s.trim();
	while (s.len && (s[0] == ':' || s[0] == ';' || s[0] == ',' || s[0] == '-' || s[0] == ' ')) s = s[1..];
	foreach (c : s)
	{
		bool ws = c == ' ' || c == '\t' || c == '\r' || c == '\n';
		if (ws)
		{
			space = true;
			continue;
		}
		if (space) d.append_char(' ');
		space = false;
		d.append_char(c);
	}
	return d.str_view();
}

fn bool has_digit(String s) @private
{
	foreach (c : s) if (c >= '0' && c <= '9') return true;
	return false;
}

fn bool is_hand_name(String s) @private
{
	String l = s.to_lower_tcopy();
	return l.contains("right") || l.contains("left") || l.contains("rechts") || l.contains("links") || l == "piano";
}

<* A text event that names the composer: not the copyright holder, not a tempo marking, a short name. *>
fn bool could_be_composer(String t, String copyright) @private
{
	if (t.len == 0 || t.len > 80) return false;
	if (copyright.len && copyright.to_lower_tcopy().contains(t.to_lower_tcopy())) return false;
	String first = t;
	if (try sp = t.index_of_char(' ')) first = t[:sp];
	String f = score::fold_name(first, tmem);
	foreach (w : MARKING_WORDS) if (f == w) return false;
	if (score::known_composer(t).len) return true;
	if (has_digit(t) || t.contains(":")) return false;
	return t.tsplit(" ").len <= 4;
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::importer;
import mtrain::score;
import std::io;

faultdef UNKNOWN_FORMAT;

<* True if the file name has an extension import_file() understands (D04). *>
fn bool is_supported(String name)
{
	@pool()
	{
		String lower = name.to_lower_tcopy();
		foreach (ext : (String[*]){ ".mid", ".midi", ".kar", ".musicxml", ".xml", ".mxl" })
		{
			if (lower.ends_with(ext)) return true;
		}
	};
	return false;
}

<*
 Imports a MIDI or MusicXML (.musicxml, .xml, .mxl) file by its extension (D04). parts: what each part of a MIDI file
 does, as Score.parts_setup writes it ("" or one that doesn't fit the file: the defaults, D365).
*>
fn void? import_file(Score* score, String path, String parts = "")
{
	String lower = path.to_lower_tcopy();
	char[] data = file::load(mem, path)!;
	defer free(data);
	if (lower.ends_with(".mid") || lower.ends_with(".midi") || lower.ends_with(".kar"))
	{
		import_midi(score, data, parse_part_modes(parts))!;
		return;
	}
	if (lower.ends_with(".musicxml") || lower.ends_with(".xml"))
	{
		import_musicxml(score, (String)data)!;
		return;
	}
	if (lower.ends_with(".mxl"))
	{
		import_mxl(score, path)!;
		return;
	}
	return UNKNOWN_FORMAT~;
}

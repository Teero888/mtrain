// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::importer;
import mtrain::score;
import std::io;

faultdef UNKNOWN_FORMAT;

<* Imports a MIDI or MusicXML (.musicxml, .xml, .mxl) file by its extension (D04). *>
fn void? import_file(Score* score, String path)
{
	String lower = path.to_lower_tcopy();
	char[] data = file::load(mem, path)!;
	defer free(data);
	if (lower.ends_with(".mid") || lower.ends_with(".midi") || lower.ends_with(".kar"))
	{
		import_midi(score, data)!;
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

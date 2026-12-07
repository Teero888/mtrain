// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::score, mtrain::importer;
import std::io, std::collections::list;

<* `mtrain --inspect <file>`: imports a MIDI/MusicXML file and prints a summary (no window). *>
fn int inspect_file(String path)
{
	Score s;
	if (catch err = importer::import_file(&s, path))
	{
		io::eprintfn("import failed: %s", err);
		return 1;
	}
	defer s.free();
	int lo, hi;
	s.pitch_range(&lo, &hi);
	io::printfn("title:     %s", s.title);
	io::printfn("composer:  %s", s.composer);
	io::printfn("format:    %s, %d ticks per quarter", s.source.name, s.ppq);
	io::printfn("notes:     %d (right %d, left %d), range %d-%d", s.played_count(), s.count_hand(RIGHT), s.count_hand(LEFT), lo, hi);
	io::printfn("measures:  %d, tempo changes %d, pedal events %d", s.measures.len(), s.tempos.len(), s.pedals.len());
	io::printfn("duration:  %.1f s", s.duration_seconds());
	@pool()
	{
		DString clefs;
		clefs.tinit();
		foreach (&c : s.clefs)
		{
			if (clefs.len() < 400) clefs.appendf(" m%d/st%d:%s", s.measure_at(c.tick) + 1, c.staff, c.sign == G ? "G" : "F");
		}
		io::printfn("clefs:     %d rests %d%s", s.clefs.len(), s.rests.len(), clefs.str_view());
		if (s.source == MIDI) io::printfn("loose:     %.1f%% of the beats need finer than 16ths/sextuplets or fit no grid", s.loose_beats * 100);
	};
	// D365: the parts of a MIDI file with more than one instrument.
	if (s.parts.len() > 1)
	{
		double until = s.backing.len() ? s.tick_to_seconds(s.backing[s.backing.len() - 1].tick) : 0;
		io::printfn("parts:     %d, %d notes and %d events played along (to %.1f s)", s.parts.len(), s.backing.len(), s.backing_events.len(), until);
		foreach (&p : s.parts)
		{
			io::printfn("  %-6s track %2d ch %2d  %-22s %5d notes %3d-%-3d %s", p.mode.key, p.track, p.channel + 1,
			            p.drums() ? "Drums" : score::gm_name(p.program), p.notes, p.lo, p.hi, p.name);
		}
	}
	List{int} order = s.play_order(mem);
	defer order.free();
	io::printfn("play order: %d measures", order.len());
	for (sz i = 0; i < s.notes.len() && i < 12; i++)
	{
		Note* n = &s.notes[i];
		io::printfn("  t=%6.3fs m%-3s %-4s %s staff %d voice %d dur %d", s.tick_to_seconds(n.tick),
		            s.measures.len() ? s.measures[n.measure].number : "?", note_text(n),
		            n.hand == RIGHT ? "RH" : "LH", n.staff, n.voice, n.duration);
	}
	return 0;
}

fn String note_text(Note* n)
{
	const String STEPS = "CDEFGAB";
	String acc = n.alter == 1 ? "#" : (n.alter == -1 ? "b" : (n.alter == 2 ? "x" : (n.alter == -2 ? "bb" : "")));
	return string::tformat("%c%s%d", STEPS[n.step], acc, n.octave);
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Standard MIDI File importer (D04). Formats 0 and 1, PPQ timing (SMPTE files are rejected), running status,
 note on/off pairing, sustain pedal (CC64), tempo / time-signature / key-signature / name meta events; title and composer
 from the first track (midimeta.c3).
 Hands are assigned by importer::assign_hands (D23), then convert::to_sheet writes the notes as notation (D24).

 Parts (D365): the notes of one track on one channel are one part, an instrument. Each part is played by you (on the
 sheet), played along (Score.backing, with its program, controllers and pitch bends) or left out; by default the
 piano-family parts are played (or, without one, the part with the most notes) and the rest is played along.
*>
module mtrain::importer;
import mtrain::score, mtrain::convert;
import std::io, std::collections::list, std::math, std::sort;

faultdef NOT_MIDI, UNSUPPORTED_MIDI, TRUNCATED_MIDI;

struct MidiReader @private
{
	char[] data;
	sz pos;
}

fn uint? MidiReader.u8(&self)
{
	if (self.pos >= self.data.len) return TRUNCATED_MIDI~;
	return self.data[self.pos++];
}

fn uint? MidiReader.be(&self, int bytes)
{
	uint v = 0;
	for (int i = 0; i < bytes; i++) v = v << 8 | self.u8()!;
	return v;
}

<* Where a chunk of `len` bytes from here ends, at most the end of the data (no overflow where sz is 32 bits). *>
fn sz MidiReader.end_after(&self, uint len)
{
	usz left = self.data.len - (usz)self.pos;
	return (usz)len < left ? self.pos + (sz)len : (sz)self.data.len;
}

<* Skips `len` bytes, stopping at the end of the data. *>
fn void MidiReader.skip(&self, uint len)
{
	self.pos = self.end_after(len);
}

fn uint? MidiReader.varlen(&self)
{
	uint v = 0;
	for (int i = 0; i < 4; i++)
	{
		uint b = self.u8()!;
		v = v << 7 | (b & 0x7F);
		if (!(b & 0x80)) return v;
	}
	return TRUNCATED_MIDI~;
}

<* Per-track information used for hand assignment. *>
struct TrackInfo
{
	String name;      // temp memory
	int note_count;
	long pitch_sum;
}

struct OpenNote @private
{
	int track;
	char channel;
	char note;
	char velocity;
	long tick;
}

<* A note before hands are known. *>
struct RawNote
{
	long tick;
	long duration;
	char note;
	char velocity;
	char channel;
	int track;
}

fn void? import_midi(Score* score, char[] data, PartMode[] modes = {})
{
	MidiReader r = { data, 0 };
	if (data.len < 14 || (String)data[:4] != "MThd") return NOT_MIDI~;
	r.pos = 4;
	uint hlen = r.be(4)!;
	uint format = r.be(2)!;
	uint ntracks = r.be(2)!;
	uint division = r.be(2)!;
	if (division & 0x8000) return UNSUPPORTED_MIDI~; // SMPTE time code
	if (format > 1) return UNSUPPORTED_MIDI~;       // format 2 (independent sequences)
	r.pos = 8 + (sz)hlen;
	score.init(MIDI, (int)division);

	List{RawNote} raw;
	raw.tinit();
	List{TrackInfo} tracks;
	tracks.tinit();
	List{OpenNote} open;
	open.tinit();
	List{TimeSigAt} times;
	times.tinit();
	List{KeySigAt} keys;
	keys.tinit();
	List{BackingEvent} events; // programs, controllers and pitch bends of every channel, in file order
	events.tinit();

	for (uint t = 0; t < ntracks && r.pos + 8 <= data.len; t++)
	{
		bool is_track = (String)data[r.pos:4] == "MTrk";
		r.pos += 4;
		uint len = r.be(4)!;
		sz end = r.end_after(len);
		if (!is_track)
		{
			r.pos = end; // unknown chunk
			continue;
		}
		TrackInfo info = { .name = "" };
		long tick = 0;
		uint running = 0;
		while (r.pos < end)
		{
			tick += r.varlen()!;
			uint status = r.u8()!;
			if (status < 0x80)
			{
				// Running status: reuse the previous status byte, this byte is data.
				if (running == 0) return TRUNCATED_MIDI~;
				r.pos--;
				status = running;
			}
			else if (status < 0xF0)
			{
				running = status;
			}
			uint kind = status & 0xF0;
			char ch = (char)(status & 0x0F);
			switch (kind)
			{
				case 0x80:
				case 0x90:
					char note = (char)r.u8()!;
					char vel = (char)r.u8()!;
					if (kind == 0x90 && vel > 0)
					{
						open.push({ (int)t, ch, note, vel, tick });
						break;
					}
					// Note off: close the oldest open note with the same track/channel/pitch.
					foreach (i, &o : open)
					{
						if (o.track == (int)t && o.channel == ch && o.note == note)
						{
							raw.push({ o.tick, tick - o.tick, note, o.velocity, ch, (int)t });
							info.note_count++;
							info.pitch_sum += note;
							open.remove_at(i);
							break;
						}
					}
				case 0xA0:
					r.pos += 2;
				case 0xE0:
					char lsb = (char)r.u8()!;
					char msb = (char)r.u8()!;
					events.push({ tick, ch, BEND, lsb & 0x7F, msb & 0x7F, (int)events.len() });
				case 0xB0:
					char ctrl = (char)r.u8()!;
					char val = (char)r.u8()!;
					events.push({ tick, ch, CONTROL, ctrl, val, (int)events.len() });
				case 0xC0:
					char prog = (char)r.u8()!;
					events.push({ tick, ch, PROGRAM, prog & 0x7F, 0, (int)events.len() });
				case 0xD0:
					r.pos += 1;
				default:
					// 0xF0 system messages
					if (status == 0xFF)
					{
						uint mtype = r.u8()!;
						uint mlen = r.varlen()!;
						if (r.pos + (sz)mlen > data.len) return TRUNCATED_MIDI~;
						char[] m = data[r.pos:mlen];
						r.pos += (sz)mlen;
						switch (mtype)
						{
							case 0x03: // track name
								// Older files write text in Windows-1252 ("Fantasie \xFCber"): stored as UTF-8.
								info.name = score::text_to_utf8(m, tmem);
							case 0x51: // tempo
								if (mlen == 3) score.tempos.push({ tick, (double)((uint)m[0] << 16 | (uint)m[1] << 8 | m[2]) });
							case 0x58: // time signature
								if (mlen >= 2) times.push({ tick, { m[0], (char)(1 << m[1]) } });
							case 0x59: // key signature
								if (mlen >= 2) keys.push({ tick, { (ichar)m[0], m[1] == 1 } });
							case 0x2F: // end of track
								r.pos = end;
							default:
								break;
						}
						running = 0;
					}
					else if (status == 0xF0 || status == 0xF7)
					{
						r.skip(r.varlen()!);
						running = 0;
					}
					else
					{
						return UNSUPPORTED_MIDI~;
					}
			}
		}
		// Notes still open at the end of the track end there.
		for (sz i = open.len(); i > 0; i--)
		{
			OpenNote* o = &open[i - 1];
			if (o.track != (int)t) continue;
			raw.push({ o.tick, math::max(tick - o.tick, 1L), o.note, o.velocity, o.channel, (int)t });
			info.note_count++;
			info.pitch_sum += o.note;
			open.remove_at(i - 1);
		}
		tracks.push(info);
		r.pos = end;
	}

	// D288: title and composer from the first track's meta events.
	MidiMeta meta = midi_meta(data, format);
	score.set_title(meta.title);
	score.set_composer(meta.composer);
	build_measures_from_signatures(score, times.array_view(), keys.array_view(), raw_end(raw.array_view()));
	// D365: the parts; the notes you play go on, those played along to the backing.
	sort::quicksort(events.array_view(), fn int(BackingEvent* a, BackingEvent* b) {
		if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
		return a.seq - b.seq;
	});
	List{RawNote} played = split_parts(score, raw.array_view(), events.array_view(), tracks.array_view(), modes);
	foreach (&t : tracks)
	{
		t.note_count = 0;
		t.pitch_sum = 0;
	}
	foreach (&rn : played)
	{
		if (rn.track >= tracks.len()) continue;
		tracks[rn.track].note_count++;
		tracks[rn.track].pitch_sum += rn.note;
	}
	raw = played;
	foreach (&rn : raw)
	{
		Note n = { .tick = rn.tick, .duration = rn.duration, .midi = rn.note, .velocity = rn.velocity, .voice = 1 };
		score.notes.push(n);
	}
	score.sort();
	score.assign_measures();
	// Spell from the key signature in force at each note.
	foreach (&n : score.notes) score::spell(n, score.measures.len() ? score.measures[n.measure].key : {});
	assign_hands(score, raw.array_view(), tracks.array_view());
	// D24: played notes become written notation (each note keeps its played timing, D151).
	convert::to_sheet(score, keys.len() > 0);
}

fn long raw_end(RawNote[] raw) @private
{
	long end = 0;
	foreach (&n : raw) end = math::max(end, n.tick + n.duration);
	return end;
}

struct TimeSigAt
{
	long tick;
	TimeSig sig;
}

struct KeySigAt
{
	long tick;
	KeySig key;
}

<* Bar lines from time-signature changes (MIDI has no measures). Default 4/4, C major. *>
fn void build_measures_from_signatures(Score* score, TimeSigAt[] times, KeySigAt[] keys, long end_tick)
{
	TimeSig ts = { 4, 4 };
	KeySig ks = {};
	long tick = 0;
	int number = 1;
	sz ti = 0;
	sz ki = 0;
	if (end_tick <= 0) end_tick = 1;
	while (tick < end_tick)
	{
		while (ti < times.len && times[ti].tick <= tick) ts = times[ti++].sig;
		while (ki < keys.len && keys[ki].tick <= tick) ks = keys[ki++].key;
		if (ts.beats == 0 || ts.beat_type == 0) ts = { 4, 4 };
		long len = (long)score.ppq * 4 * ts.beats / ts.beat_type;
		// A signature change in the middle of a bar starts a new bar there.
		if (ti < times.len && times[ti].tick < tick + len && times[ti].tick > tick) len = times[ti].tick - tick;
		score.measures.push({ .tick = tick, .length = len, .time = ts, .key = ks,
		                      .number = string::format(mem, "%d", number), .ending = "".copy(mem) });
		tick += len;
		number++;
	}
}

// ---------------------------------------------------------------------------------------------
// Parts (D365)

const char[*] BACKING_CONTROLLERS = { 1, 6, 7, 10, 11, 38, 64, 91, 100, 101 }; // what a part played along keeps

fn bool backing_controller(char c) @private
{
	foreach (b : BACKING_CONTROLLERS) if (b == c) return true;
	return false;
}

<* splitmix64's finalizer: every bit of x moves every bit of the result. *>
fn ulong mix64(ulong x) @private
{
	x += 0x9E3779B97F4A7C15;
	x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9;
	x = (x ^ (x >> 27)) * 0x94D049BB133111EB;
	return x ^ (x >> 31);
}

<* The part of a track's notes on a channel, -1 none. *>
fn int find_part(Part[] parts, int track, char channel) @private
{
	foreach (i, &p : parts) if (p.track == track && p.channel == channel) return (int)i;
	return -1;
}

<* The program a channel has at tick: the last change up to it, else its first change, else 0 (General MIDI's default). *>
fn char program_at(BackingEvent[] events, char channel, long tick) @private
{
	int found = -1;
	foreach (e : events)
	{
		if (e.kind != PROGRAM || e.channel != channel) continue;
		if (e.tick > tick && found >= 0) break;
		found = e.a;
		if (e.tick > tick) break;
	}
	return found >= 0 ? (char)found : 0;
}

<*
 D365: the modes by default: the piano-family parts are played, the rest played along; without a piano-family part,
 the part with the most notes is played (a bass or drum part only when there is nothing else). One part is always played.
*>
fn void default_part_modes(Part[] parts)
{
	bool keyboard = false;
	bool pitched = false;
	foreach (&p : parts)
	{
		if (p.drums()) continue;
		pitched = true;
		if (score::gm_keyboard(p.program)) keyboard = true;
	}
	// The part with the most notes, a bass (General MIDI 32-39) only when there is nothing else.
	int busiest = -1;
	for (int pass = 0; pass < 2 && busiest < 0; pass++)
	{
		foreach (i, &p : parts)
		{
			if (pitched && p.drums()) continue;
			if (pass == 0 && !p.drums() && p.program >= 32 && p.program < 40) continue;
			if (busiest < 0 || p.notes > parts[busiest].notes) busiest = (int)i;
		}
	}
	foreach (i, &p : parts)
	{
		bool play = keyboard ? !p.drums() && score::gm_keyboard(p.program) : (int)i == busiest;
		p.mode = play ? PLAY : LISTEN;
	}
}

<* A drum part is only played in a file with nothing else. *>
fn bool part_playable(Part[] parts, sz i)
{
	if (!parts[i].drums()) return true;
	foreach (&p : parts) if (!p.drums()) return false;
	return true;
}

<*
 Finds the parts of raw (into score.parts, an exact copy of an earlier part on the same channel left out), sets
 their modes (modes when it fits them, else the defaults), puts the notes and events of the parts played along into
 score.backing and score.backing_events, and the pedal and controllers of the channels played (and of channels
 without notes) into score.pedals and score.controls. Returns the notes to play (temp memory).
*>
fn List{RawNote} split_parts(Score* score, RawNote[] raw, BackingEvent[] events, TrackInfo[] tracks, PartMode[] modes) @private
{
	List{Part} found;
	found.tinit();
	foreach (&rn : raw)
	{
		if (find_part(found.array_view(), rn.track, rn.channel) >= 0) continue;
		found.push({ .track = rn.track, .channel = rn.channel, .lo = 127, .hi = 0 });
	}
	sort::quicksort(found.array_view(), fn int(Part* a, Part* b) => a.track != b.track ? a.track - b.track : (int)a.channel - (int)b.channel);
	sz n = found.len();
	long[] first = mem::talloc_array(long, n);
	ulong[] digest = mem::temp_array(ulong, n);
	digest[..] = 0;
	foreach (&f : first) *f = long::max;
	int[] part_of = mem::talloc_array(int, raw.len);
	foreach (i, &rn : raw)
	{
		int pi = find_part(found.array_view(), rn.track, rn.channel);
		part_of[i] = pi;
		Part* p = &found[pi];
		p.notes++;
		p.lo = math::min(p.lo, rn.note);
		p.hi = math::max(p.hi, rn.note);
		first[pi] = math::min(first[pi], rn.tick);
		// Order-independent, so a copy is found whatever order its notes ended in.
		digest[pi] += mix64(mix64(mix64((ulong)rn.tick) ^ (ulong)rn.duration) ^ (ulong)rn.note);
	}
	// An exact copy of an earlier part on the same channel (it would only sound twice as loud) is left out.
	bool[] copy = mem::temp_array(bool, n);
	copy[..] = false;
	for (sz i = 0; i < n; i++)
	{
		for (sz j = 0; j < i; j++)
		{
			if (copy[j] || found[j].channel != found[i].channel || found[j].notes != found[i].notes || digest[j] != digest[i]) continue;
			copy[i] = true;
			break;
		}
	}
	int[] index = mem::talloc_array(int, n); // found -> score.parts (-1: a copy)
	foreach (i, &p : found)
	{
		index[i] = -1;
		if (copy[i]) continue;
		p.program = program_at(events, p.channel, first[i]);
		p.name = (p.track < tracks.len ? tracks[p.track].name : "").trim(" \t\0").copy(mem); // some names end in NULs
		index[i] = (int)score.parts.len();
		score.parts.push(*p);
	}
	Part[] parts = score.parts.array_view();
	bool fits = modes.len == parts.len;
	bool any_play = false;
	foreach (i, m : modes)
	{
		if (!fits) break;
		if (m == PLAY && !part_playable(parts, i)) fits = false;
		if (m == PLAY) any_play = true;
	}
	if (fits && any_play)
	{
		foreach (i, &p : parts) p.mode = modes[i];
	}
	else
	{
		default_part_modes(parts);
	}

	List{RawNote} played;
	played.tinit();
	bool[16] ch_play;
	bool[16] ch_back;
	bool[16] ch_notes;
	foreach (i, &rn : raw)
	{
		int pi = index[part_of[i]];
		if (pi < 0) continue;
		ch_notes[rn.channel] = true;
		switch (parts[pi].mode)
		{
			case PLAY:
				played.push(*rn);
				ch_play[rn.channel] = true;
			case LISTEN:
				score.backing.push({ rn.tick, rn.duration, rn.note, rn.velocity, rn.channel });
				ch_back[rn.channel] = true;
			case MUTED:
				break;
		}
	}
	sort::quicksort(score.backing.array_view(), fn int(BackingNote* a, BackingNote* b) {
		if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
		return (int)a.midi - (int)b.midi;
	});
	// Each channel played along starts with its program (a file may set it after its first note, or not at all).
	for (char c = 0; c < 16; c++)
	{
		if (!ch_back[c]) continue;
		bool at_start = false;
		foreach (e : events)
		{
			if (e.tick > 0) break;
			if (e.kind == PROGRAM && e.channel == c) at_start = true;
		}
		if (!at_start) score.backing_events.push({ 0, c, PROGRAM, program_at(events, c, 0), 0, -1 });
	}
	foreach (e : events)
	{
		char c = e.channel;
		bool hands = ch_play[c] || !ch_notes[c];
		if (hands && e.kind == CONTROL)
		{
			if (e.a == 64) score.pedals.push({ e.tick, e.b >= 64 });
			if (score::is_file_controller(e.a)) score.controls.push({ e.tick, e.a, e.b, (int)score.controls.len() });
		}
		if (!ch_back[c]) continue;
		if (e.kind == CONTROL && !backing_controller(e.a)) continue;
		score.backing_events.push(e);
	}
	sort::quicksort(score.backing_events.array_view(), fn int(BackingEvent* a, BackingEvent* b) {
		if (a.tick != b.tick) return a.tick < b.tick ? -1 : 1;
		return a.seq - b.seq;
	});
	return played;
}

<* D365: modes as written in a piece's setup ("play,listen,muted"); unknown words are skipped (temp memory). *>
fn PartMode[] parse_part_modes(String text)
{
	List{PartMode} out;
	out.tinit();
	if (!text.trim().len) return {};
	foreach (word : text.tsplit(","))
	{
		foreach (m : PartMode::values)
		{
			if (m.key == word.trim()) out.push(m);
		}
	}
	return out.array_view();
}

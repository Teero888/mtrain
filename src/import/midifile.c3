// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Standard MIDI File importer (D04). Formats 0 and 1, PPQ timing (SMPTE files are rejected), running status,
 note on/off pairing, sustain pedal (CC64), tempo / time-signature / key-signature / name meta events.
 Hands are assigned by importer::assign_hands (D23), then convert::to_sheet writes the notes as notation (D24).
*>
module mtrain::importer;
import mtrain::score, mtrain::convert;
import std::io, std::collections::list, std::math;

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

fn void? import_midi(Score* score, char[] data)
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

	for (uint t = 0; t < ntracks && r.pos + 8 <= data.len; t++)
	{
		bool is_track = (String)data[r.pos:4] == "MTrk";
		r.pos += 4;
		uint len = r.be(4)!;
		sz end = math::min(r.pos + len, data.len);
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
				case 0xE0:
					r.pos += 2;
				case 0xB0:
					char ctrl = (char)r.u8()!;
					char val = (char)r.u8()!;
					if (ctrl == 64) score.pedals.push({ tick, val >= 64 });
					if (score::is_file_controller(ctrl)) score.controls.push({ tick, ctrl, val, (int)score.controls.len() });
				case 0xC0:
				case 0xD0:
					r.pos += 1;
				default:
					// 0xF0 system messages
					if (status == 0xFF)
					{
						uint mtype = r.u8()!;
						uint mlen = r.varlen()!;
						if (r.pos + mlen > data.len) return TRUNCATED_MIDI~;
						char[] m = data[r.pos:mlen];
						r.pos += mlen;
						switch (mtype)
						{
							case 0x03: // track name
								// Older files write text in Windows-1252 ("Fantasie \xFCber"): stored as UTF-8.
								info.name = score::text_to_utf8(m, tmem);
								if (t == 0 && score.title.len == 0 && format == 0) score.set_title(info.name);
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
						r.pos += r.varlen()!;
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

	// Title: first track name of a format 1 file if it looks like a title (not "Piano right").
	if (format == 1 && tracks.len() > 0 && tracks[0].note_count == 0 && tracks[0].name.len && score.title.len == 0)
	{
		score.set_title(tracks[0].name);
	}
	build_measures_from_signatures(score, times.array_view(), keys.array_view(), raw_end(raw.array_view()));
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

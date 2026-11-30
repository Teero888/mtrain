// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// The raw MIDI byte parser used by byte-stream backends (Android's AMidi).
module mtrain::midi_parser_test;
import mtrain::midi;

<* Feeds all bytes; returns the completed messages. *>
fn MidiEvent[] feed(MidiParser* p, char[] bytes)
{
	MidiEvent[] out = mem::temp_array(MidiEvent, bytes.len);
	usz n = 0;
	foreach (b : bytes)
	{
		MidiEvent ev;
		if (p.feed(b, &ev)) out[n++] = ev;
	}
	return out[:n];
}

fn void note_on_and_running_status() @test
{
	MidiParser p;
	MidiEvent[] evs = feed(&p, { 0x91, 60, 100, 62, 0, 0xFE, 64, 90 }); // running status, active sensing between
	assert(evs.len == 3);
	assert(evs[0].kind == NOTE_ON && evs[0].channel == 1 && evs[0].data1 == 60 && evs[0].data2 == 100);
	assert(evs[1].is_note_off() && evs[1].data1 == 62, "velocity 0 is a note off");
	assert(evs[2].data1 == 64 && evs[2].data2 == 90);
}

fn void one_byte_messages_and_bend() @test
{
	MidiParser p;
	MidiEvent[] evs = feed(&p, { 0xC0, 5, 0xD2, 77, 0xE0, 0x00, 0x40, 0xE0, 0x7F, 0x7F, 0xB0, 64, 127 });
	assert(evs.len == 5);
	assert(evs[0].kind == PROGRAM && evs[0].data1 == 5);
	assert(evs[1].kind == CHANNEL_PRESSURE && evs[1].channel == 2 && evs[1].data1 == 77);
	assert(evs[2].kind == PITCH_BEND && evs[2].bend == 0, "centre");
	assert(evs[3].bend == 8191, "top");
	assert(evs[4].kind == CONTROL && evs[4].data1 == 64 && evs[4].data2 == 127);
}

fn void sysex() @test
{
	MidiParser p;
	MidiEvent[] evs = feed(&p, { 0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7, 0x90, 60, 1 });
	assert(evs.len == 2);
	assert(evs[0].kind == SYSEX && evs[0].sysex_len == 6 && evs[0].sysex[1] == 0x7E && evs[0].sysex[5] == 0xF7);
	assert(evs[1].kind == NOTE_ON && evs[1].data1 == 60);
	// An unterminated SysEx is dropped by the next status byte, which still counts.
	evs = feed(&p, { 0xF0, 1, 2, 0x80, 60, 0 });
	assert(evs.len == 1 && evs[0].kind == NOTE_OFF);
	// System common messages cancel running status.
	evs = feed(&p, { 0x90, 60, 1, 0xF3, 2, 61, 1 });
	assert(evs.len == 1);
}

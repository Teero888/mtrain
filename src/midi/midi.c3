// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Platform-neutral MIDI types (D07). Each backend defines the Midi struct with the same API: alsa.c3 on the ALSA
 sequencer (Linux), android.c3 on MidiManager + AMidi (D325). The methods below work on the fields all backends
 share (sources, to_main, blocked_notes, keys_muted).
*>
module mtrain::midi;
import std::atomic, std::io, std::math;

enum MidiKind : char
{
	NOTE_ON,
	NOTE_OFF,
	POLY_PRESSURE,
	CONTROL,
	PROGRAM,
	CHANNEL_PRESSURE,
	PITCH_BEND,
	SYSEX,           // D118: a complete system-exclusive message (F0 ... F7)
}

const int SYSEX_MAX = 64; // bytes kept per SysEx message; longer messages (e.g. dumps) can't be bound

<* One incoming MIDI message. time_ns is CLOCK_MONOTONIC (same clock as std::time::clock::now()). *>
struct MidiEvent
{
	long time_ns;
	MidiKind kind;
	char channel;    // 0-15
	char data1;      // note, controller, program or pressure
	char data2;      // velocity or controller value
	short bend;      // PITCH_BEND only: -8192..8191
	char src_client; // backend address of the sending port
	char src_port;
	ushort sysex_len;  // SYSEX: length of the whole message (only the first SYSEX_MAX bytes are kept)
	char[SYSEX_MAX] sysex;
}

<* The kept bytes of a SysEx message. *>
fn char[] MidiEvent.sysex_bytes(&self) => self.sysex[:math::min((int)self.sysex_len, SYSEX_MAX)];

fn bool MidiEvent.is_note_on(&self) => self.kind == NOTE_ON && self.data2 > 0;
fn bool MidiEvent.is_note_off(&self) => self.kind == NOTE_OFF || (self.kind == NOTE_ON && self.data2 == 0);

<* Human-readable description, e.g. "note on  ch1  60 vel 100". *>
fn String MidiEvent.describe(&self, Allocator allocator)
{
	switch (self.kind)
	{
		case NOTE_ON: return string::format(allocator, "note on    ch%d  %-4s vel %d", self.channel + 1, note_name(self.data1), self.data2);
		case NOTE_OFF: return string::format(allocator, "note off   ch%d  %-4s vel %d", self.channel + 1, note_name(self.data1), self.data2);
		case POLY_PRESSURE: return string::format(allocator, "poly press ch%d  %-4s %d", self.channel + 1, note_name(self.data1), self.data2);
		case CONTROL: return string::format(allocator, "control    ch%d  cc%d = %d", self.channel + 1, self.data1, self.data2);
		case PROGRAM: return string::format(allocator, "program    ch%d  %d", self.channel + 1, self.data1);
		case CHANNEL_PRESSURE: return string::format(allocator, "ch press   ch%d  %d", self.channel + 1, self.data1);
		case PITCH_BEND: return string::format(allocator, "pitch bend ch%d  %d", self.channel + 1, self.bend);
		case SYSEX:
			@pool()
			{
				DString d;
				d.tinit();
				foreach (i, b : self.sysex_bytes())
				{
					if (i == 16)
					{
						d.append(" ...");
						break;
					}
					d.appendf(i ? " %02X" : "%02X", b);
				}
				return string::format(allocator, "sysex      %s  (%d bytes)", d.str_view(), self.sysex_len);
			};
	}
}

const String[12] NOTE_NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };

<* "C4" for MIDI note 60 (scientific pitch notation). *>
fn String note_name(int note) => string::tformat("%s%d", NOTE_NAMES[note % 12], note / 12 - 1);

<* A MIDI source the app can read from. *>
struct MidiPort
{
	int client;
	int port;
	String client_name;
	String port_name;
	bool connected;
	bool in_use;     // Windows: it could not be opened because another program has it
}

fn void MidiPort.free(&self)
{
	free(self.client_name);
	free(self.port_name);
}

<* "Launchkey MK4 49:Launchkey MK4 49 MIDI In": stable across reconnects, used by bindings (D16). A port named like its
   device (Android's single-port devices) is just the name. *>
fn String MidiPort.full_name(&self, Allocator allocator)
{
	if (self.port_name == self.client_name) return self.client_name.copy(allocator);
	return string::format(allocator, "%s:%s", self.client_name, self.port_name);
}

// ---------------------------------------------------------------------------------------------
// Lock-free single-producer / single-consumer ring buffer for events between threads.

const uint QUEUE_SIZE = 4096; // power of two

struct EventQueue
{
	MidiEvent[QUEUE_SIZE] buf;
	Atomic{uint} head; // written by the producer
	Atomic{uint} tail; // written by the consumer
	Atomic{uint} dropped;
}

<* Producer side. Returns false (and counts a drop) when full. *>
fn bool EventQueue.push(&self, MidiEvent ev)
{
	uint head = self.head.load(RELAXED);
	uint tail = self.tail.load(ACQUIRE);
	if (head - tail >= QUEUE_SIZE)
	{
		self.dropped.add(1);
		return false;
	}
	self.buf[head & (QUEUE_SIZE - 1)] = ev;
	self.head.store(head + 1, RELEASE);
	return true;
}

<* Consumer side. *>
fn bool EventQueue.pop(&self, MidiEvent* out)
{
	uint tail = self.tail.load(RELAXED);
	uint head = self.head.load(ACQUIRE);
	if (tail == head) return false;
	*out = self.buf[tail & (QUEUE_SIZE - 1)];
	self.tail.store(tail + 1, RELEASE);
	return true;
}

fn uint EventQueue.len(&self) => self.head.load(ACQUIRE) - self.tail.load(ACQUIRE);

// ---------------------------------------------------------------------------------------------
// Shared by the backends

faultdef SEQ_OPEN_FAILED, SEQ_PORT_FAILED, SEQ_CONNECT_FAILED, THREAD_FAILED;

<* Returns false to keep a newly found source disconnected. *>
alias SourceFilter = fn bool(void* user, MidiPort* port);

<* A note that must not reach the synth: bound to an action (D16), or pressed while the keys are muted (D393). *>
fn bool Midi.note_blocked(&self, MidiEvent* ev)
{
	if (ev.is_note_on() && self.keys_muted.load(RELAXED)) return true;
	if (ev.kind != NOTE_ON && ev.kind != NOTE_OFF) return false;
	int bit = ev.channel * 128 + ev.data1;
	return (self.blocked_notes[bit / 64].load(RELAXED) >> (bit % 64)) & 1 != 0;
}

<* Notes bound to actions (bit = channel * 128 + note); set from the main thread whenever bindings change. *>
fn void Midi.set_blocked_notes(&self, ulong[32]* bits)
{
	for (int i = 0; i < 32; i++) self.blocked_notes[i].store((*bits)[i], RELAXED);
}

<* Pops the next event for the main thread. *>
fn bool Midi.poll_event(&self, MidiEvent* out) => self.to_main.pop(out);

<* Finds the source a received event came from (null if unknown). *>
fn MidiPort* Midi.port_of(&self, MidiEvent* ev)
{
	foreach (&p : self.sources)
	{
		if (p.client == ev.src_client && p.port == ev.src_port) return p;
	}
	return null;
}

// ---------------------------------------------------------------------------------------------
// Raw MIDI bytes -> events (backends that receive a byte stream, such as Android's AMidi)

const int PARSER_SYSEX_MAX = 4096; // longest SysEx message assembled; longer ones are dropped

<* Parses a MIDI 1.0 byte stream: running status, real-time bytes between data (ignored), SysEx (D118). *>
struct MidiParser
{
	char status;      // running status (0: none)
	char[2] data;
	int count;        // data bytes collected for the current message
	bool in_sysex;
	uint sysex_len;
	char[PARSER_SYSEX_MAX] sysex;
}

<* Feeds one byte; returns true when it completes a message, which is written to out (kind, channel, data, bend,
   SysEx). The caller fills in the time and source. *>
fn bool MidiParser.feed(&self, char b, MidiEvent* out)
{
	if (b >= 0xF8) return false; // real time (clock, active sensing, ...)
	if (self.in_sysex)
	{
		if (b == 0xF7)
		{
			self.in_sysex = false;
			if (self.sysex_len >= PARSER_SYSEX_MAX) return false;
			self.sysex[self.sysex_len++] = b;
			out.kind = SYSEX;
			out.sysex_len = (ushort)self.sysex_len;
			usz keep = math::min(self.sysex_len, (uint)SYSEX_MAX);
			out.sysex[:keep] = self.sysex[:keep];
			return true;
		}
		if (b < 0x80)
		{
			if (self.sysex_len < PARSER_SYSEX_MAX) self.sysex[self.sysex_len] = b;
			self.sysex_len++;
			return false;
		}
		self.in_sysex = false; // a status byte ends an unterminated SysEx; it is dropped
	}
	if (b == 0xF0)
	{
		self.in_sysex = true;
		self.sysex_len = 1;
		self.sysex[0] = b;
		self.status = 0;
		return false;
	}
	if (b >= 0xF0)
	{
		self.status = 0; // system common messages are ignored and cancel running status
		return false;
	}
	if (b >= 0x80)
	{
		self.status = b;
		self.count = 0;
		return false;
	}
	if (self.status == 0) return false;
	self.data[self.count++] = b;
	char type = self.status & 0xF0;
	int need = type == 0xC0 || type == 0xD0 ? 1 : 2;
	if (self.count < need) return false;
	self.count = 0;
	out.channel = self.status & 0x0F;
	out.data1 = self.data[0];
	out.data2 = need == 2 ? self.data[1] : 0;
	switch (type)
	{
		case 0x80: out.kind = NOTE_OFF;
		case 0x90: out.kind = NOTE_ON;
		case 0xA0: out.kind = POLY_PRESSURE;
		case 0xB0: out.kind = CONTROL;
		case 0xC0: out.kind = PROGRAM;
		case 0xD0: out.kind = CHANNEL_PRESSURE;
		default:
			out.kind = PITCH_BEND;
			out.bend = (short)(((int)self.data[1] << 7 | self.data[0]) - 8192);
			out.data1 = 0;
			out.data2 = 0;
	}
	return true;
}

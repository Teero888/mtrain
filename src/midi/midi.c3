// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Platform-neutral MIDI types (D07). The Linux backend (alsa.c3) implements them on the ALSA sequencer;
 Windows/macOS backends can be added later behind the same API.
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
}

fn void MidiPort.free(&self)
{
	free(self.client_name);
	free(self.port_name);
}

<* "Launchkey MK4 49:Launchkey MK4 49 MIDI In": stable across reconnects, used by bindings (D16). *>
fn String MidiPort.full_name(&self, Allocator allocator) => string::format(allocator, "%s:%s", self.client_name, self.port_name);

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

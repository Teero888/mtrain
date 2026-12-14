// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Android backend (D325): MidiManager (Java, MidiBridge.java) finds and opens USB and Bluetooth MIDI devices, the NDK's
 AMidi reads them (csrc/android_midi.c). Each device is a "client" (its slot), each of its output ports a "port", as on
 ALSA. A reader thread polls the open ports, parses the bytes (MidiParser) and queues the events like alsa.c3 does.
 Messages are timestamped by Android with System.nanoTime(), which is CLOCK_MONOTONIC like clock::now().
*>
module mtrain::midi @feat(ANDROID);
import std::io, std::math, std::atomic, std::thread, std::time::clock, std::collections::list;

extern fn CInt mt_amidi_version();
extern fn CInt mt_amidi_device(CInt slot, char* name, CInt cap, CInt* outs, CInt* ins);
extern fn CInt mt_amidi_set_open(CInt slot, CInt port, CInt on);
extern fn CInt mt_amidi_receive(CInt slot, CInt port, char* buf, CInt cap, long* time_ns);
extern fn void mt_amidi_send(char* bytes, CInt len);

const int SLOTS = 32; // as csrc/android_midi.c
const int PORTS = 16;

struct Midi
{
	int client_id; // shown by the MIDI monitor; Android has no sequencer client of ours
	int in_port;
	int out_port;
	Mutex lock;              // guards open and parsers between the reader thread and the main thread
	Thread thread;
	Atomic{bool} running;
	Atomic{bool} ports_changed; // set by the reader thread when MidiBridge reports a device change
	Atomic{ulong} received;
	EventQueue to_main;      // all events, for the game/UI
	EventQueue* to_audio;    // optional second consumer (live playing through the synth); set once at startup
	Atomic{bool} audio_enabled;
	Atomic{ulong}[32] blocked_notes; // bit ch*128+note: bound to an action, never sent to the synth (D16)
	Atomic{bool} keys_muted; // keys pressed don't reach the synth (the calibration wizard, D393); releases still do
	List{MidiPort} sources;  // main thread only
	bool auto_connect;
	SourceFilter filter;
	void* filter_user;
	int seen_version;        // reader thread only
	bool[PORTS][SLOTS] open;
	MidiParser[PORTS][SLOTS]* parsers;
}

fn void? Midi.init(&self, String client_name = "mtrain", SourceFilter filter = null, void* filter_user = null,
                   bool auto_connect = true)
{
	*self = {};
	self.auto_connect = auto_connect;
	self.filter = filter;
	self.filter_user = filter_user;
	self.sources.init(mem);
	self.parsers = mem::new(MidiParser[PORTS][SLOTS]);
	self.lock.init()!;
	self.seen_version = mt_amidi_version();
	self.running.store(true);
	if (catch self.thread.create(&reader_thread, self))
	{
		self.running.store(false);
		free(self.parsers);
		return THREAD_FAILED~;
	}
	self.rescan();
}

fn void Midi.destroy(&self)
{
	if (!self.parsers) return;
	self.running.store(false);
	(void)self.thread.join();
	for (int s = 0; s < SLOTS; s++)
	{
		for (int p = 0; p < PORTS; p++)
		{
			if (self.open[s][p]) mt_amidi_set_open(s, p, 0);
		}
	}
	foreach (&p : self.sources) p.free();
	self.sources.free();
	self.lock.destroy();
	free(self.parsers);
	self.parsers = null;
}

fn int reader_thread(void* arg) @private
{
	Midi* m = arg;
	char[1024] buf;
	while (m.running.load())
	{
		int v = mt_amidi_version();
		if (v != m.seen_version)
		{
			m.seen_version = v;
			m.ports_changed.store(true);
		}
		m.lock.lock();
		for (int s = 0; s < SLOTS; s++)
		{
			for (int p = 0; p < PORTS; p++)
			{
				if (!m.open[s][p]) continue;
				for (;;)
				{
					long t;
					CInt n = mt_amidi_receive(s, p, &buf, (CInt)buf.len, &t);
					if (n <= 0) break;
					m.handle_bytes(s, p, buf[:n], t);
				}
			}
		}
		m.lock.unlock();
		thread::sleep_ms(1);
	}
	return 0;
}

fn void Midi.handle_bytes(&self, int slot, int port, char[] bytes, long time_ns)
{
	MidiParser* parser = &(*self.parsers)[slot][port];
	foreach (b : bytes)
	{
		MidiEvent out;
		if (!parser.feed(b, &out)) continue;
		out.time_ns = time_ns > 0 ? time_ns : (long)clock::now();
		out.src_client = (char)slot;
		out.src_port = (char)port;
		self.received.add(1);
		self.to_main.push(out);
		if (out.kind == SYSEX) continue; // the synth gets notes, controllers and bends only
		if (self.to_audio && self.audio_enabled.load(RELAXED) && !self.note_blocked(&out)) self.to_audio.push(out);
	}
}

<* Rebuilds the list of sources from the open devices; new ones are connected when auto_connect is on. *>
fn void Midi.rescan(&self)
{
	self.ports_changed.store(false);
	List{MidiPort} found;
	found.init(mem);
	char[128] name;
	for (int s = 0; s < SLOTS; s++)
	{
		CInt outs;
		CInt ins;
		if (!mt_amidi_device(s, &name, (CInt)name.len, &outs, &ins))
		{
			// A device that went away: its ports are closed already.
			self.lock.lock();
			for (int p = 0; p < PORTS; p++) self.open[s][p] = false;
			self.lock.unlock();
			continue;
		}
		String dev = ((ZString)&name).str_view();
		for (int p = 0; p < outs; p++)
		{
			found.push({
				.client = s,
				.port = p,
				.client_name = dev.copy(mem),
				.port_name = outs > 1 ? string::format(mem, "%s %d", dev, p + 1) : dev.copy(mem),
			});
		}
	}
	foreach (&p : found)
	{
		bool was_known = false;
		foreach (&old : self.sources)
		{
			if (old.client == p.client && old.port == p.port && old.client_name == p.client_name)
			{
				p.connected = old.connected;
				was_known = true;
			}
		}
		if (!was_known && self.auto_connect && (!self.filter || self.filter(self.filter_user, p)))
		{
			p.connected = self.open_port(p.client, p.port, true);
		}
	}
	foreach (&p : self.sources) p.free();
	self.sources.free();
	self.sources = found;
}

fn bool Midi.open_port(&self, int slot, int port, bool on)
{
	self.lock.lock();
	defer self.lock.unlock();
	if (mt_amidi_set_open(slot, port, on ? 1 : 0) != 0) return false;
	self.open[slot][port] = on;
	(*self.parsers)[slot][port] = {};
	return true;
}

fn void Midi.set_connected(&self, MidiPort* p, bool on)
{
	if (on == p.connected) return;
	if (self.open_port(p.client, p.port, on)) p.connected = on;
}

// ---------------------------------------------------------------------------------------------
// Output: to every device that can receive (D03's optional MIDI out)

fn void Midi.send_bytes(&self, char a, char b, char c, int len)
{
	char[3] bytes = { a, b, c };
	mt_amidi_send(&bytes, len);
}

fn void Midi.send_note_on(&self, char channel, char note, char velocity) => self.send_bytes(0x90 | (channel & 0x0F), note & 0x7F, velocity & 0x7F, 3);
fn void Midi.send_note_off(&self, char channel, char note) => self.send_bytes(0x80 | (channel & 0x0F), note & 0x7F, 0, 3);
fn void Midi.send_control(&self, char channel, char controller, char value) => self.send_bytes(0xB0 | (channel & 0x0F), controller & 0x7F, value & 0x7F, 3);

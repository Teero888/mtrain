// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Windows backend (D347, WinMM). Each MIDI input device is a "client" (its slot, kept by name because WinMM's device
 numbers shift when devices come and go) with one port, as on Android. WinMM calls midi_in_proc on a thread of its
 own for every message; the events are timed and queued like alsa.c3 does. Hot-plug: WinMM sends no notice, so a
 watcher thread compares the device list twice a second. Before Windows MIDI Services, a device can be open in one
 program at a time; one that is taken shows as in use.
*>
module mtrain::midi @feat(WIN32);
import std::io, std::math, std::atomic, std::thread, std::time::clock, std::collections::list;

// ---------------------------------------------------------------------------------------------
// WinMM bindings (only what we use)

alias HMidiIn = void*;
alias HMidiOut = void*;
alias MidiInProc = fn void(HMidiIn h, uint msg, uptr instance, uptr param1, uptr param2);

struct MidiInCapsW
{
	ushort mid;
	ushort pid;
	uint driver_version;
	Char16[32] name;
	uint support;
}

struct MidiOutCapsW
{
	ushort mid;
	ushort pid;
	uint driver_version;
	Char16[32] name;
	ushort technology;
	ushort voices;
	ushort notes;
	ushort channel_mask;
	uint support;
}

struct MidiHdr
{
	char* data;
	uint buffer_length;
	uint bytes_recorded;
	uptr user;
	uint flags;
	MidiHdr* next;
	uptr reserved;
	uint offset;
	uptr[8] reserved2;
}

extern fn uint midiInGetNumDevs() @cname("midiInGetNumDevs");
extern fn uint midiInGetDevCapsW(uptr id, MidiInCapsW* caps, uint size) @cname("midiInGetDevCapsW");
extern fn uint midiInOpen(HMidiIn* h, uint id, uptr callback, uptr instance, uint flags) @cname("midiInOpen");
extern fn uint midiInStart(HMidiIn h) @cname("midiInStart");
extern fn uint midiInStop(HMidiIn h) @cname("midiInStop");
extern fn uint midiInReset(HMidiIn h) @cname("midiInReset");
extern fn uint midiInClose(HMidiIn h) @cname("midiInClose");
extern fn uint midiInPrepareHeader(HMidiIn h, MidiHdr* hdr, uint size) @cname("midiInPrepareHeader");
extern fn uint midiInUnprepareHeader(HMidiIn h, MidiHdr* hdr, uint size) @cname("midiInUnprepareHeader");
extern fn uint midiInAddBuffer(HMidiIn h, MidiHdr* hdr, uint size) @cname("midiInAddBuffer");
extern fn uint midiOutGetNumDevs() @cname("midiOutGetNumDevs");
extern fn uint midiOutGetDevCapsW(uptr id, MidiOutCapsW* caps, uint size) @cname("midiOutGetDevCapsW");
extern fn uint midiOutOpen(HMidiOut* h, uint id, uptr callback, uptr instance, uint flags) @cname("midiOutOpen");
extern fn uint midiOutShortMsg(HMidiOut h, uint msg) @cname("midiOutShortMsg");
extern fn uint midiOutReset(HMidiOut h) @cname("midiOutReset");
extern fn uint midiOutClose(HMidiOut h) @cname("midiOutClose");

const uint CALLBACK_NULL = 0;
const uint CALLBACK_FUNCTION = 0x0003_0000;
const uint MIM_DATA = 0x3C3;
const uint MIM_LONGDATA = 0x3C4;
const uint MMSYSERR_NOERROR = 0;
const uint MMSYSERR_ALLOCATED = 4;
const ushort MOD_SWSYNTH = 7; // a software synthesizer (Microsoft GS Wavetable Synth): never a MIDI out target

// ---------------------------------------------------------------------------------------------

const int SLOTS = 32;
const int SYSEX_BUFFERS = 4;
const int SYSEX_BUFFER_SIZE = 1024; // a longer message spans buffers; the parser joins them (D118)
const long WATCH_INTERVAL_MS = 500;
const long OFFSET_CREEP = 10_000; // the timestamp offset may grow by 1/10000 of the time passed (0.1 ms per second)

<* One input device, by name; occurrence tells apart devices with the same name. *>
struct InDevice
{
	Midi* midi;
	int slot;                 // its index in Midi.slots, the events' src_client
	String name;              // owned
	int occurrence;           // 0 for the first device of this name, 1 for the second, ...
	uint id;                  // WinMM's device number now (changes when other devices come and go)
	HMidiIn handle;
	bool open;
	bool in_use;              // the last open failed: another program has it
	Atomic{bool} closing;     // buffers handed back by midiInReset are not queued again
	// Callback thread only (while open):
	MidiParser short_parser;
	MidiParser sysex_parser;
	long start_ns;            // clock::now() at midiInStart: WinMM's timestamps count from there in ms
	long offset_ns;           // event time = start + timestamp + offset (see time_of)
	long offset_at;
	bool have_offset;
	MidiHdr[SYSEX_BUFFERS] headers;
	char[SYSEX_BUFFER_SIZE][SYSEX_BUFFERS] buffers;
}

struct Midi
{
	int client_id; // shown by the MIDI monitor; WinMM has no sequencer client of ours
	int in_port;
	int out_port;
	Mutex push_lock;         // the callbacks of several devices may run at once; the queues take one producer
	Thread watcher;
	Atomic{bool} running;
	Atomic{bool} ports_changed; // set by the watcher thread when the device list changes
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
	InDevice*[SLOTS] slots;  // main thread only (the callbacks only see their own device)
	List{HMidiOut} outs;     // opened on the first send
	bool outs_opened;
}

fn void? Midi.init(&self, String client_name = "mtrain", SourceFilter filter = null, void* filter_user = null,
                   bool auto_connect = true)
{
	*self = {};
	self.auto_connect = auto_connect;
	self.filter = filter;
	self.filter_user = filter_user;
	self.sources.init(mem);
	self.outs.init(mem);
	self.push_lock.init()!;
	self.running.store(true);
	if (catch self.watcher.create(&watcher_thread, self))
	{
		self.running.store(false);
		self.push_lock.destroy();
		return THREAD_FAILED~;
	}
	self.rescan();
}

fn void Midi.destroy(&self)
{
	if (!self.running.load()) return;
	self.running.store(false);
	(void)self.watcher.join();
	foreach (&d : self.slots)
	{
		if (!*d) continue;
		close_device(*d);
		free((*d).name);
		free(*d);
		*d = null;
	}
	foreach (h : self.outs)
	{
		midiOutReset(h);
		midiOutClose(h);
	}
	self.outs.free();
	foreach (&p : self.sources) p.free();
	self.sources.free();
	self.push_lock.destroy();
}

// ---------------------------------------------------------------------------------------------
// Input

fn void midi_in_proc(HMidiIn h, uint msg, uptr instance, uptr param1, uptr param2) @private
{
	InDevice* d = (InDevice*)instance;
	if (!d) return;
	long now = (long)clock::now();
	switch (msg)
	{
		case MIM_DATA:
			uint m = (uint)param1;
			char status = (char)(m & 0xFF);
			if (status < 0x80 || status >= 0xF0) return; // system common and real time (clock, sensing)
			char type = status & 0xF0;
			int len = type == 0xC0 || type == 0xD0 ? 2 : 3;
			long t = d.time_of((uint)param2, now);
			for (int i = 0; i < len; i++)
			{
				MidiEvent ev;
				if (d.short_parser.feed((char)(m >> (8 * i)), &ev)) d.midi.deliver(d, &ev, t);
			}
		case MIM_LONGDATA:
			MidiHdr* hdr = (MidiHdr*)param1;
			long t = d.time_of((uint)param2, now);
			for (uint i = 0; i < hdr.bytes_recorded; i++)
			{
				MidiEvent ev;
				if (d.sysex_parser.feed(hdr.data[i], &ev)) d.midi.deliver(d, &ev, t);
			}
			// Back into the queue for the next message (as RtMidi does), unless the device is closing.
			if (!d.closing.load()) midiInAddBuffer(h, hdr, @sizeof(*hdr));
		default:
			break; // open, close, errors
	}
}

<*
 The monotonic time of an event: WinMM's millisecond timestamp, moved by the smallest delay seen so far between a
 timestamp and its callback. That leaves out the callback's own jitter; the offset may creep up slowly, since
 WinMM's clock and clock::now() drift apart. Never later than now.
*>
fn long InDevice.time_of(&self, uint stamp_ms, long now)
{
	long stamped = self.start_ns + (long)stamp_ms * 1_000_000;
	long delay = now - stamped;
	long allowed = self.offset_ns + (now - self.offset_at) / OFFSET_CREEP;
	self.offset_ns = !self.have_offset || delay < allowed ? delay : allowed;
	self.offset_at = now;
	self.have_offset = true;
	return math::min(stamped + self.offset_ns, now);
}

fn void Midi.deliver(&self, InDevice* d, MidiEvent* ev, long time_ns)
{
	ev.time_ns = time_ns;
	ev.src_client = (char)d.slot;
	ev.src_port = 0;
	self.push_lock.lock();
	defer self.push_lock.unlock();
	self.received.add(1);
	self.to_main.push(*ev);
	if (ev.kind == SYSEX) return; // the synth gets notes, controllers and bends only
	if (self.to_audio && self.audio_enabled.load(RELAXED) && !self.note_blocked(ev)) self.to_audio.push(*ev);
}

<* Opens the device and starts it; false when that fails (in_use: another program has it). *>
fn bool open_device(InDevice* d) @private
{
	if (d.open) return true;
	d.in_use = false;
	d.closing.store(false);
	d.short_parser = {};
	d.sysex_parser = {};
	d.have_offset = false;
	HMidiIn h;
	uint err = midiInOpen(&h, d.id, (uptr)(MidiInProc)&midi_in_proc, (uptr)d, CALLBACK_FUNCTION);
	if (err != MMSYSERR_NOERROR)
	{
		d.in_use = err == MMSYSERR_ALLOCATED;
		io::eprintfn("MIDI: could not open %s (error %d%s)", d.name, err, d.in_use ? ", in use by another program" : "");
		return false;
	}
	d.handle = h;
	for (int i = 0; i < SYSEX_BUFFERS; i++)
	{
		d.headers[i] = { .data = &d.buffers[i][0], .buffer_length = SYSEX_BUFFER_SIZE };
		midiInPrepareHeader(h, &d.headers[i], @sizeof(d.headers[i]));
		midiInAddBuffer(h, &d.headers[i], @sizeof(d.headers[i]));
	}
	d.start_ns = (long)clock::now();
	if (midiInStart(h) != MMSYSERR_NOERROR)
	{
		d.open = true;
		close_device(d);
		return false;
	}
	d.open = true;
	return true;
}

fn void close_device(InDevice* d) @private
{
	if (!d.open) return;
	d.closing.store(true);
	midiInStop(d.handle);
	midiInReset(d.handle); // hands the SysEx buffers back
	for (int i = 0; i < SYSEX_BUFFERS; i++) midiInUnprepareHeader(d.handle, &d.headers[i], @sizeof(d.headers[i]));
	midiInClose(d.handle);
	d.handle = null;
	d.open = false;
}

// ---------------------------------------------------------------------------------------------
// Devices and hot-plug

<* The input devices' names in WinMM's order (temp memory). *>
fn String[] input_names() @private
{
	uint n = midiInGetNumDevs();
	String[] names = mem::temp_array(String, n);
	for (uint i = 0; i < n; i++)
	{
		MidiInCapsW caps;
		names[i] = "";
		if (midiInGetDevCapsW(i, &caps, @sizeof(caps)) != MMSYSERR_NOERROR) continue;
		names[i] = string::from_wstring(tmem, (WString)&caps.name[0]) ?? "";
	}
	return names;
}

fn int watcher_thread(void* arg) @private
{
	Midi* m = arg;
	@pool_init(mem, 64 * 1024)
	{
		ulong seen = 0;
		bool first = true;
		while (m.running.load())
		{
			@pool()
			{
				ulong h = 1469598103934665603;
				foreach (name : input_names())
				{
					foreach (c : name) h = (h ^ c) * 1099511628211;
					h = (h ^ 0xFF) * 1099511628211;
				}
				if (!first && h != seen) m.ports_changed.store(true);
				seen = h;
				first = false;
			};
			for (long waited = 0; waited < WATCH_INTERVAL_MS && m.running.load(); waited += 20) thread::sleep_ms(20);
		}
	};
	return 0;
}

<*
 Rebuilds the list of sources from WinMM's input devices; new ones are connected when auto_connect is on. Devices
 that went away are closed. Call from the main thread, e.g. whenever ports_changed is set.
*>
fn void Midi.rescan(&self)
{
	self.ports_changed.store(false);
	@pool()
	{
		String[] names = input_names();
		int[] occurrence = mem::temp_array(int, names.len);
		foreach (i, n : names)
		{
			occurrence[i] = 0;
			foreach (prev : names[:i]) if (prev == n) occurrence[i]++;
		}
		// Devices that went away
		bool[SLOTS] seen;
		foreach (i, d : self.slots)
		{
			if (!d) continue;
			foreach (k, n : names)
			{
				if (n == d.name && occurrence[k] == d.occurrence)
				{
					seen[i] = true;
					d.id = (uint)k;
				}
			}
			if (seen[i]) continue;
			close_device(d);
			free(d.name);
			free(d);
			self.slots[i] = null;
		}
		// New devices
		List{MidiPort} found;
		found.init(mem);
		foreach (k, n : names)
		{
			if (n.len == 0) continue;
			int slot = -1;
			bool is_new = false;
			foreach (i, d : self.slots)
			{
				if (d && d.name == n && d.occurrence == occurrence[k]) slot = (int)i;
			}
			if (slot < 0)
			{
				foreach (i, d : self.slots)
				{
					if (!d && slot < 0) slot = (int)i;
				}
				if (slot < 0) continue; // more than SLOTS devices
				InDevice* d = mem::new(InDevice);
				*d = { .midi = self, .slot = slot, .name = n.copy(mem), .occurrence = occurrence[k], .id = (uint)k };
				self.slots[slot] = d;
				is_new = true;
			}
			// "Launchkey MK4 49", and "Launchkey MK4 49 (2)" for a second one of the same name
			String shown = occurrence[k] ? string::tformat("%s (%d)", n, occurrence[k] + 1) : n;
			MidiPort p = {
				.client = slot,
				.port = 0,
				.client_name = shown.copy(mem),
				.port_name = shown.copy(mem),
			};
			InDevice* d = self.slots[slot];
			// New devices connect; so does one another program had, once it may be free (each rescan tries again).
			if ((is_new || d.in_use) && self.auto_connect && (!self.filter || self.filter(self.filter_user, &p))) open_device(d);
			p.connected = d.open;
			p.in_use = d.in_use;
			found.push(p);
		}
		foreach (&p : self.sources) p.free();
		self.sources.free();
		self.sources = found;
	};
}

fn void Midi.set_connected(&self, MidiPort* p, bool on)
{
	if (on == p.connected || p.client < 0 || p.client >= SLOTS) return;
	InDevice* d = self.slots[p.client];
	if (!d) return;
	if (on)
	{
		open_device(d);
	}
	else
	{
		close_device(d);
		d.in_use = false;
	}
	p.connected = d.open;
	p.in_use = d.in_use;
}

// ---------------------------------------------------------------------------------------------
// Output: to every MIDI out port but software synthesizers (D03's optional MIDI out), opened on the first send so
// mtrain doesn't hold the ports when nothing is sent.

fn void Midi.send_bytes(&self, char a, char b, char c)
{
	if (!self.outs_opened)
	{
		self.outs_opened = true;
		uint n = midiOutGetNumDevs();
		for (uint i = 0; i < n; i++)
		{
			MidiOutCapsW caps;
			if (midiOutGetDevCapsW(i, &caps, @sizeof(caps)) != MMSYSERR_NOERROR || caps.technology == MOD_SWSYNTH) continue;
			HMidiOut h;
			if (midiOutOpen(&h, i, 0, 0, CALLBACK_NULL) == MMSYSERR_NOERROR) self.outs.push(h);
		}
	}
	uint msg = (uint)a | (uint)b << 8 | (uint)c << 16;
	foreach (h : self.outs) midiOutShortMsg(h, msg);
}

fn void Midi.send_note_on(&self, char channel, char note, char velocity) => self.send_bytes(0x90 | (channel & 0x0F), note & 0x7F, velocity & 0x7F);
fn void Midi.send_note_off(&self, char channel, char note) => self.send_bytes(0x80 | (channel & 0x0F), note & 0x7F, 0);
fn void Midi.send_control(&self, char channel, char controller, char value) => self.send_bytes(0xB0 | (channel & 0x0F), controller & 0x7F, value & 0x7F);

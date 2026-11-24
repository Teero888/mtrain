// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 ALSA sequencer backend (D07). One sequencer client "mtrain" with an input port ("mtrain in") and an output
 port ("mtrain out", D03's optional MIDI out). A dedicated thread (D47) reads events; the kernel timestamps
 each event on arrival (real-time queue), and those timestamps are converted to CLOCK_MONOTONIC.
 Hot-plug is detected through the system announce port.
*>
module mtrain::midi @feat(LINUX);
import std::io, std::math, std::atomic, std::thread, std::time::clock, std::collections::list;

// ---------------------------------------------------------------------------------------------
// libasound bindings (only what we use)

alias SndSeq = void;
alias SndSeqPortInfo = void;
alias SndSeqClientInfo = void;
alias SndSeqPortSubscribe = void;
alias SndSeqQueueStatus = void;

struct SeqAddr
{
	char client;
	char port;
}

struct SeqRealTime
{
	uint tv_sec;
	uint tv_nsec;
}

<* snd_seq_event_t: 28 bytes (layout verified against the C headers). *>
struct SeqEvent
{
	char type;
	char flags;
	char tag;
	char queue;
	SeqRealTime time;
	SeqAddr source;
	SeqAddr dest;
	char[12] data;
}
$assert(SeqEvent::size == 28);

struct PollFd
{
	CInt fd;
	short events;
	short revents;
}

extern fn CInt snd_seq_open(SndSeq** handle, ZString name, CInt streams, CInt mode);
extern fn CInt snd_seq_close(SndSeq* handle);
extern fn CInt snd_seq_set_client_name(SndSeq* handle, ZString name);
extern fn CInt snd_seq_client_id(SndSeq* handle);
extern fn CInt snd_seq_create_simple_port(SndSeq* handle, ZString name, uint caps, uint type);
extern fn CInt snd_seq_delete_simple_port(SndSeq* handle, CInt port);
extern fn CInt snd_seq_alloc_named_queue(SndSeq* handle, ZString name);
extern fn CInt snd_seq_free_queue(SndSeq* handle, CInt q);
extern fn CInt snd_seq_control_queue(SndSeq* handle, CInt q, CInt type, CInt value, SeqEvent* ev);
extern fn CInt snd_seq_drain_output(SndSeq* handle);
extern fn CInt snd_seq_event_input(SndSeq* handle, SeqEvent** ev);
extern fn CInt snd_seq_event_output_direct(SndSeq* handle, SeqEvent* ev);
extern fn CInt snd_seq_poll_descriptors(SndSeq* handle, PollFd* pfds, uint space, short events);
extern fn CInt snd_seq_connect_from(SndSeq* handle, CInt my_port, CInt src_client, CInt src_port);
extern fn CInt snd_seq_disconnect_from(SndSeq* handle, CInt my_port, CInt src_client, CInt src_port);
extern fn CInt snd_seq_port_subscribe_malloc(SndSeqPortSubscribe** ptr);
extern fn void snd_seq_port_subscribe_free(SndSeqPortSubscribe* ptr);
extern fn void snd_seq_port_subscribe_set_sender(SndSeqPortSubscribe* info, SeqAddr* addr);
extern fn void snd_seq_port_subscribe_set_dest(SndSeqPortSubscribe* info, SeqAddr* addr);
extern fn void snd_seq_port_subscribe_set_queue(SndSeqPortSubscribe* info, CInt q);
extern fn void snd_seq_port_subscribe_set_time_update(SndSeqPortSubscribe* info, CInt val);
extern fn void snd_seq_port_subscribe_set_time_real(SndSeqPortSubscribe* info, CInt val);
extern fn CInt snd_seq_subscribe_port(SndSeq* handle, SndSeqPortSubscribe* sub);
extern fn CInt snd_seq_unsubscribe_port(SndSeq* handle, SndSeqPortSubscribe* sub);
extern fn CInt snd_seq_client_info_malloc(SndSeqClientInfo** ptr);
extern fn void snd_seq_client_info_free(SndSeqClientInfo* ptr);
extern fn void snd_seq_client_info_set_client(SndSeqClientInfo* info, CInt client);
extern fn CInt snd_seq_client_info_get_client(SndSeqClientInfo* info);
extern fn ZString snd_seq_client_info_get_name(SndSeqClientInfo* info);
extern fn CInt snd_seq_query_next_client(SndSeq* handle, SndSeqClientInfo* info);
extern fn CInt snd_seq_port_info_malloc(SndSeqPortInfo** ptr);
extern fn void snd_seq_port_info_free(SndSeqPortInfo* ptr);
extern fn void snd_seq_port_info_set_client(SndSeqPortInfo* info, CInt client);
extern fn void snd_seq_port_info_set_port(SndSeqPortInfo* info, CInt port);
extern fn CInt snd_seq_port_info_get_port(SndSeqPortInfo* info);
extern fn uint snd_seq_port_info_get_capability(SndSeqPortInfo* info);
extern fn uint snd_seq_port_info_get_type(SndSeqPortInfo* info);
extern fn ZString snd_seq_port_info_get_name(SndSeqPortInfo* info);
extern fn CInt snd_seq_query_next_port(SndSeq* handle, SndSeqPortInfo* info);
extern fn CInt snd_seq_queue_status_malloc(SndSeqQueueStatus** ptr);
extern fn void snd_seq_queue_status_free(SndSeqQueueStatus* ptr);
extern fn CInt snd_seq_get_queue_status(SndSeq* handle, CInt q, SndSeqQueueStatus* status);
extern fn SeqRealTime* snd_seq_queue_status_get_real_time(SndSeqQueueStatus* status);
extern fn ZString snd_strerror(CInt errnum);
extern fn CInt poll(PollFd* fds, ulong nfds, CInt timeout) @cname("poll");

const CInt SEQ_OPEN_DUPLEX = 3;
const CInt SEQ_NONBLOCK = 1;
const uint CAP_READ = 1 << 0;
const uint CAP_WRITE = 1 << 1;
const uint CAP_SUBS_READ = 1 << 5;
const uint CAP_SUBS_WRITE = 1 << 6;
const uint CAP_NO_EXPORT = 1 << 7;
const uint TYPE_MIDI_GENERIC = 1 << 1;
const uint TYPE_APPLICATION = 1 << 20;
const char CLIENT_SYSTEM = 0;
const char PORT_SYSTEM_ANNOUNCE = 1;
const char ADDRESS_SUBSCRIBERS = 254;
const char QUEUE_DIRECT = 253;
const char TIME_STAMP_REAL = 1;
const short POLLIN = 1;

const char EV_NOTEON = 6;
const char EV_NOTEOFF = 7;
const char EV_KEYPRESS = 8;
const char EV_CONTROLLER = 10;
const char EV_PGMCHANGE = 11;
const char EV_CHANPRESS = 12;
const char EV_PITCHBEND = 13;
const char EV_SYSEX = 130;
const char EVENT_LENGTH_MASK = 0x0C;
const char EVENT_LENGTH_VARIABLE = 0x04;
const int SYSEX_BUFFER = 4096; // longest SysEx message assembled from chunks; longer ones are dropped
const char EV_START = 30;
const char EV_CLIENT_START = 60;
const char EV_CLIENT_EXIT = 61;
const char EV_CLIENT_CHANGE = 62;
const char EV_PORT_START = 63;
const char EV_PORT_EXIT = 64;
const char EV_PORT_CHANGE = 65;

faultdef SEQ_OPEN_FAILED, SEQ_PORT_FAILED, SEQ_CONNECT_FAILED, THREAD_FAILED;

alias SourceFilter = fn bool(void* user, MidiPort* port);

// ---------------------------------------------------------------------------------------------

struct Midi
{
	SndSeq* seq;
	int client_id;
	int in_port;
	int out_port;
	int queue;
	Mutex lock;              // guards seq between the reader thread and the main thread
	Thread thread;
	Atomic{bool} running;
	Atomic{bool} ports_changed; // set by the reader thread on hot-plug announcements
	Atomic{ulong} received;
	EventQueue to_main;      // all events, for the game/UI
	EventQueue* to_audio;    // optional second consumer (live playing through the synth); set once at startup
	Atomic{bool} audio_enabled; // whether events are also forwarded to to_audio
	Atomic{ulong}[32] blocked_notes; // bit ch*128+note: bound to an action, never sent to the synth (D16)
	List{MidiPort} sources;  // main thread only
	bool auto_connect;
	SourceFilter filter;     // optional: return false to keep a new source disconnected
	void* filter_user;
	// Mapping from the queue's real time to CLOCK_MONOTONIC (reader thread only).
	long anchor_mono_ns;
	long anchor_queue_ns;
	long next_anchor_ns;
	// SysEx message being assembled from chunks (reader thread only, D118).
	char[SYSEX_BUFFER] sysex_buf;
	uint sysex_len;
	bool sysex_active;
	SeqAddr sysex_src;
}

<*
 Opens the sequencer, creates the ports and starts the reader thread. New sources are connected
 automatically when auto_connect is on and filter (if given) accepts them.
*>
fn void? Midi.init(&self, String client_name = "mtrain", SourceFilter filter = null, void* filter_user = null,
                   bool auto_connect = true)
{
	*self = {};
	self.auto_connect = auto_connect;
	self.filter = filter;
	self.filter_user = filter_user;
	self.sources.init(mem);
	if (snd_seq_open(&self.seq, "default", SEQ_OPEN_DUPLEX, SEQ_NONBLOCK) < 0) return SEQ_OPEN_FAILED~;
	snd_seq_set_client_name(self.seq, client_name.zstr_tcopy());
	self.client_id = snd_seq_client_id(self.seq);
	self.in_port = snd_seq_create_simple_port(self.seq, "mtrain in", CAP_WRITE | CAP_SUBS_WRITE,
	                                          TYPE_MIDI_GENERIC | TYPE_APPLICATION);
	self.out_port = snd_seq_create_simple_port(self.seq, "mtrain out", CAP_READ | CAP_SUBS_READ,
	                                           TYPE_MIDI_GENERIC | TYPE_APPLICATION);
	if (self.in_port < 0 || self.out_port < 0)
	{
		snd_seq_close(self.seq);
		return SEQ_PORT_FAILED~;
	}
	self.queue = snd_seq_alloc_named_queue(self.seq, "mtrain");
	snd_seq_control_queue(self.seq, self.queue, EV_START, 0, null);
	snd_seq_drain_output(self.seq);
	// Hot-plug: listen to the system announce port.
	snd_seq_connect_from(self.seq, self.in_port, CLIENT_SYSTEM, PORT_SYSTEM_ANNOUNCE);
	self.lock.init()!;
	self.reanchor();
	self.running.store(true);
	if (catch self.thread.create(&reader_thread, self))
	{
		self.running.store(false);
		snd_seq_close(self.seq);
		return THREAD_FAILED~;
	}
	self.rescan();
}

fn void Midi.destroy(&self)
{
	if (!self.seq) return;
	self.running.store(false);
	(void)self.thread.join();
	foreach (&p : self.sources) p.free();
	self.sources.free();
	snd_seq_free_queue(self.seq, self.queue);
	snd_seq_close(self.seq);
	self.lock.destroy();
	self.seq = null;
}

<* Re-measures the queue-time -> monotonic offset (best of three samples). *>
fn void Midi.reanchor(&self)
{
	SndSeqQueueStatus* status;
	snd_seq_queue_status_malloc(&status);
	defer snd_seq_queue_status_free(status);
	long best_window = long::max;
	for (int i = 0; i < 3; i++)
	{
		self.lock.lock();
		long t0 = (long)clock::now();
		CInt err = snd_seq_get_queue_status(self.seq, self.queue, status);
		long t1 = (long)clock::now();
		self.lock.unlock();
		if (err < 0) continue;
		SeqRealTime* rt = snd_seq_queue_status_get_real_time(status);
		if (t1 - t0 < best_window)
		{
			best_window = t1 - t0;
			self.anchor_mono_ns = (t0 + t1) / 2;
			self.anchor_queue_ns = (long)rt.tv_sec * 1_000_000_000 + rt.tv_nsec;
		}
	}
	self.next_anchor_ns = (long)clock::now() + 1_000_000_000;
}

fn int reader_thread(void* arg) @private
{
	Midi* m = arg;
	PollFd[4] pfds;
	m.lock.lock();
	CInt n = snd_seq_poll_descriptors(m.seq, &pfds, pfds.len, POLLIN);
	m.lock.unlock();
	while (m.running.load())
	{
		poll(&pfds, (ulong)n, 20);
		m.lock.lock();
		SeqEvent* ev;
		while (snd_seq_event_input(m.seq, &ev) >= 0)
		{
			if (ev) m.handle_event(ev);
		}
		m.lock.unlock();
		if ((long)clock::now() >= m.next_anchor_ns) m.reanchor();
	}
	return 0;
}

fn void Midi.handle_event(&self, SeqEvent* ev)
{
	MidiEvent out;
	if (ev.flags & TIME_STAMP_REAL)
	{
		long q = (long)ev.time.tv_sec * 1_000_000_000 + ev.time.tv_nsec;
		out.time_ns = self.anchor_mono_ns + (q - self.anchor_queue_ns);
	}
	else
	{
		out.time_ns = (long)clock::now();
	}
	out.src_client = ev.source.client;
	out.src_port = ev.source.port;
	char[] d = &ev.data;
	switch (ev.type)
	{
		case EV_NOTEON:
			out.kind = NOTE_ON;
			out.channel = d[0];
			out.data1 = d[1];
			out.data2 = d[2];
		case EV_NOTEOFF:
			out.kind = NOTE_OFF;
			out.channel = d[0];
			out.data1 = d[1];
			out.data2 = d[2];
		case EV_KEYPRESS:
			out.kind = POLY_PRESSURE;
			out.channel = d[0];
			out.data1 = d[1];
			out.data2 = d[2];
		case EV_CONTROLLER:
			out.kind = CONTROL;
			out.channel = d[0];
			out.data1 = (char)le_int(d[4:4]);
			out.data2 = (char)le_int(d[8:4]);
		case EV_PGMCHANGE:
			out.kind = PROGRAM;
			out.channel = d[0];
			out.data1 = (char)le_int(d[8:4]);
		case EV_CHANPRESS:
			out.kind = CHANNEL_PRESSURE;
			out.channel = d[0];
			out.data1 = (char)le_int(d[8:4]);
		case EV_PITCHBEND:
			out.kind = PITCH_BEND;
			out.channel = d[0];
			out.bend = (short)le_int(d[8:4]);
		case EV_SYSEX:
			// D118: ALSA may split a long message into several events; join them per message.
			if (!self.sysex_chunk(ev, &out)) return;
		case EV_CLIENT_START:
		case EV_CLIENT_EXIT:
		case EV_CLIENT_CHANGE:
		case EV_PORT_START:
		case EV_PORT_EXIT:
		case EV_PORT_CHANGE:
			self.ports_changed.store(true);
			return;
		default:
			return; // clock, sensing, sysex, subscription notices...
	}
	out.channel &= 0x0F;
	self.received.add(1);
	self.to_main.push(out);
	if (out.kind == SYSEX) return; // the synth gets notes, controllers and bends only
	if (self.to_audio && self.audio_enabled.load(RELAXED) && !self.note_blocked(&out)) self.to_audio.push(out);
}

<*
 Adds one SysEx chunk (variable-length event data) to the message being assembled. Returns true when the
 message is complete (ends with F7) and fills out.
*>
fn bool Midi.sysex_chunk(&self, SeqEvent* ev, MidiEvent* out)
{
	if ((ev.flags & EVENT_LENGTH_MASK) != EVENT_LENGTH_VARIABLE) return false;
	char[] d = &ev.data;
	uint len = (uint)le_int(d[0:4]);
	ulong addr = (ulong)(uint)le_int(d[4:4]) | (ulong)(uint)le_int(d[8:4]) << 32;
	if (len == 0 || addr == 0) return false;
	char[] chunk = ((char*)(uptr)addr)[:len];
	if (chunk[0] == 0xF0)
	{
		self.sysex_len = 0; // a new message (an unfinished one from before is dropped)
		self.sysex_active = true;
		self.sysex_src = ev.source;
	}
	if (!self.sysex_active || ev.source.client != self.sysex_src.client || ev.source.port != self.sysex_src.port) return false;
	if (self.sysex_len + len > SYSEX_BUFFER)
	{
		self.sysex_active = false;
		return false;
	}
	self.sysex_buf[self.sysex_len : len] = chunk[..];
	self.sysex_len += len;
	if (chunk[^1] != 0xF7) return false;
	self.sysex_active = false;
	out.kind = SYSEX;
	out.sysex_len = (ushort)self.sysex_len;
	sz keep = math::min(self.sysex_len, (uint)SYSEX_MAX);
	out.sysex[:keep] = self.sysex_buf[:keep];
	return true;
}

fn bool Midi.note_blocked(&self, MidiEvent* ev)
{
	if (ev.kind != NOTE_ON && ev.kind != NOTE_OFF) return false;
	int bit = ev.channel * 128 + ev.data1;
	return (self.blocked_notes[bit / 64].load(RELAXED) >> (bit % 64)) & 1 != 0;
}

<* Notes bound to actions (bit = channel * 128 + note); set from the main thread whenever bindings change. *>
fn void Midi.set_blocked_notes(&self, ulong[32]* bits)
{
	for (int i = 0; i < 32; i++) self.blocked_notes[i].store((*bits)[i], RELAXED);
}

fn int le_int(char[] b) @private => (int)((uint)b[0] | (uint)b[1] << 8 | (uint)b[2] << 16 | (uint)b[3] << 24);

<* Pops the next event for the main thread. *>
fn bool Midi.poll_event(&self, MidiEvent* out) => self.to_main.pop(out);

// ---------------------------------------------------------------------------------------------
// Ports

<* True for ports we never auto-connect (our own, the system client, the kernel's "Midi Through"). *>
fn bool Midi.is_internal(&self, int client, String client_name)
{
	return client == self.client_id || client == CLIENT_SYSTEM || client_name == "Midi Through";
}

<*
 Rebuilds the list of readable source ports. New sources are connected when auto_connect is on.
 Call from the main thread, e.g. whenever ports_changed is set.
*>
fn void Midi.rescan(&self)
{
	self.ports_changed.store(false);
	List{MidiPort} found;
	found.init(mem);
	SndSeqClientInfo* cinfo;
	SndSeqPortInfo* pinfo;
	snd_seq_client_info_malloc(&cinfo);
	snd_seq_port_info_malloc(&pinfo);
	self.lock.lock();
	snd_seq_client_info_set_client(cinfo, -1);
	while (snd_seq_query_next_client(self.seq, cinfo) >= 0)
	{
		CInt client = snd_seq_client_info_get_client(cinfo);
		String cname = snd_seq_client_info_get_name(cinfo).str_view();
		if (client == self.client_id || client == CLIENT_SYSTEM) continue;
		snd_seq_port_info_set_client(pinfo, client);
		snd_seq_port_info_set_port(pinfo, -1);
		while (snd_seq_query_next_port(self.seq, pinfo) >= 0)
		{
			uint caps = snd_seq_port_info_get_capability(pinfo);
			if ((caps & (CAP_READ | CAP_SUBS_READ)) != (CAP_READ | CAP_SUBS_READ)) continue;
			if (caps & CAP_NO_EXPORT) continue;
			found.push({
				.client = client,
				.port = snd_seq_port_info_get_port(pinfo),
				.client_name = cname.copy(mem),
				.port_name = snd_seq_port_info_get_name(pinfo).str_view().copy(mem),
			});
		}
	}
	self.lock.unlock();
	snd_seq_port_info_free(pinfo);
	snd_seq_client_info_free(cinfo);

	// Carry over connection state; connect new sources.
	foreach (&p : found)
	{
		bool was_known = false;
		foreach (&old : self.sources)
		{
			if (old.client == p.client && old.port == p.port)
			{
				p.connected = old.connected;
				was_known = true;
			}
		}
		if (!was_known && self.auto_connect && !self.is_internal(p.client, p.client_name)
		    && (!self.filter || self.filter(self.filter_user, p)))
		{
			if (try self.connect_port(p.client, p.port)) p.connected = true;
		}
	}
	foreach (&p : self.sources) p.free();
	self.sources.free();
	self.sources = found;
}

<*
 Subscribes (or unsubscribes) a source to our input port with real-time timestamps from our queue.
 ALSA only removes a subscription when queue and timestamp flags match the ones it was made with, so both
 directions build the same subscription record.
*>
fn void? Midi.subscribe(&self, int client, int port, bool on)
{
	SndSeqPortSubscribe* sub;
	snd_seq_port_subscribe_malloc(&sub);
	defer snd_seq_port_subscribe_free(sub);
	SeqAddr sender = { (char)client, (char)port };
	SeqAddr dest = { (char)self.client_id, (char)self.in_port };
	snd_seq_port_subscribe_set_sender(sub, &sender);
	snd_seq_port_subscribe_set_dest(sub, &dest);
	snd_seq_port_subscribe_set_queue(sub, self.queue);
	snd_seq_port_subscribe_set_time_update(sub, 1);
	snd_seq_port_subscribe_set_time_real(sub, 1);
	self.lock.lock();
	CInt err = on ? snd_seq_subscribe_port(self.seq, sub) : snd_seq_unsubscribe_port(self.seq, sub);
	self.lock.unlock();
	if (err < 0) return SEQ_CONNECT_FAILED~;
}

fn void? Midi.connect_port(&self, int client, int port) => self.subscribe(client, port, true);

fn void Midi.set_connected(&self, MidiPort* p, bool on)
{
	if (on == p.connected) return;
	if (try self.subscribe(p.client, p.port, on)) p.connected = on;
}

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
// Output ("mtrain out", D03)

fn void Midi.send(&self, char type, char channel, char note_or_param, int value)
{
	SeqEvent ev;
	ev.type = type;
	ev.queue = QUEUE_DIRECT;
	ev.source = { (char)self.client_id, (char)self.out_port };
	ev.dest = { ADDRESS_SUBSCRIBERS, 0 };
	ev.data[0] = channel & 0x0F;
	switch (type)
	{
		case EV_NOTEON:
		case EV_NOTEOFF:
			ev.data[1] = note_or_param;
			ev.data[2] = (char)value;
		default:
			ev.data[4] = note_or_param;
			ev.data[8] = (char)value;
			ev.data[9] = (char)(value >> 8);
			ev.data[10] = (char)(value >> 16);
			ev.data[11] = (char)(value >> 24);
	}
	self.lock.lock();
	snd_seq_event_output_direct(self.seq, &ev);
	self.lock.unlock();
}

fn void Midi.send_note_on(&self, char channel, char note, char velocity) => self.send(EV_NOTEON, channel, note, velocity);
fn void Midi.send_note_off(&self, char channel, char note) => self.send(EV_NOTEOFF, channel, note, 0);
fn void Midi.send_control(&self, char channel, char controller, char value) => self.send(EV_CONTROLLER, channel, controller, value);

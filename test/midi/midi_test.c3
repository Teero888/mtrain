// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// These tests use the real ALSA sequencer (/dev/snd/seq) with temporary clients; where there is none (CI runners
// have no sound devices) they are skipped.
module mtrain::midi_test @feat(LINUX); // ALSA only
import mtrain::midi, std::time::clock, std::thread, std::io;

fn bool no_sequencer()
{
	if (file::exists("/dev/snd/seq")) return false;
	io::eprintn("(no /dev/snd/seq: ALSA sequencer test skipped)");
	return true;
}

<* A temporary second sequencer client playing the role of a keyboard (or a synth). *>
struct TestClient
{
	SndSeq* seq;
	int client;
	int port;
}

fn TestClient open_client(String name, bool sender)
{
	TestClient t;
	assert(midi::snd_seq_open(&t.seq, "default", midi::SEQ_OPEN_DUPLEX, midi::SEQ_NONBLOCK) >= 0);
	midi::snd_seq_set_client_name(t.seq, name.zstr_tcopy());
	t.client = midi::snd_seq_client_id(t.seq);
	uint caps = sender ? midi::CAP_READ | midi::CAP_SUBS_READ : midi::CAP_WRITE | midi::CAP_SUBS_WRITE;
	t.port = midi::snd_seq_create_simple_port(t.seq, "port", caps, midi::TYPE_MIDI_GENERIC | midi::TYPE_APPLICATION);
	assert(t.port >= 0);
	return t;
}

fn void TestClient.close(&self) => midi::snd_seq_close(self.seq);

fn void TestClient.send(&self, char type, char[12] data)
{
	SeqEvent ev;
	ev.type = type;
	ev.queue = midi::QUEUE_DIRECT;
	ev.source = { (char)self.client, (char)self.port };
	ev.dest = { midi::ADDRESS_SUBSCRIBERS, 0 };
	ev.data = data;
	assert(midi::snd_seq_event_output_direct(self.seq, &ev) >= 0);
}

fn bool wait_event(Midi* m, MidiEvent* out, long timeout_ms = 1000)
{
	long end = (long)clock::now() + timeout_ms * 1_000_000;
	while ((long)clock::now() < end)
	{
		if (m.poll_event(out)) return true;
		thread::sleep_ms(1);
	}
	return false;
}

<* Like wait_event, but ignores events from other sources (real devices are auto-connected too). *>
fn bool wait_event_from(Midi* m, TestClient* from, MidiEvent* out, long timeout_ms = 1000)
{
	long end = (long)clock::now() + timeout_ms * 1_000_000;
	while ((long)clock::now() < end)
	{
		if (m.poll_event(out))
		{
			if (out.src_client == from.client && out.src_port == from.port) return true;
			continue;
		}
		thread::sleep_ms(1);
	}
	return false;
}

fn bool wait_ports_changed(Midi* m, long timeout_ms = 1000)
{
	long end = (long)clock::now() + timeout_ms * 1_000_000;
	while ((long)clock::now() < end)
	{
		if (m.ports_changed.load()) return true;
		thread::sleep_ms(2);
	}
	return false;
}

fn MidiPort* find_port(Midi* m, String client_name)
{
	foreach (&p : m.sources)
	{
		if (p.client_name == client_name) return p;
	}
	return null;
}

fn void receives_events_with_timestamps() @test
{
	if (no_sequencer()) return;
	Midi* m = mem::new(Midi);
	m.init("mtrain-test")!!;
	defer { m.destroy(); free(m); }
	TestClient kb = open_client("mtrain-test-keyboard", true);
	defer kb.close();
	wait_ports_changed(m);
	m.rescan();
	MidiPort* p = find_port(m, "mtrain-test-keyboard");
	assert(p != null, "new source listed");
	assert(p.connected, "new source auto-connected");

	long before = (long)clock::now();
	kb.send(midi::EV_NOTEON, { 2, 60, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	MidiEvent ev;
	assert(wait_event(m, &ev), "note arrives");
	long after = (long)clock::now();
	assert(ev.kind == NOTE_ON && ev.channel == 2 && ev.data1 == 60 && ev.data2 == 100);
	assert(ev.is_note_on());
	// Kernel timestamp mapped to the monotonic clock: within the send window (+-2 ms slack).
	assert(ev.time_ns >= before - 2_000_000 && ev.time_ns <= after + 2_000_000,
	       "timestamp %d not in [%d, %d]", ev.time_ns, before, after);
	assert(m.port_of(&ev) == p);

	kb.send(midi::EV_NOTEON, { 2, 60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }); // velocity 0 = note off
	assert(wait_event(m, &ev) && ev.is_note_off());
	kb.send(midi::EV_CONTROLLER, { 0, 0, 0, 0, 64, 0, 0, 0, 127, 0, 0, 0 });
	assert(wait_event(m, &ev) && ev.kind == CONTROL && ev.data1 == 64 && ev.data2 == 127);
	kb.send(midi::EV_PITCHBEND, { 1, 0, 0, 0, 0, 0, 0, 0, 0x18, 0xFC, 0xFF, 0xFF }); // -1000
	assert(wait_event(m, &ev) && ev.kind == PITCH_BEND && ev.bend == -1000 && ev.channel == 1);
	assert(m.received.load() >= 4);
}

<* D393: muted, a key pressed reaches the main thread (it is a tap) but not the synth; releases and the pedal do. *>
fn void muted_keys_stay_silent() @test
{
	if (no_sequencer()) return;
	Midi* m = mem::new(Midi);
	m.init("mtrain-test", auto_connect: false)!!;
	EventQueue* synth = mem::new(EventQueue);
	defer { m.destroy(); free(m); free(synth); }
	m.to_audio = synth;
	m.audio_enabled.store(true);
	TestClient kb = open_client("mtrain-test-mute", true);
	defer kb.close();
	m.connect_port(kb.client, kb.port)!!;
	MidiEvent ev;
	kb.send(midi::EV_NOTEON, { 0, 60, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	assert(wait_event_from(m, &kb, &ev) && ev.is_note_on());
	m.keys_muted.store(true);
	kb.send(midi::EV_NOTEOFF, { 0, 60, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	kb.send(midi::EV_NOTEON, { 0, 62, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	kb.send(midi::EV_CONTROLLER, { 0, 0, 0, 0, 64, 0, 0, 0, 0, 0, 0, 0 });
	assert(wait_event_from(m, &kb, &ev) && ev.is_note_off());
	assert(wait_event_from(m, &kb, &ev) && ev.is_note_on() && ev.data1 == 62, "the tap arrives");
	assert(wait_event_from(m, &kb, &ev) && ev.kind == CONTROL);
	m.keys_muted.store(false);
	kb.send(midi::EV_NOTEON, { 0, 64, 100, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	assert(wait_event_from(m, &kb, &ev) && ev.is_note_on());
	thread::sleep_ms(5); // the synth's queue is filled just after the main thread's
	assert(synth.pop(&ev) && ev.is_note_on() && ev.data1 == 60);
	assert(synth.pop(&ev) && ev.is_note_off() && ev.data1 == 60, "a key held from before lets go");
	assert(synth.pop(&ev) && ev.kind == CONTROL, "no sound from the muted key");
	assert(synth.pop(&ev) && ev.is_note_on() && ev.data1 == 64, "sounds again");
	assert(!synth.pop(&ev));
}

fn void hotplug_and_manual_disconnect() @test
{
	if (no_sequencer()) return;
	Midi* m = mem::new(Midi);
	m.init("mtrain-test")!!;
	defer { m.destroy(); free(m); }
	TestClient kb = open_client("mtrain-test-hotplug", true);
	assert(wait_ports_changed(m), "announce on client start");
	m.rescan();
	MidiPort* p = find_port(m, "mtrain-test-hotplug");
	assert(p && p.connected);
	// Manual disconnect: events stop arriving.
	m.set_connected(p, false);
	kb.send(midi::EV_NOTEON, { 0, 61, 90, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	MidiEvent ev;
	assert(!wait_event_from(m, &kb, &ev, 150), "no events after disconnect");
	m.set_connected(p, true);
	kb.send(midi::EV_NOTEON, { 0, 62, 90, 0, 0, 0, 0, 0, 0, 0, 0, 0 });
	assert(wait_event_from(m, &kb, &ev) && ev.data1 == 62);
	// Unplug.
	kb.close();
	assert(wait_ports_changed(m), "announce on client exit");
	m.rescan();
	assert(find_port(m, "mtrain-test-hotplug") == null);
}

fn void output_port_reaches_subscribers() @test
{
	if (no_sequencer()) return;
	Midi* m = mem::new(Midi);
	m.init("mtrain-test")!!;
	defer { m.destroy(); free(m); }
	TestClient synth = open_client("mtrain-test-synth", false);
	defer synth.close();
	assert(midi::snd_seq_connect_from(synth.seq, synth.port, m.client_id, m.out_port) >= 0);
	m.send_note_on(3, 64, 77);
	m.send_control(3, 64, 127);
	SeqEvent*[2] got;
	int count;
	long end = (long)clock::now() + 1_000_000_000;
	char[12][2] data;
	char[2] types;
	while (count < 2 && (long)clock::now() < end)
	{
		SeqEvent* ev;
		if (midi::snd_seq_event_input(synth.seq, &ev) >= 0 && ev && (ev.type == midi::EV_NOTEON || ev.type == midi::EV_CONTROLLER))
		{
			types[count] = ev.type;
			data[count] = ev.data;
			count++;
			continue;
		}
		thread::sleep_ms(1);
	}
	assert(count == 2, "synth received %d events", count);
	assert(types[0] == midi::EV_NOTEON && data[0][0] == 3 && data[0][1] == 64 && data[0][2] == 77);
	assert(types[1] == midi::EV_CONTROLLER && data[1][4] == 64 && data[1][8] == 127);
}

fn void event_queue_order_and_overflow() @test
{
	EventQueue* q = mem::new(EventQueue);
	defer free(q);
	for (int i = 0; i < 10; i++) assert(q.push({ .data1 = (char)i }));
	MidiEvent ev;
	for (int i = 0; i < 10; i++) assert(q.pop(&ev) && ev.data1 == i);
	assert(!q.pop(&ev));
	for (uint i = 0; i < midi::QUEUE_SIZE; i++) assert(q.push({}));
	assert(!q.push({}), "full queue rejects");
	assert(q.dropped.load() == 1);
	assert(q.len() == midi::QUEUE_SIZE);
}

fn void note_names() @test
{
	assert(midi::note_name(60) == "C4");
	assert(midi::note_name(21) == "A0");
	assert(midi::note_name(61) == "C#4");
	assert(midi::note_name(108) == "C8");
}

<* Sends a SysEx chunk as a variable-length event (data.ext = { uint len; void* ptr }). *>
fn void TestClient.send_sysex(&self, char[] bytes)
{
	SeqEvent ev;
	ev.type = midi::EV_SYSEX;
	ev.flags = midi::EVENT_LENGTH_VARIABLE;
	ev.queue = midi::QUEUE_DIRECT;
	ev.source = { (char)self.client, (char)self.port };
	ev.dest = { midi::ADDRESS_SUBSCRIBERS, 0 };
	uint len = (uint)bytes.len;
	ulong ptr = (ulong)(uptr)bytes.ptr;
	for (int i = 0; i < 4; i++) ev.data[i] = (char)(len >> (8 * i));
	for (int i = 0; i < 8; i++) ev.data[4 + i] = (char)(ptr >> (8 * i));
	assert(midi::snd_seq_event_output_direct(self.seq, &ev) >= 0);
}

fn bool wait_sysex(Midi* m, MidiEvent* out)
{
	// Other devices (a connected keyboard) may send events too; wait for the SysEx one.
	for (int i = 0; i < 50; i++)
	{
		if (!wait_event(m, out, 200)) return false;
		if (out.kind == SYSEX) return true;
	}
	return false;
}

fn void receives_sysex_messages() @test
{
	if (no_sequencer()) return;
	Midi* m = mem::new(Midi);
	m.init("mtrain-test")!!;
	defer { m.destroy(); free(m); }
	TestClient kb = open_client("mtrain-test-sysex", true);
	defer kb.close();
	wait_ports_changed(m);
	m.rescan();
	MidiPort* p = find_port(m, "mtrain-test-sysex");
	assert(p && p.connected);
	// D118: one message (a Launchkey-style DAW-mode request).
	char[*] msg = { 0xF0, 0x00, 0x20, 0x29, 0x02, 0x14, 0x7F, 0xF7 };
	kb.send_sysex(&msg);
	MidiEvent ev;
	assert(wait_sysex(m, &ev), "sysex arrives");
	assert(ev.sysex_len == 8 && (String)ev.sysex_bytes() == (String)&msg && m.port_of(&ev) == p);
	assert(ev.describe(tmem) == "sysex      F0 00 20 29 02 14 7F F7  (8 bytes)", "%s", ev.describe(tmem));
	// The same message split into two chunks arrives as one.
	kb.send_sysex(msg[:3]);
	kb.send_sysex(msg[3..]);
	assert(wait_sysex(m, &ev), "joined sysex arrives");
	assert(ev.sysex_len == 8 && (String)ev.sysex_bytes() == (String)&msg);
	// A long message (a dump) keeps its length but only the first SYSEX_MAX bytes.
	char[200] dump;
	dump[0] = 0xF0;
	for (int i = 1; i < 199; i++) dump[i] = (char)(i & 0x7F);
	dump[199] = 0xF7;
	kb.send_sysex(&dump);
	assert(wait_sysex(m, &ev), "long sysex arrives");
	assert(ev.sysex_len == 200 && ev.sysex_bytes().len == midi::SYSEX_MAX);
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Windows backend (D347, WinMM). For now a stub with the same API as alsa.c3 and android.c3: no sources, nothing is
 sent. The WinMM implementation replaces it in step 5 of planning/WINDOWS_PLAN.md.
*>
module mtrain::midi @feat(WIN32);
import std::atomic, std::collections::list;

struct Midi
{
	int client_id; // shown by the MIDI monitor; WinMM has no sequencer client of ours
	int in_port;
	int out_port;
	Atomic{bool} ports_changed;
	Atomic{ulong} received;
	EventQueue to_main;      // all events, for the game/UI
	EventQueue* to_audio;    // optional second consumer (live playing through the synth); set once at startup
	Atomic{bool} audio_enabled;
	Atomic{ulong}[32] blocked_notes; // bit ch*128+note: bound to an action, never sent to the synth (D16)
	List{MidiPort} sources;  // main thread only
	bool auto_connect;
	SourceFilter filter;
	void* filter_user;
}

fn void? Midi.init(&self, String client_name = "mtrain", SourceFilter filter = null, void* filter_user = null,
                   bool auto_connect = true)
{
	*self = {};
	self.auto_connect = auto_connect;
	self.filter = filter;
	self.filter_user = filter_user;
	self.sources.init(mem);
}

fn void Midi.destroy(&self)
{
	foreach (&p : self.sources) p.free();
	self.sources.free();
}

fn void Midi.rescan(&self) {}

fn void Midi.set_connected(&self, MidiPort* p, bool on) => p.connected = on;

fn void Midi.send_note_on(&self, char channel, char note, char velocity) {}
fn void Midi.send_note_off(&self, char channel, char note) {}
fn void Midi.send_control(&self, char channel, char controller, char value) {}

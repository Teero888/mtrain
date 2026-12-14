// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::midi, mtrain::i18n, mtrain::bind;
import std::io, std::math, std::time::clock, std::collections::list, std::os::env;

const int MIDI_LOG_SIZE = 200;

struct MidiLogEntry
{
	MidiEvent ev;
	long received_ns; // when the main thread picked it up
}

<* The most recent MIDI events, for the monitor screen (step d). *>
struct MidiLog
{
	MidiLogEntry[MIDI_LOG_SIZE] entries;
	int next;
	int count;
	long total;
	long last_latency_ns;  // timestamp -> main thread pickup, for the last event
	long max_latency_ns;
}

fn void MidiLog.init(&self) => *self = {};
fn void MidiLog.free(&self) {}

fn void MidiLog.add(&self, MidiEvent ev, long now)
{
	self.entries[self.next] = { ev, now };
	self.next = (self.next + 1) % MIDI_LOG_SIZE;
	self.count = math::min(self.count + 1, MIDI_LOG_SIZE);
	self.total++;
	self.last_latency_ns = now - ev.time_ns;
	self.max_latency_ns = math::max(self.max_latency_ns, self.last_latency_ns);
}

<* i = 0 is the newest entry. *>
fn MidiLogEntry* MidiLog.get(&self, int i) => &self.entries[(self.next - 1 - i + MIDI_LOG_SIZE * 2) % MIDI_LOG_SIZE];

<* Drains the MIDI thread's queue every frame and handles hot-plug rescans. *>
fn void App.update_midi(&self)
{
	if (!self.midi) return;
	if (self.midi.ports_changed.load()) self.midi.rescan();
	self.midi.keys_muted.store(self.cal_measuring()); // D393
	long now = (long)clock::now();
	MidiEvent ev;
	while (self.midi.poll_event(&ev))
	{
		self.midi_log.add(ev, now);
		if (gfx::is_player_activity(ev.kind)) self.awake.player_active(gfx::time()); // D268
		@pool()
		{
			MidiPort* src = self.midi.port_of(&ev);
			String device = src ? src.full_name(tmem) : "";
			if (self.bindings_screen.capturing >= 0)
			{
				self.capture_midi(&ev, device);
				continue;
			}
			// D195: the keyboard played on; Settings' Detect takes the next two notes (D201).
			if (self.keyboard_note(&ev, device)) continue;
			// Bound events fire actions and never count as playing (D16); the rest is game input.
			if (self.bindings.handle_midi(&ev, device)) continue;
			if (self.screen == PLAY) self.play_midi(&ev);
			if (self.screen == CALIBRATE) self.cal_midi(&ev); // D72: taps
			if (self.screen == SIGHT) self.sight_midi(&ev);   // D295
		};
	}
}

<* A MIDI event as the monitor shows it, in the interface's language (temp memory). *>
fn String midi_event_text(MidiEvent* ev)
{
	int ch = ev.channel + 1;
	String note = i18n::midi_note(ev.data1, midi::note_name(ev.data1));
	switch (ev.kind)
	{
		case NOTE_ON: return string::tformat(i18n::tr("diag.note_on"), ch, note, ev.data2);
		case NOTE_OFF: return string::tformat(i18n::tr("diag.note_off"), ch, note, ev.data2);
		case POLY_PRESSURE: return string::tformat(i18n::tr("diag.poly_pressure"), ch, note, ev.data2);
		case CONTROL: return string::tformat(i18n::tr("diag.control"), ch, ev.data1, ev.data2);
		case PROGRAM: return string::tformat(i18n::tr("diag.program"), ch, ev.data1);
		case CHANNEL_PRESSURE: return string::tformat(i18n::tr("diag.channel_pressure"), ch, ev.data1);
		case PITCH_BEND: return string::tformat(i18n::tr("diag.pitch_bend"), ch, ev.bend);
		case SYSEX:
			sz shown = math::min(ev.sysex_bytes().len, (sz)16);
			String more = ev.sysex_bytes().len > 16 ? " ..." : "";
			String bytes = string::tformat("%s%s", bind::hex_bytes(ev.sysex_bytes()[:shown], " "), more);
			return string::tformat(i18n::tr("diag.sysex"), bytes, ev.sysex_len);
	}
}

fn void App.draw_midi_monitor(&self)
{
	Ui* u = &self.ui;
	u.background();
	float w = math::min(self.r.view_w - 80, 1200.0f);
	float x = (self.r.view_w - w) / 2;
	float left_w = w * 0.42f;
	float h = self.r.view_h - 100;
	if (!self.midi)
	{
		u.begin_panel({ x, 40, w, 120 }, i18n::tr("screen.midi"));
		u.label(i18n::tr("diag.no_sequencer"), u.theme.bad);
		u.end_panel();
		return;
	}
	Midi* m = self.midi;

	u.begin_panel({ x, 40, left_w, h }, i18n::tr("diag.sources"));
	if (env::WIN32)
	{
		u.label(i18n::tr("diag.winmm"), u.theme.text_dim, 15);
	}
	else
	{
		u.label(string::tformat(i18n::tr("diag.client"), m.client_id, m.in_port, m.out_port), u.theme.text_dim, 15);
	}
	if (m.sources.len() == 0) u.label(i18n::tr("diag.no_sources"), u.theme.text_dim);
	foreach (i, &p : m.sources)
	{
		bool on = p.connected;
		String shown = p.client_name == p.port_name ? p.client_name : string::tformat("%s: %s", p.client_name, p.port_name);
		if (p.in_use) shown = string::tformat("%s  %s", shown, i18n::tr("diag.in_use")); // Windows: another program has it
		if (u.toggle(string::tformat("%s##src%d", shown, i), &on))
		{
			m.set_connected(p, on);
			// Remembered in settings.ini so it stays off after replugging / restarting (step f).
			self.settings.set_source_disabled(p.full_name(tmem), !on);
		}
	}
	u.space(8);
	u.begin_row(u.theme.widget_h);
	if (u.button(i18n::tr("diag.rescan"))) m.rescan();
	if (u.button(i18n::tr("diag.test_note")))
	{
		m.send_note_on(0, 60, 100);
		m.send_note_off(0, 60);
	}
	u.end_row();
	u.end_panel();

	gfx::Rect right = { x + left_w + 24, 40, w - left_w - 24, h };
	u.begin_panel(right, i18n::tr("diag.events"));
	u.label(string::tformat(i18n::tr("diag.counts"), self.midi_log.total,
	        m.to_main.dropped.load(), self.midi_log.last_latency_ns / 1e6, self.midi_log.max_latency_ns / 1e6),
	        u.theme.text_dim, 15);
	gfx::Rect list = u.next_rect(0, u.fill_h());
	u.begin_scroll("midi-events", list);
	if (self.midi_log.count == 0) u.label(i18n::tr("diag.play_something"), u.theme.text_dim);
	for (int i = 0; i < self.midi_log.count; i++)
	{
		MidiLogEntry* e = self.midi_log.get(i);
		MidiPort* src = m.port_of(&e.ev);
		String from = src ? src.port_name : string::tformat("%d:%d", e.ev.src_client, e.ev.src_port);
		double t = e.ev.time_ns / 1e9;
		gfx::Rect row = u.next_rect(0, 22);
		Color c = e.ev.is_note_on() ? u.theme.accent : (e.ev.kind == CONTROL ? u.theme.accent2 : u.theme.text);
		self.r.text(&self.fonts.regular, string::tformat("%10.3f  %s", t, midi_event_text(&e.ev)), row.x, row.y, 15, c);
		self.r.text(&self.fonts.regular, from, row.x + row.w * 0.68f, row.y, 15, u.theme.text_dim);
	}
	u.end_scroll(list);
	u.end_panel();
}

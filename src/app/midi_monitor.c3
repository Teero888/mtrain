// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::midi;
import std::io, std::math, std::time::clock, std::collections::list;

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
		};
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
		u.begin_panel({ x, 40, w, 120 }, "MIDI monitor");
		u.label("The ALSA sequencer could not be opened.", u.theme.bad);
		u.end_panel();
		return;
	}
	Midi* m = self.midi;

	u.begin_panel({ x, 40, left_w, h }, "MIDI sources");
	u.label(string::tformat("mtrain is ALSA client %d (in port %d, out port %d)", m.client_id, m.in_port, m.out_port),
	        u.theme.text_dim, 15);
	if (m.sources.len() == 0) u.label("No MIDI sources found.", u.theme.text_dim);
	foreach (i, &p : m.sources)
	{
		bool on = p.connected;
		if (u.toggle(string::tformat("%s: %s##src%d", p.client_name, p.port_name, i), &on))
		{
			m.set_connected(p, on);
			// Remembered in settings.ini so it stays off after replugging / restarting (step f).
			self.settings.set_source_disabled(p.full_name(tmem), !on);
		}
	}
	u.space(8);
	u.begin_row(u.theme.widget_h);
	if (u.button("Rescan")) m.rescan();
	if (u.button("Test note to mtrain out"))
	{
		m.send_note_on(0, 60, 100);
		m.send_note_off(0, 60);
	}
	u.end_row();
	u.end_panel();

	gfx::Rect right = { x + left_w + 24, 40, w - left_w - 24, h };
	u.begin_panel(right, "Events");
	u.label(string::tformat("received %d   dropped %d   latency last %.2f ms  max %.2f ms", self.midi_log.total,
	        m.to_main.dropped.load(), self.midi_log.last_latency_ns / 1e6, self.midi_log.max_latency_ns / 1e6),
	        u.theme.text_dim, 15);
	gfx::Rect list = u.next_rect(0, u.fill_h());
	u.begin_scroll("midi-events", list);
	if (self.midi_log.count == 0) u.label("Play something on a connected keyboard...", u.theme.text_dim);
	for (int i = 0; i < self.midi_log.count; i++)
	{
		MidiLogEntry* e = self.midi_log.get(i);
		MidiPort* src = m.port_of(&e.ev);
		String from = src ? src.port_name : string::tformat("%d:%d", e.ev.src_client, e.ev.src_port);
		double t = e.ev.time_ns / 1e9;
		gfx::Rect row = u.next_rect(0, 22);
		Color c = e.ev.is_note_on() ? u.theme.accent : (e.ev.kind == CONTROL ? u.theme.accent2 : u.theme.text);
		self.r.text(&self.fonts.regular, string::tformat("%10.3f  %s", t, e.ev.describe(tmem)), row.x, row.y, 15, c);
		self.r.text(&self.fonts.regular, from, row.x + row.w * 0.68f, row.y, 15, u.theme.text_dim);
	}
	u.end_scroll(list);
	u.end_panel();
}

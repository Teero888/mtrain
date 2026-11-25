// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::audio, mtrain::midi, mtrain::store;
import std::io, std::math;

<* Settings on the audio test screen (step e). *>
struct AudioTestState
{
	bool metronome;
	float bpm;
	float beats_per_bar;
	float volume;
	bool live_midi;
}

fn void AudioTestState.init(&self)
{
	*self = { .bpm = 100, .beats_per_bar = 4, .volume = 1, .live_midi = true };
}

<* Forwards UI widget sounds (D57) to the audio engine. *>
fn void ui_sound_bridge(void* user, ui::Sound s)
{
	Audio* a = user;
	switch (s)
	{
		case CLICK: a.ui_sound(CLICK);
	}
}

<* MIDI auto-connect filter: skip sources the user switched off (settings, step f). *>
fn bool midi_source_filter(void* user, MidiPort* p)
{
	Settings* s = user;
	@pool()
	{
		return !s.source_disabled(p.full_name(tmem));
	};
}

<* Volumes, UI sounds (D57) and metronome level from the settings. *>
fn void App.apply_audio_settings(&self)
{
	if (!self.audio) return;
	self.audio.set_master_volume(self.settings.master_volume);
	self.audio.set_ui_volume(self.settings.ui_volume);
	self.audio.set_metronome_volume(self.settings.metronome_volume);
	self.audio.set_piano_volume(self.settings.piano_volume);
	self.ui.sound_fn = self.settings.ui_sounds ? &ui_sound_bridge : null;
	self.ui.sound_user = self.audio;
	self.audio_test.volume = self.settings.master_volume;
}

fn void App.draw_audio_test(&self)
{
	Ui* u = &self.ui;
	u.background();
	float w = math::min(self.r.view_w - 80, 1200.0f);
	float x = (self.r.view_w - w) / 2;
	float col_w = (w - 24) / 2;
	float h = self.r.view_h - 100;
	Audio* a = self.audio;
	if (!a)
	{
		u.begin_panel({ x, 40, w, 120 }, "Audio");
		u.label("No audio output device could be opened.", u.theme.bad);
		u.end_panel();
		return;
	}
	AudioTestState* st = &self.audio_test;

	u.begin_panel({ x, 40, col_w, h }, "Output");
	u.label(string::tformat("backend %s   device %s", a.backend_name(), a.device_name()), u.theme.text_dim, 15);
	u.label(string::tformat("%d Hz   period %d frames x %d   buffer %.1f ms", a.sample_rate, a.period, a.periods,
	        a.buffer_latency_ms()), u.theme.text_dim, 15);
	double period_ms = a.sample_rate ? a.period * 1000.0 / a.sample_rate : 0;
	u.label(string::tformat("callback %.3f ms (max %.3f ms) of %.2f ms   callbacks %d",
	        a.callback_ns_last.load() / 1e6, a.callback_ns_max.load() / 1e6, period_ms, a.callbacks.load()),
	        u.theme.text_dim, 15);
	u.label(string::tformat("audio clock %.3f s", a.clock.seconds_now()), u.theme.text, 15);
	u.space(8);
	String state;
	switch (a.synth.current_state())
	{
		case NOT_LOADED: state = "no SoundFont found";
		case LOADING: state = "loading...";
		case READY: state = "ready";
		case FAILED: state = "failed to load";
	}
	u.label(string::tformat("SoundFont: %s", a.synth.soundfont.len ? a.synth.soundfont : "-"), u.theme.text_dim, 15);
	u.label(string::tformat("synth: %s", state), a.synth.ready() ? u.theme.good : u.theme.text_dim, 15);
	u.begin_row(u.theme.widget_h);
	if (u.button("Play test chord"))
	{
		a.note_on(0, 60, 90);
		a.note_on(0, 64, 90);
		a.note_on(0, 67, 90);
	}
	if (u.button("Release")) a.all_notes_off();
	u.end_row();
	if (self.midi)
	{
		if (u.toggle("Play MIDI keyboard through the synth", &st.live_midi)) self.midi.audio_enabled.store(st.live_midi);
	}
	u.end_panel();

	u.begin_panel({ x + col_w + 24, 40, col_w, h }, "Metronome & sounds");
	bool changed = u.toggle("Metronome", &st.metronome);
	if (u.slider("BPM", &st.bpm, 30, 240, "%.0f", 1)) changed = true;
	if (u.slider("Beats per bar", &st.beats_per_bar, 1, 12, "%.0f", 1)) changed = true;
	if (changed)
	{
		if (st.metronome)
		{
			a.metronome_start(math::round(st.bpm), (int)math::round(st.beats_per_bar));
		}
		else
		{
			a.metronome_stop();
		}
	}
	if (u.slider("Master volume", &st.volume, 0, 1.5f, "%.2f"))
	{
		a.set_master_volume(st.volume);
		self.settings.master_volume = st.volume;
	}
	u.space(8);
	u.label("UI sounds", u.theme.text_dim, 15);
	u.begin_row(u.theme.widget_h);
	if (u.button("Confirm")) a.ui_sound(CONFIRM);
	if (u.button("Combo break")) a.ui_sound(COMBO_BREAK);
	u.end_row();
	u.end_panel();
}

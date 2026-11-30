// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* libfluidsynth bindings (D03: built-in FluidSynth) and a synth that loads its SoundFont in the background. *>
module mtrain::audio;
import std::io, std::atomic, std::thread, std::io::file, std::io::path;

alias FluidSettings = void;
alias FluidSynth = void;

extern fn FluidSettings* new_fluid_settings();
extern fn CInt fluid_audio_driver_register(ZString* adrivers);
extern fn void delete_fluid_settings(FluidSettings* s);
extern fn CInt fluid_settings_setint(FluidSettings* s, ZString name, CInt val);
extern fn CInt fluid_settings_setnum(FluidSettings* s, ZString name, double val);
extern fn FluidSynth* new_fluid_synth(FluidSettings* s);
extern fn void delete_fluid_synth(FluidSynth* synth);
extern fn CInt fluid_synth_sfload(FluidSynth* synth, ZString filename, CInt reset_presets);
extern fn CInt fluid_synth_sfunload(FluidSynth* synth, CInt id, CInt reset_presets);
extern fn CInt fluid_synth_noteon(FluidSynth* synth, CInt chan, CInt key, CInt vel);
extern fn CInt fluid_synth_noteoff(FluidSynth* synth, CInt chan, CInt key);
extern fn CInt fluid_synth_cc(FluidSynth* synth, CInt chan, CInt ctrl, CInt val);
extern fn CInt fluid_synth_pitch_bend(FluidSynth* synth, CInt chan, CInt val);
extern fn CInt fluid_synth_get_pitch_bend(FluidSynth* synth, CInt chan, CInt* val);
extern fn CInt fluid_synth_program_change(FluidSynth* synth, CInt chan, CInt program);
extern fn CInt fluid_synth_all_notes_off(FluidSynth* synth, CInt chan);
extern fn CInt fluid_synth_all_sounds_off(FluidSynth* synth, CInt chan);
extern fn void fluid_synth_set_gain(FluidSynth* synth, float gain);
extern fn CInt fluid_synth_get_active_voice_count(FluidSynth* synth);
extern fn CInt fluid_synth_write_float(FluidSynth* synth, CInt len, void* lout, CInt loff, CInt lincr,
                                       void* rout, CInt roff, CInt rincr);

<* Measured with Salamander: a loud five-note chord peaks at about -6.7 dBFS at gain 0.4; 1.0 clips. *>
const float DEFAULT_GAIN = 0.4f;

const int SYNTH_CHANNELS = 32; // FluidSynth wants a multiple of 16

<* D57: no SoundFont is bundled; use the first of these that exists. *>
const String[3] SOUNDFONT_CANDIDATES = {
	"/usr/share/soundfonts/SalamanderGrandPiano-V3+20200602.sf2",
	"/usr/share/soundfonts/FluidR3_GM.sf2",
	"/usr/share/soundfonts/freepats-general-midi.sf2",
};

<* The first SoundFont of the D57 list that exists, else the first one in <own_dir> (Android keeps the SoundFonts
   the player picked in <data>/soundfonts), else "". *>
fn String default_soundfont(String own_dir = "", bool system = true)
{
	if (system)
	{
		foreach (p : SOUNDFONT_CANDIDATES)
		{
			if (file::is_file(p)) return p;
		}
	}
	if (own_dir.len == 0) return "";
	if (!file::is_dir(own_dir)) return "";
	PathList? files = path::ls(tmem, path::tnew(own_dir)!!);
	if (catch files) return "";
	String best = "";
	foreach (f : files)
	{
		String name = (String)f;
		if (!is_soundfont(name)) continue;
		if (best.len == 0 || name.compare_to(best) < 0) best = name;
	}
	return best.len ? string::tformat("%s/%s", own_dir, best) : "";
}

<* A SoundFont file by its name (.sf2, .sf3). *>
fn bool is_soundfont(String name)
{
	@pool()
	{
		String lower = name.to_lower_tcopy();
		return lower.ends_with(".sf2") || lower.ends_with(".sf3");
	};
}

enum SynthState : char
{
	NOT_LOADED,
	LOADING,
	READY,
	FAILED,
}

<*
 FluidSynth instance plus its settings. The SoundFont loads on a worker thread; until `state` is READY the
 audio thread must not touch `synth`.
*>
struct Synth
{
	FluidSettings* settings;
	FluidSynth* synth;
	Atomic{char} state;
	String soundfont;
	Thread loader;
	bool loader_started;
	CInt sf_id;          // the loaded SoundFont's id (-1: none)
	CInt old_sf_id;      // the one a reload replaces, unloaded once the new one is in
	float sample_rate;
}

fn void? Synth.init(&self, float sample_rate)
{
	*self = {};
	self.sample_rate = sample_rate;
	// mtrain renders FluidSynth itself, so register no audio drivers: otherwise creating the settings probes
	// every ALSA/SDL/... output and prints a screen full of errors.
	ZString[1] none = { null };
	fluid_audio_driver_register(&none);
	self.settings = new_fluid_settings();
	fluid_settings_setnum(self.settings, "synth.sample-rate", sample_rate);
	fluid_settings_setint(self.settings, "synth.polyphony", 256);
	// Channels 0-15 belong to the keyboards played live (their own channels); the score plays on 16 and up, which
	// no MIDI device can reach (play::CHANNEL_RIGHT / CHANNEL_LEFT).
	fluid_settings_setint(self.settings, "synth.midi-channels", SYNTH_CHANNELS);
	fluid_settings_setint(self.settings, "synth.chorus.active", 0); // chorus sounds wrong on a piano
	fluid_settings_setint(self.settings, "synth.reverb.active", 1);
	self.synth = new_fluid_synth(self.settings);
	if (!self.synth) return io::GENERAL_ERROR~;
	fluid_synth_set_gain(self.synth, DEFAULT_GAIN);
	self.sf_id = -1;
	self.old_sf_id = -1;
	self.state.store(SynthState.NOT_LOADED.ordinal);
}

<* Swaps in another SoundFont (in the background); the old one is unloaded once the new one has loaded. *>
fn void Synth.reload_async(&self, String path)
{
	if (self.loader_started) (void)self.loader.join();
	self.loader_started = false;
	if (self.soundfont.len) free(self.soundfont);
	self.soundfont = {};
	self.old_sf_id = self.sf_id;
	self.load_async(path);
}

<* Starts loading a SoundFont in the background. *>
fn void Synth.load_async(&self, String path)
{
	self.soundfont = path.copy(mem);
	self.state.store(SynthState.LOADING.ordinal);
	if (catch self.loader.create(&loader_thread, self))
	{
		self.state.store(SynthState.FAILED.ordinal);
		return;
	}
	self.loader_started = true;
}

<* Loads synchronously (tests). *>
fn bool Synth.load(&self, String path)
{
	self.soundfont = path.copy(mem);
	bool ok = fluid_synth_sfload(self.synth, path.zstr_tcopy(), 1) >= 0;
	self.state.store(ok ? SynthState.READY.ordinal : SynthState.FAILED.ordinal);
	return ok;
}

fn int loader_thread(void* arg) @private
{
	Synth* s = arg;
	ZString path = s.soundfont.zstr_copy(mem);
	defer free(path);
	CInt id = fluid_synth_sfload(s.synth, path, 1);
	if (id < 0) io::eprintfn("could not load SoundFont %s", s.soundfont);
	if (id >= 0)
	{
		if (s.old_sf_id >= 0) fluid_synth_sfunload(s.synth, s.old_sf_id, 1);
		s.old_sf_id = -1;
		s.sf_id = id;
	}
	s.state.store(id >= 0 ? SynthState.READY.ordinal : SynthState.FAILED.ordinal);
	return 0;
}

fn SynthState Synth.current_state(&self) => (SynthState)self.state.load(ACQUIRE);
fn bool Synth.ready(&self) => self.current_state() == READY;

fn void Synth.destroy(&self)
{
	if (self.loader_started) (void)self.loader.join();
	if (self.synth) delete_fluid_synth(self.synth);
	if (self.settings) delete_fluid_settings(self.settings);
	if (self.soundfont.len) free(self.soundfont);
	*self = {};
}

<* Renders interleaved stereo into out (frames * 2 floats), replacing its contents. *>
fn void Synth.render(&self, float* out, uint frames)
{
	fluid_synth_write_float(self.synth, (CInt)frames, out, 0, 2, out, 1, 2);
}

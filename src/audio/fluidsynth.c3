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
extern fn CInt fluid_synth_program_select(FluidSynth* synth, CInt chan, CInt sfont_id, CInt bank, CInt preset);
extern fn CInt fluid_synth_unset_program(FluidSynth* synth, CInt chan);
extern fn CInt fluid_synth_get_program(FluidSynth* synth, CInt chan, CInt* sfont_id, CInt* bank, CInt* preset);
extern fn CInt fluid_synth_set_bank_offset(FluidSynth* synth, CInt sfont_id, CInt offset);
extern fn CInt fluid_synth_set_channel_type(FluidSynth* synth, CInt chan, CInt type);
extern fn void* fluid_synth_get_sfont_by_id(FluidSynth* synth, CInt id);
extern fn void* fluid_sfont_get_preset(void* sfont, CInt bank, CInt prenum);
extern fn CInt fluid_synth_all_notes_off(FluidSynth* synth, CInt chan);
extern fn CInt fluid_synth_all_sounds_off(FluidSynth* synth, CInt chan);
extern fn void fluid_synth_set_gain(FluidSynth* synth, float gain);
extern fn CInt fluid_synth_get_active_voice_count(FluidSynth* synth);
extern fn CInt fluid_synth_write_float(FluidSynth* synth, CInt len, void* lout, CInt loff, CInt lincr,
                                       void* rout, CInt roff, CInt rincr);

<* Measured with Salamander: a loud five-note chord peaks at about -6.7 dBFS at gain 0.4; 1.0 clips. *>
const float DEFAULT_GAIN = 0.4f;

const int SYNTH_CHANNELS = 48; // FluidSynth wants a multiple of 16: live 0-15, the hands 16-17, the parts played along 32-47 (D365)

<*
 D365: a General MIDI SoundFont for the parts played along when the player's SoundFont lacks an instrument (a piano
 SoundFont has only pianos). The first of these that exists and is not the player's own is loaded when a piece with
 such parts opens.
*>
const String[3] GM_CANDIDATES = {
	"/usr/share/soundfonts/FluidR3_GM.sf2",
	"/usr/share/soundfonts/FluidR3_GM.sf3",
	"/usr/share/soundfonts/freepats-general-midi.sf2",
};

<* Its banks are moved up by this much, so the presets of the player's SoundFont (the hands, live playing) come first. *>
const CInt GM_BANK_OFFSET = 200;
const CInt FLUID_OK = 0;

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
	// D365: the General MIDI SoundFont for the parts played along
	Atomic{char} gm_state;
	Thread gm_loader;
	bool gm_started;
	String gm_path;
	CInt gm_id;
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
	self.gm_id = -1;
	self.state.store(SynthState.NOT_LOADED.ordinal);
	self.gm_state.store(SynthState.NOT_LOADED.ordinal);
	// D365: the channels played along, 32 + the file's channel: 41 is the file's drum channel.
	fluid_synth_set_channel_type(self.synth, 32 + 9, 1);
}

<*
 D365: loads the General MIDI SoundFont for the parts played along in the background (once; nothing when there is
 none, or it is the player's own SoundFont).
*>
fn void Synth.want_gm(&self)
{
	if (self.gm_started || !self.synth) return;
	self.gm_started = true;
	foreach (p : GM_CANDIDATES)
	{
		if (!file::is_file(p) || p == self.soundfont) continue;
		self.gm_path = p;
		break;
	}
	if (!self.gm_path.len)
	{
		self.gm_state.store(SynthState.FAILED.ordinal);
		return;
	}
	self.gm_state.store(SynthState.LOADING.ordinal);
	if (catch self.gm_loader.create(&gm_loader_thread, self))
	{
		self.gm_started = false;
		self.gm_state.store(SynthState.FAILED.ordinal);
		return;
	}
}

fn int gm_loader_thread(void* arg) @private
{
	Synth* s = arg;
	ZString path = s.gm_path.zstr_copy(mem);
	defer free(path);
	// Not resetting the channels' presets: the player's SoundFont stays theirs.
	CInt id = fluid_synth_sfload(s.synth, path, 0);
	if (id < 0)
	{
		io::eprintfn("could not load SoundFont %s", s.gm_path);
		s.gm_state.store(SynthState.FAILED.ordinal);
		return 0;
	}
	fluid_synth_set_bank_offset(s.synth, id, GM_BANK_OFFSET);
	s.gm_id = id;
	s.gm_state.store(SynthState.READY.ordinal);
	return 0;
}

fn bool Synth.gm_ready(&self) => (SynthState)self.gm_state.load(ACQUIRE) == READY;

<*
 Whether the audio thread may use the synth: its SoundFont is in, and the General MIDI one is not being loaded (D365;
 FluidSynth holds its lock while loading, which would stall the audio thread).
*>
fn bool Synth.usable(&self) => self.ready() && (SynthState)self.gm_state.load(ACQUIRE) != LOADING;

<* Whether a SoundFont has a preset (without FluidSynth's error message when it doesn't). *>
fn bool Synth.has_preset(&self, CInt sfont_id, CInt bank, CInt program)
{
	if (sfont_id < 0) return false;
	void* sf = fluid_synth_get_sfont_by_id(self.synth, sfont_id);
	return sf && fluid_sfont_get_preset(sf, bank, program);
}

<*
 D365 (audio thread): the instrument of a channel played along: from the General MIDI SoundFont, else the player's;
 an instrument neither has is replaced by the nearest one of its General MIDI family (eight programs), a melody
 instrument by the piano at last; a drum kit by the standard kit, else the channel is silent.
*>
fn void Synth.select_program(&self, CInt chan, CInt program, bool drums)
{
	CInt bank = drums ? 128 : 0;
	CInt[2] fonts = { self.gm_ready() ? self.gm_id : -1, self.sf_id };
	CInt[2] offsets = { GM_BANK_OFFSET, 0 };
	// The program itself, then the others of its family nearest first (drums: the standard kit).
	CInt[9] tries;
	int n = 0;
	tries[n++] = program;
	if (drums)
	{
		if (program != 0) tries[n++] = 0;
	}
	else
	{
		CInt family = program / 8 * 8;
		for (CInt d = 1; d < 8; d++)
		{
			foreach (sign : (CInt[2]){ -1, 1 })
			{
				CInt p = program + sign * d;
				if (p >= family && p < family + 8 && n < 8) tries[n++] = p;
			}
		}
	}
	for (int k = 0; k < n; k++)
	{
		foreach (f, id : fonts)
		{
			if (!self.has_preset(id, bank, tries[k])) continue;
			fluid_synth_program_select(self.synth, chan, id, bank + offsets[f], tries[k]);
			return;
		}
	}
	if (!drums)
	{
		foreach (f, id : fonts)
		{
			if (!self.has_preset(id, 0, 0)) continue;
			fluid_synth_program_select(self.synth, chan, id, offsets[f], 0);
			return;
		}
	}
	fluid_synth_unset_program(self.synth, chan);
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
	CInt id = fluid_synth_sfload(self.synth, path.zstr_tcopy(), 1);
	bool ok = id >= 0;
	if (ok) self.sf_id = id;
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
	if (self.gm_started && self.gm_path.len) (void)self.gm_loader.join();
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

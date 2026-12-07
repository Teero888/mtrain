// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The audio engine (D21): one miniaudio playback stream filled by mtrain's own mixer with FluidSynth (the
 piano, D03), the synthesized metronome and UI sounds (D57). The callback runs on miniaudio's thread (D47),
 publishes the audio clock (D46) and never allocates. Other threads talk to it through lock-free queues.
*>
module mtrain::audio;
import mtrain::midi, mtrain::play;
import std::io, std::atomic, std::math, std::time::clock;

// csrc/audio_shim.c
alias MtAudio = void;
alias MtAudioCallback = fn void(void* user, float* out, uint frames, uint channels);
extern fn MtAudio* mt_audio_open(uint sample_rate, uint period_frames, uint periods, MtAudioCallback cb, void* user, CInt backend);
extern fn CInt mt_audio_start(MtAudio* a);
extern fn void mt_audio_stop(MtAudio* a);
extern fn void mt_audio_close(MtAudio* a);
extern fn uint mt_audio_sample_rate(MtAudio* a);
extern fn uint mt_audio_period_frames(MtAudio* a);
extern fn uint mt_audio_periods(MtAudio* a);
extern fn ZString mt_audio_backend_name(MtAudio* a);
extern fn ZString mt_audio_device_name(MtAudio* a);

const uint DEFAULT_SAMPLE_RATE = 48000;
// D110: 2 x 128 frames = 256 (5.3 ms at 48 kHz), the smallest buffer PipeWire's PulseAudio layer actually runs
// at (its minimum quantum for these streams is 256); smaller requests are granted but cannot lower the delay.
// miniaudio's old default here was 3 x 256 = 768 frames (16 ms), still used if the device refuses ours.
// Android: 2 x 256 (10.7 ms); 128-frame blocks crackled in dense passages on a phone (FluidSynth missed deadlines).
const uint DEFAULT_PERIOD = env::ANDROID ? 256 : 128;
const uint DEFAULT_PERIODS = 2;
const uint FALLBACK_PERIOD = 256;
const uint FALLBACK_PERIODS = 3;
const uint MAX_BLOCK = 4096;     // frames processed per mixer step

faultdef AUDIO_OPEN_FAILED, AUDIO_START_FAILED;

enum Backend : char (String name)
{
	DEFAULT { "default" }, // miniaudio's own order (PulseAudio first on Linux, WASAPI on Windows)
	NULL { "null" },       // silent device for tests
	ALSA { "alsa" },
	PULSE { "pulse" },
	JACK { "jack" },
	WASAPI { "wasapi" },   // Windows
	DSOUND { "dsound" },   // Windows: DirectSound, the older API
}

enum CommandKind : char
{
	NOTE_ON,
	NOTE_OFF,
	CONTROL,
	ALL_NOTES_OFF,
	METRONOME_START,
	METRONOME_STOP,
	UI_SOUND,
	MASTER_VOLUME,
	UI_VOLUME,
	METRONOME_VOLUME,
	PIANO_VOLUME,      // the synth only (D228): the piece and your own playing
	CLICK,             // one metronome click (a = 1: accented); used with a frame
	CHANNEL_NOTES_OFF, // all notes of one channel off
	CLEAR_SCHEDULED,   // drops every command still waiting for its frame
	PROGRAM,           // D365: a channel played along gets program a (b = 1: a drum kit)
	PITCH_BEND,        // D365: a = low 7 bits, b = high 7 bits
}

struct Command
{
	CommandKind kind;
	char channel;
	char a;      // note / controller / UiSound / beats per bar / accent
	char b;      // velocity / value
	float value; // bpm / volume
	ulong frame; // when to apply it on the audio timeline (0 = at once); see Audio.schedule
}

const uint PENDING_MAX = 4096; // scheduled commands waiting for their frame

const uint COMMAND_QUEUE_SIZE = 1024; // power of two

<* Single-producer (main thread) / single-consumer (audio thread) command ring. *>
struct CommandQueue
{
	Command[COMMAND_QUEUE_SIZE] buf;
	Atomic{uint} head;
	Atomic{uint} tail;
}

fn bool CommandQueue.push(&self, Command c)
{
	uint head = self.head.load(RELAXED);
	if (head - self.tail.load(ACQUIRE) >= COMMAND_QUEUE_SIZE) return false;
	self.buf[head & (COMMAND_QUEUE_SIZE - 1)] = c;
	self.head.store(head + 1, RELEASE);
	return true;
}

fn bool CommandQueue.pop(&self, Command* out)
{
	uint tail = self.tail.load(RELAXED);
	if (tail == self.head.load(ACQUIRE)) return false;
	*out = self.buf[tail & (COMMAND_QUEUE_SIZE - 1)];
	self.tail.store(tail + 1, RELEASE);
	return true;
}

struct Audio
{
	MtAudio* device;      // null in offline mode (tests) and while suspended
	Backend backend;      // as requested, for resume()
	uint want_period;
	uint want_periods;
	bool suspended;       // Android background: the device is closed, the synth kept
	uint sample_rate;
	uint period;
	uint periods;
	Synth synth;
	BlipBank blips;
	Metronome metronome;
	AudioClock clock;
	CommandQueue commands;     // main thread -> audio
	EventQueue live_midi;      // MIDI thread -> audio: live playing through the synth
	Command[PENDING_MAX] pending; // audio thread only: scheduled commands, sorted by frame
	uint pending_n;
	ulong frames_done;         // audio thread only
	float master_volume;       // audio thread only
	float ui_volume;           // audio thread only
	float metronome_volume;    // audio thread only
	float piano_volume;        // audio thread only
	char[16] back_program;     // D365, audio thread only: the programs of the channels played along (32 + i) ...
	ushort back_drums;         // ... which are drum kits
	ushort back_set;           // ... which were set
	bool gm_applied;           // ... and set again once the General MIDI SoundFont is in
	float[MAX_BLOCK * 2] scratch;
	// Stats (written by the audio thread)
	Atomic{long} callback_ns_last;
	Atomic{long} callback_ns_max;
	Atomic{ulong} callbacks;
}

<* Opens the output device (null_backend: silent device) and starts the stream. *>
fn void? Audio.init(&self, Backend backend = DEFAULT, uint sample_rate = DEFAULT_SAMPLE_RATE, uint period = DEFAULT_PERIOD,
                    uint periods = DEFAULT_PERIODS)
{
	self.init_offline(sample_rate)!;
	self.backend = backend;
	self.want_period = period;
	self.want_periods = periods;
	if (catch err = self.open_device())
	{
		self.synth.destroy();
		return err~;
	}
}

<* Opens and starts the device at self.sample_rate (the synth keeps rendering at the rate it was made for). *>
fn void? Audio.open_device(&self)
{
	uint sample_rate = self.sample_rate;
	uint period = self.want_period;
	uint periods = self.want_periods;
	self.device = mt_audio_open(sample_rate, period, periods, &audio_callback, self, self.backend.ordinal);
	if (!self.device && (period != FALLBACK_PERIOD || periods != FALLBACK_PERIODS))
	{
		io::eprintfn("audio: a %d x %d frame buffer was refused, using %d x %d", period, periods, FALLBACK_PERIOD, FALLBACK_PERIODS);
		self.device = mt_audio_open(sample_rate, FALLBACK_PERIOD, FALLBACK_PERIODS, &audio_callback, self, self.backend.ordinal);
	}
	if (!self.device) return AUDIO_OPEN_FAILED~;
	// The device may have chosen a different rate or period than requested.
	self.sample_rate = mt_audio_sample_rate(self.device);
	self.period = mt_audio_period_frames(self.device);
	self.periods = mt_audio_periods(self.device);
	if (self.sample_rate != sample_rate)
	{
		// FluidSynth must render at the device rate.
		self.synth.destroy();
		self.synth.init((float)self.sample_rate)!;
	}
	self.blips.sample_rate = (float)self.sample_rate;
	self.clock.init(self.sample_rate);
	if (!mt_audio_start(self.device))
	{
		mt_audio_close(self.device);
		self.device = null;
		return AUDIO_START_FAILED~;
	}
}

<*
 Android background (D345): stops and closes the output stream, so the system never kills mtrain with a stream
 running. The synth and its SoundFont stay loaded; sounding notes are cut.
*>
fn void Audio.suspend(&self)
{
	if (!self.device || self.suspended) return;
	mt_audio_stop(self.device);
	mt_audio_close(self.device);
	self.device = null;
	self.suspended = true;
	// The audio thread is gone: the main thread may touch the synth until resume().
	if (self.synth.ready()) fluid_synth_all_notes_off(self.synth.synth, -1);
}

<* Reopens the stream after suspend(). On failure it stays suspended and the next resume() tries again. *>
fn void? Audio.resume(&self)
{
	if (!self.suspended) return;
	// Live MIDI that came in while in the background is stale; the audio thread is its only other consumer.
	MidiEvent ev;
	while (self.live_midi.pop(&ev)) {}
	self.open_device()!;
	self.suspended = false;
}

<* No device: the mixer is driven by calling render() directly (unit tests, offline rendering). *>
fn void? Audio.init_offline(&self, uint sample_rate = DEFAULT_SAMPLE_RATE)
{
	*self = {};
	self.sample_rate = sample_rate;
	self.master_volume = 1;
	self.ui_volume = 1;
	self.metronome_volume = 1;
	self.piano_volume = 1;
	self.synth.init((float)sample_rate)!;
	self.blips.sample_rate = (float)sample_rate;
	self.clock.init(sample_rate);
}

fn void Audio.destroy(&self)
{
	if (self.device)
	{
		mt_audio_stop(self.device);
		mt_audio_close(self.device);
		self.device = null;
	}
	self.synth.destroy();
}

fn String Audio.backend_name(&self) => self.device ? mt_audio_backend_name(self.device).str_view() : "offline";
fn String Audio.device_name(&self) => self.device ? mt_audio_device_name(self.device).str_view() : "-";

<* Estimated output latency of the device buffer in milliseconds (period * periods). *>
fn double Audio.buffer_latency_ms(&self) => self.sample_rate ? (double)self.period * self.periods * 1000 / self.sample_rate : 0;

// ---------------------------------------------------------------------------------------------
// Main-thread API (all lock-free)

fn void Audio.note_on(&self, char channel, char note, char velocity) => self.commands.push({ NOTE_ON, channel, note, velocity, 0, 0 });
fn void Audio.note_off(&self, char channel, char note) => self.commands.push({ NOTE_OFF, channel, note, 0, 0, 0 });
fn void Audio.control(&self, char channel, char controller, char value) => self.commands.push({ CONTROL, channel, controller, value, 0, 0 });
fn void Audio.all_notes_off(&self) => self.commands.push({ .kind = ALL_NOTES_OFF });
fn void Audio.metronome_start(&self, float bpm, int beats_per_bar) => self.commands.push({ .kind = METRONOME_START, .a = (char)beats_per_bar, .value = bpm });
fn void Audio.metronome_stop(&self) => self.commands.push({ .kind = METRONOME_STOP });
fn void Audio.ui_sound(&self, UiSound s) => self.commands.push({ .kind = UI_SOUND, .a = s.ordinal });
fn void Audio.set_master_volume(&self, float v) => self.commands.push({ .kind = MASTER_VOLUME, .value = v });
fn void Audio.set_ui_volume(&self, float v) => self.commands.push({ .kind = UI_VOLUME, .value = v });
fn void Audio.set_metronome_volume(&self, float v) => self.commands.push({ .kind = METRONOME_VOLUME, .value = v });
fn void Audio.set_piano_volume(&self, float v) => self.commands.push({ .kind = PIANO_VOLUME, .value = v });

<*
 Sends c to be applied exactly at audio frame `frame` (D46: the audio clock is the timeline). Commands are
 applied in frame order, sample-accurately: the synth renders up to the frame, then the command applies.
 Frames already past apply at the start of the next block. Returns false when the queue is full.
*>
fn bool Audio.schedule(&self, Command c, ulong frame)
{
	c.frame = math::max(frame, 1UL);
	return self.commands.push(c);
}

fn void Audio.channel_notes_off(&self, char channel) => self.commands.push({ .kind = CHANNEL_NOTES_OFF, .channel = channel });
fn void Audio.clear_scheduled(&self) => self.commands.push({ .kind = CLEAR_SCHEDULED });

// ---------------------------------------------------------------------------------------------
// Audio thread

fn void audio_callback(void* user, float* out, uint frames, uint channels) @private
{
	Audio* a = user;
	long t0 = (long)clock::now();
	a.clock.publish(a.frames_done, t0);
	a.render(out, frames, channels);
	long dt = (long)clock::now() - t0;
	a.callback_ns_last.store(dt, RELAXED);
	if (dt > a.callback_ns_max.load(RELAXED)) a.callback_ns_max.store(dt, RELAXED);
	a.callbacks.add(1, RELAXED);
}

fn void Audio.apply_command(&self, Command* c)
{
	bool synth_ok = self.synth.usable();
	switch (c.kind)
	{
		case NOTE_ON: if (synth_ok) fluid_synth_noteon(self.synth.synth, c.channel, c.a, c.b);
		case NOTE_OFF: if (synth_ok) fluid_synth_noteoff(self.synth.synth, c.channel, c.a);
		case CONTROL: if (synth_ok) fluid_synth_cc(self.synth.synth, c.channel, c.a, c.b);
		case ALL_NOTES_OFF: if (synth_ok) fluid_synth_all_notes_off(self.synth.synth, -1);
		case METRONOME_START: self.metronome.start((double)self.frames_done, c.value, c.a, self.metronome_volume);
		case METRONOME_STOP: self.metronome.enabled = false;
		case UI_SOUND: self.blips.ui_sound((UiSound)c.a, self.ui_volume);
		case MASTER_VOLUME: self.master_volume = math::clamp(c.value, 0.0f, 2.0f);
		case UI_VOLUME: self.ui_volume = math::clamp(c.value, 0.0f, 2.0f);
		case PIANO_VOLUME: self.piano_volume = math::clamp(c.value, 0.0f, 2.0f);
		case METRONOME_VOLUME:
			self.metronome_volume = math::clamp(c.value, 0.0f, 2.0f);
			self.metronome.volume = self.metronome_volume;
		case CLICK:
			if (c.a)
			{
				self.blips.trigger(0, 1760, 1760, 0.6f * self.metronome_volume, 0.045f);
			}
			else
			{
				self.blips.trigger(0, 1175, 1175, 0.4f * self.metronome_volume, 0.035f);
			}
		case CHANNEL_NOTES_OFF:
			if (synth_ok)
			{
				fluid_synth_all_notes_off(self.synth.synth, c.channel);
				fluid_synth_cc(self.synth.synth, c.channel, 64, 0);
			}
		case CLEAR_SCHEDULED: self.pending_n = 0;
		case PROGRAM:
			int i = c.channel - 32;
			if (i >= 0 && i < 16)
			{
				self.back_program[i] = c.a;
				if (c.b) { self.back_drums |= (ushort)(1 << i); } else { self.back_drums &= (ushort)~(1 << i); }
				self.back_set |= (ushort)(1 << i);
			}
			if (synth_ok) self.synth.select_program(c.channel, c.a, c.b != 0);
		case PITCH_BEND: if (synth_ok) fluid_synth_pitch_bend(self.synth.synth, c.channel, (CInt)c.b << 7 | c.a);
	}
}

<* D365 (audio thread): once the General MIDI SoundFont is in, the channels played along take their instruments from it. *>
fn void Audio.apply_gm(&self)
{
	if (self.gm_applied || !self.synth.gm_ready() || !self.synth.usable()) return;
	self.gm_applied = true;
	fluid_synth_all_notes_off(self.synth.synth, -1); // what began before the load and lost its release
	for (int i = 0; i < 16; i++)
	{
		if (self.back_set & (1 << i)) self.synth.select_program(32 + i, self.back_program[i], (self.back_drums & (1 << i)) != 0);
	}
}

<* D365: the General MIDI SoundFont for a piece with parts played along (loaded once, in the background). *>
fn void Audio.want_gm(&self) => self.synth.want_gm();

<* Audio thread: keeps a scheduled command until its frame (sorted insert; usually it goes at the end). *>
fn void Audio.add_pending(&self, Command* c)
{
	if (self.pending_n == PENDING_MAX)
	{
		self.apply_command(c); // full: better early than never
		return;
	}
	uint i = self.pending_n;
	while (i > 0 && self.pending[i - 1].frame > c.frame)
	{
		self.pending[i] = self.pending[i - 1];
		i--;
	}
	self.pending[i] = *c;
	self.pending_n++;
}

<* Audio thread: applies the scheduled commands due by frames_done. *>
fn void Audio.apply_due(&self)
{
	uint k = 0;
	while (k < self.pending_n && self.pending[k].frame <= self.frames_done)
	{
		self.apply_command(&self.pending[k]);
		k++;
	}
	if (k == 0) return;
	for (uint i = k; i < self.pending_n; i++) self.pending[i - k] = self.pending[i];
	self.pending_n -= k;
}

fn void Audio.apply_midi(&self, MidiEvent* ev)
{
	if (!self.synth.usable()) return;
	FluidSynth* s = self.synth.synth;
	switch (ev.kind)
	{
		case NOTE_ON:
			if (ev.data2 > 0) { fluid_synth_noteon(s, ev.channel, ev.data1, ev.data2); } else { fluid_synth_noteoff(s, ev.channel, ev.data1); }
		case NOTE_OFF: fluid_synth_noteoff(s, ev.channel, ev.data1);
		case CONTROL: fluid_synth_cc(s, ev.channel, ev.data1, ev.data2);
		case PITCH_BEND: fluid_synth_pitch_bend(s, ev.channel, ev.bend + 8192);
		default: break;
	}
}

<* Mixes the next `frames` frames into out (interleaved, `channels` channels). Audio thread / tests. *>
fn void Audio.render(&self, float* out, uint frames, uint channels = 2)
{
	// Commands and live MIDI apply at the start of the block (lowest latency for live playing).
	Command c;
	while (self.commands.pop(&c))
	{
		if (c.frame > self.frames_done)
		{
			self.add_pending(&c);
		}
		else
		{
			self.apply_command(&c);
		}
	}
	MidiEvent ev;
	while (self.live_midi.pop(&ev)) self.apply_midi(&ev);
	self.apply_gm();

	uint done = 0;
	while (done < frames)
	{
		// Scheduled commands split the block at their frames.
		self.apply_due();
		uint n = math::min(frames - done, MAX_BLOCK);
		if (self.pending_n && self.pending[0].frame < self.frames_done + n) n = (uint)(self.pending[0].frame - self.frames_done);
		float* buf = &self.scratch;
		if (self.synth.usable())
		{
			self.synth.render(buf, n);
			if (self.piano_volume != 1) foreach (&v : buf[:n * 2]) *v *= self.piano_volume;
		}
		else
		{
			buf[:n * 2] = 0;
		}
		self.metronome.schedule(&self.blips, self.frames_done, n, (float)self.sample_rate);
		self.blips.mix(buf, n);
		for (uint i = 0; i < n; i++)
		{
			float l = buf[i * 2] * self.master_volume;
			float r = buf[i * 2 + 1] * self.master_volume;
			float* o = &out[(done + i) * channels];
			o[0] = l;
			if (channels > 1) o[1] = r;
			for (uint ch = 2; ch < channels; ch++) o[ch] = 0;
		}
		self.frames_done += n;
		done += n;
	}
}

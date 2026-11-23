// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Synthesized sounds (D57): the metronome click and the UI sounds are generated in code, no sample files.
 Everything here runs on the audio thread and never allocates.
*>
module mtrain::audio;
import std::math;

<* A decaying sine blip, optionally sweeping in pitch. *>
struct Blip
{
	bool active;
	int delay;       // frames until it starts (sample-accurate scheduling within a block)
	double phase;
	double freq;
	double freq_end; // pitch at the end of the blip (== freq for a plain click)
	float amp;
	float decay;     // per-frame amplitude multiplier
	int length;      // frames
	int pos;
}

const int MAX_BLIPS = 16;

struct BlipBank
{
	Blip[MAX_BLIPS] blips;
	float sample_rate;
}

<* Starts a blip `delay` frames into the next rendered block. Steals the oldest one when all are busy. *>
fn void BlipBank.trigger(&self, int delay, double freq, double freq_end, float amp, float duration_s)
{
	Blip* slot = &self.blips[0];
	foreach (&b : self.blips)
	{
		if (!b.active)
		{
			slot = b;
			break;
		}
		if (b.pos > slot.pos) slot = b;
	}
	int len = (int)(duration_s * self.sample_rate);
	*slot = {
		.active = true,
		.delay = delay,
		.freq = freq,
		.freq_end = freq_end,
		.amp = amp,
		// Fall to about -60 dB over the duration.
		.decay = (float)math::exp(math::ln(0.001) / math::max(len, 1)),
		.length = len,
	};
}

<* Adds all active blips into an interleaved stereo buffer. *>
fn void BlipBank.mix(&self, float* out, uint frames)
{
	foreach (&b : self.blips)
	{
		if (!b.active) continue;
		uint start = b.delay > 0 ? (uint)b.delay : 0;
		if (start >= frames)
		{
			b.delay -= (int)frames;
			continue;
		}
		b.delay = 0;
		for (uint i = start; i < frames; i++)
		{
			if (b.pos >= b.length)
			{
				b.active = false;
				break;
			}
			double t = (double)b.pos / b.length;
			double f = b.freq + (b.freq_end - b.freq) * t;
			b.phase += f / self.sample_rate;
			if (b.phase >= 1) b.phase -= 1;
			// 1 ms fade-in avoids a click at the very start.
			float attack = math::min(1.0f, b.pos / (self.sample_rate * 0.001f));
			float s = (float)math::sin(b.phase * 2 * math::PI) * b.amp * attack;
			out[i * 2] += s;
			out[i * 2 + 1] += s;
			b.amp *= b.decay;
			b.pos++;
		}
	}
}

<* Metronome (D20): accented downbeat, volume adjustable, sample-accurate on the audio timeline. *>
struct Metronome
{
	bool enabled;
	double bpm;
	int beats_per_bar;
	float volume;
	double next_beat_frame; // absolute frame of the next click
	long beat;              // index of the next click (0 = downbeat)
}

fn void Metronome.start(&self, double at_frame, double bpm, int beats_per_bar, float volume)
{
	self.enabled = true;
	self.bpm = bpm;
	self.beats_per_bar = math::max(beats_per_bar, 1);
	self.volume = volume;
	self.next_beat_frame = at_frame;
	self.beat = 0;
}

<* Schedules the clicks that fall into [block_start, block_start + frames). *>
fn void Metronome.schedule(&self, BlipBank* bank, ulong block_start, uint frames, float sample_rate)
{
	if (!self.enabled || self.bpm <= 0) return;
	double frames_per_beat = 60.0 * sample_rate / self.bpm;
	double end = (double)block_start + frames;
	while (self.next_beat_frame < end)
	{
		int offset = (int)math::max(0.0, math::round(self.next_beat_frame - block_start));
		bool accent = self.beat % self.beats_per_bar == 0;
		if (accent)
		{
			bank.trigger(offset, 1760, 1760, 0.6f * self.volume, 0.045f);
		}
		else
		{
			bank.trigger(offset, 1175, 1175, 0.4f * self.volume, 0.035f);
		}
		self.beat++;
		self.next_beat_frame += frames_per_beat;
	}
}

enum UiSound : char
{
	CLICK,       // buttons, toggles
	CONFIRM,     // starting a run, saving
	COMBO_BREAK, // a missed or wrong note breaking combo (D52)
}

fn void BlipBank.ui_sound(&self, UiSound s, float volume)
{
	switch (s)
	{
		case CLICK: self.trigger(0, 2400, 2000, 0.12f * volume, 0.025f);
		case CONFIRM:
			self.trigger(0, 880, 880, 0.18f * volume, 0.09f);
			self.trigger((int)(0.07f * self.sample_rate), 1320, 1320, 0.18f * volume, 0.12f);
		case COMBO_BREAK: self.trigger(0, 320, 110, 0.35f * volume, 0.22f);
	}
}

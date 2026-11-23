// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The audio clock is the master timeline (D46): song position = frames actually produced for the sound card.
 The audio callback publishes (frames produced so far, monotonic time) at the start of every block; other
 threads convert monotonic timestamps (e.g. MIDI events) to audio frames with it. A sequence lock keeps the
 pair consistent without blocking the audio thread.
*>
module mtrain::play;
import std::atomic, std::time::clock;

struct AudioClock
{
	Atomic{uint} seq;
	Atomic{ulong} frames;   // frames produced before the current block
	Atomic{long} mono_ns;   // when that block started being produced
	uint sample_rate;
}

fn void AudioClock.init(&self, uint sample_rate)
{
	*self = {};
	self.sample_rate = sample_rate;
}

<* Audio thread: called at the start of every block. *>
fn void AudioClock.publish(&self, ulong frames, long mono_ns)
{
	uint s = self.seq.load(RELAXED);
	self.seq.store(s + 1, RELEASE); // odd: write in progress
	self.frames.store(frames, RELAXED);
	self.mono_ns.store(mono_ns, RELAXED);
	self.seq.store(s + 2, RELEASE);
}

<* Reads a consistent (frames, mono_ns) pair. *>
fn void AudioClock.snapshot(&self, ulong* frames, long* mono_ns)
{
	while (true)
	{
		uint s1 = self.seq.load(ACQUIRE);
		if (s1 & 1) continue;
		ulong f = self.frames.load(RELAXED);
		long m = self.mono_ns.load(RELAXED);
		if (self.seq.load(ACQUIRE) == s1)
		{
			*frames = f;
			*mono_ns = m;
			return;
		}
	}
}

<* Audio frame position corresponding to a monotonic time (fractional, may lie in the past or future). *>
fn double AudioClock.frames_at(&self, long mono_ns)
{
	ulong f;
	long m;
	self.snapshot(&f, &m);
	return (double)f + (double)(mono_ns - m) * self.sample_rate / 1e9;
}

fn double AudioClock.frames_now(&self) => self.frames_at((long)clock::now());
fn double AudioClock.seconds_now(&self) => self.sample_rate > 0 ? self.frames_now() / self.sample_rate : 0;

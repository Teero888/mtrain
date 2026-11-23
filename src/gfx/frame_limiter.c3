// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx;
import std::time::clock, std::thread;

<*
 Caps the frame rate without vsync (D30: vsync off, cap = monitor refresh + 100 by default).
 Sleeps for most of the remaining frame time, then spins for the last ~1.5 ms for precision.
*>
struct FrameLimiter
{
	long period_ns;
	long next_ns;
}

const long SPIN_NS = 1_500_000;

<* fps <= 0 disables the cap. *>
fn void FrameLimiter.set_fps(&self, double fps)
{
	self.period_ns = fps > 0 ? (long)(1_000_000_000.0 / fps) : 0;
	self.next_ns = 0;
}

fn double FrameLimiter.fps(&self) => self.period_ns > 0 ? 1_000_000_000.0 / self.period_ns : 0;

fn void FrameLimiter.wait(&self)
{
	if (self.period_ns <= 0) return;
	long now = (long)clock::now();
	// Resynchronise after a stall instead of rushing to catch up.
	if (self.next_ns == 0 || now - self.next_ns > self.period_ns * 4) self.next_ns = now;
	self.next_ns += self.period_ns;
	long remaining = self.next_ns - now;
	if (remaining > SPIN_NS + 500_000) thread::sleep_ns((NanoDuration)(remaining - SPIN_NS));
	while ((long)clock::now() < self.next_ns) {}
}

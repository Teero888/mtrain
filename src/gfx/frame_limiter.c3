// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx;
import std::time::clock, std::thread;
extern fn uint time_begin_period(uint ms) @cname("timeBeginPeriod") @feat(WIN32);

<*
 Caps the frame rate without vsync (D30: vsync off, cap = monitor refresh + 100 by default).
 Sleeps for most of the remaining frame time, then spins for the last ~1.5 ms for precision. Windows sleeps in
 whole milliseconds and, by default, up to 15.6 ms too long: the timer is set to 1 ms while mtrain runs (the first
 capped frame asks for it; Windows drops it when the program ends) and the spin covers the last 2 ms.
*>
struct FrameLimiter
{
	long period_ns;
	long next_ns;
}

const long SPIN_NS = env::WIN32 ? 2_000_000 : 1_500_000;
bool fine_timer @private;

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
	$if env::WIN32:
		if (!fine_timer)
		{
			time_begin_period(1);
			fine_timer = true;
		}
	$endif
	long now = (long)clock::now();
	// Resynchronise after a stall instead of rushing to catch up.
	if (self.next_ns == 0 || now - self.next_ns > self.period_ns * 4) self.next_ns = now;
	self.next_ns += self.period_ns;
	long remaining = self.next_ns - now;
	if (remaining > SPIN_NS + 500_000) thread::sleep_ns((NanoDuration)(remaining - SPIN_NS));
	while ((long)clock::now() < self.next_ns) {}
}

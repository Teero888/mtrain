// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::winmm_test @feat(WIN32);
import mtrain::midi;

<* WinMM timestamps: the callback's jitter is left out, the result is never later than the callback, and a growing
   drift between the two clocks is followed slowly. *>
fn void winmm_event_times() @test
{
	InDevice d;
	d.start_ns = 1_000_000_000;
	// Stamp 10 ms, callback 0.4 ms later: that delay becomes the offset.
	assert(d.time_of(10, 1_010_400_000) == 1_010_400_000);
	// Stamp 20 ms, callback 3 ms late (jitter): placed at 20 ms + 0.4 ms.
	long t = d.time_of(20, 1_023_000_000);
	assert(t >= 1_020_400_000 && t < 1_020_402_000, "got %d", t);
	// A shorter delay lowers the offset.
	assert(d.time_of(30, 1_030_100_000) == 1_030_100_000);
	// Never later than the callback, even with a stamp in its future.
	assert(d.time_of(50, 1_040_000_000) <= 1_040_000_000);
}

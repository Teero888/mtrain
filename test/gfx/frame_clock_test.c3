// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::frame_clock_test;
import mtrain::gfx, std::math;

const long P = 16_666_667;

<* Swaps that return unevenly at a steady 60 Hz give frame times about one period apart. *>
fn void frame_clock_evens_out_jitter() @test
{
	FrameClock c;
	c.set(true, 60);
	long[8] jitter = { 0, 6_000_000, -5_000_000, 3_000_000, -7_000_000, 7_000_000, -2_000_000, 4_000_000 };
	long prev = c.tick(1_000_000_000);
	for (int i = 1; i < 400; i++)
	{
		long t = c.tick(1_000_000_000 + i * P + jitter[i % 8]);
		if (i > 100) assert(math::abs(t - prev - P) < 2_000_000, "frame %d: %d ns after the last", i, t - prev);
		prev = t;
	}
	// It still follows the real time.
	assert(math::abs(prev - (1_000_000_000 + 399 * P)) < P / 2);
}

<* A dropped frame moves on by two periods; a 120 Hz screen shown at 60 counts two periods per frame. *>
fn void frame_clock_counts_whole_periods() @test
{
	FrameClock c;
	c.set(true, 60);
	long t0 = c.tick(1_000_000_000);
	long t1 = c.tick(1_000_000_000 + P);
	long t2 = c.tick(1_000_000_000 + 3 * P);
	assert(math::abs(t1 - t0 - P) < 100_000);
	assert(math::abs(t2 - t1 - 2 * P) < 100_000);

	FrameClock d;
	d.set(true, 120);
	long prev = d.tick(1_000_000_000);
	for (int i = 1; i < 50; i++)
	{
		long t = d.tick(1_000_000_000 + i * P);
		assert(math::abs(t - prev - P) < 200_000, "frame %d: %d ns", i, t - prev);
		prev = t;
	}
}

<* Without vsync, and after a long stall, the measured time is used as it is. *>
fn void frame_clock_passes_through() @test
{
	FrameClock c;
	c.set(false, 60);
	assert(c.tick(123_456_789) == 123_456_789);
	assert(c.tick(130_000_000) == 130_000_000);
	c.set(true, 60);
	c.tick(1_000_000_000);
	c.tick(1_000_000_000 + P);
	assert(c.tick(3_000_000_000) == 3_000_000_000);
}

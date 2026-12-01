// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::gfx;
import std::math;

<*
 The time a frame is drawn for, made even when vsync is on. A vsync'd swap returns at uneven moments (the driver and
 the compositor queue frames: two swaps can return at once, the next one a whole refresh later), while the screen
 still shows the frames one refresh apart. Drawing each frame for the moment its swap returned makes the scrolling
 jump back and forth; this clock advances by whole refresh periods instead (one, or more when frames were dropped)
 and follows the measured time only slowly. Without vsync it returns the measured time unchanged.
*>
struct FrameClock
{
	bool smooth;      // vsync on
	long nominal_ns;  // the display's refresh period
	long period_ns;   // the refresh period as measured (follows nominal_ns within 10 %)
	long frame_ns;    // the last frame's time
	long last_ns;     // the last frame's measured time
}

const double FRAME_FOLLOW = 0.1;     // share of the gap to the measured time closed per frame
const double PERIOD_FOLLOW = 0.02;   // how fast the measured period is learned
const long FRAME_RESYNC_PERIODS = 3; // further off than this (a stall, a hidden window): start again

<* vsync on or off, and the display's refresh rate in Hz (a 120 Hz screen showing 60 frames a second works too:
   each frame then counts as two periods). *>
fn void FrameClock.set(&self, bool vsync, double refresh_hz)
{
	long nominal = refresh_hz > 0 ? (long)(1e9 / refresh_hz) : 16_666_667;
	if (vsync != self.smooth || nominal != self.nominal_ns)
	{
		self.smooth = vsync;
		self.nominal_ns = nominal;
		self.period_ns = nominal;
		self.frame_ns = 0;
	}
}

<* The time to draw this frame for, from the time measured at its start (monotonic nanoseconds). *>
fn long FrameClock.tick(&self, long measured)
{
	if (!self.smooth) return self.frame_ns = measured;
	long p = self.period_ns;
	if (self.frame_ns == 0 || math::abs(measured - self.frame_ns) > p * (FRAME_RESYNC_PERIODS + 1))
	{
		self.last_ns = measured;
		return self.frame_ns = measured;
	}
	// Whole periods since the last frame (at least one: every vsync'd swap shows a new frame on a new refresh).
	long n = math::max(1L, (long)math::round((double)(measured - self.frame_ns) / p));
	long t = self.frame_ns + n * p;
	t += (long)((double)(measured - t) * FRAME_FOLLOW);
	// Learn the real period (59.94 Hz, a compositor's own pace) from the measured gap per period.
	long gap = (measured - self.last_ns) / n;
	if (gap > 0)
	{
		long learned = p + (long)((double)(gap - p) * PERIOD_FOLLOW);
		self.period_ns = math::clamp(learned, self.nominal_ns * 9 / 10, self.nominal_ns * 11 / 10);
	}
	self.last_ns = measured;
	return self.frame_ns = t;
}

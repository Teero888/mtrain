// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Keeps the monitor on while the piano is in use (D268, D330). The system only counts its own input (computer
 keyboard, mouse), and the MIDI keyboard is read directly, so mtrain holds the screensaver off through SDL (X11,
 Wayland's idle inhibit, Android) while MIDI input is recent or the music runs. Without either, the hold ends and
 the monitor sleeps as usual. A monitor that is already off is not switched back on (D330).
*>
module mtrain::gfx;
import mtrain::gfx::sdl, mtrain::midi;

const double AWAKE_HOLD = 5.0; // seconds the screen stays held after the last activity

struct ScreenAwake
{
	bool held;           // the screensaver is held off
	double active_until; // hold until then (seconds, gfx::time)
}

fn void ScreenAwake.init(&self) => *self = {};

fn void ScreenAwake.destroy(&self)
{
	if (self.held) sdl::enable_screen_saver();
	*self = {};
}

<* MIDI that means somebody is at the instrument: everything but SysEx, which devices may send on their own. *>
fn bool is_player_activity(midi::MidiKind kind) => kind != SYSEX;

<* The piano was used. now: seconds (gfx::time). *>
fn void ScreenAwake.player_active(&self, double now) => self.active_until = now + AWAKE_HOLD;

<* Music is running. *>
fn void ScreenAwake.music_running(&self, double now) => self.active_until = now + AWAKE_HOLD;

<* Once a frame: starts or ends the hold. *>
fn void ScreenAwake.update(&self, double now)
{
	bool want = now < self.active_until;
	if (want == self.held) return;
	if (want)
	{
		sdl::disable_screen_saver();
	}
	else
	{
		sdl::enable_screen_saver();
	}
	self.held = want;
}

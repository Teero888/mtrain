// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Keeps the monitor on while the piano is in use (D268). X only counts its own input (computer keyboard, mouse), and
 the MIDI keyboard is read straight from ALSA, so mtrain tells the X server itself: activity restarts the server's
 idle time (screensaver and DPMS), and a key on the piano also switches a sleeping monitor back on. Without activity
 the monitor sleeps as usual; no setting of the user's is changed.

 Its own X connection; without an X server nothing happens.
*>
module mtrain::gfx @feat(LINUX);
import mtrain::midi;

alias XDisplay = void;
extern fn XDisplay* x_open_display(ZString name) @cname("XOpenDisplay");
extern fn CInt x_close_display(XDisplay* d) @cname("XCloseDisplay");
extern fn CInt x_reset_screen_saver(XDisplay* d) @cname("XResetScreenSaver");
extern fn CInt x_flush(XDisplay* d) @cname("XFlush");
extern fn CInt dpms_query_extension(XDisplay* d, CInt* event_base, CInt* error_base) @cname("DPMSQueryExtension");
extern fn CInt dpms_capable(XDisplay* d) @cname("DPMSCapable");
extern fn CInt dpms_info(XDisplay* d, ushort* level, char* enabled) @cname("DPMSInfo");
extern fn CInt dpms_force_level(XDisplay* d, ushort level) @cname("DPMSForceLevel");

const ushort DPMS_ON = 0;
const double AWAKE_EVERY = 1.0; // seconds: often enough for any timeout, and not a request per MIDI event

struct ScreenAwake
{
	XDisplay* display; // null: no X server
	bool dpms;         // the server can switch the monitor off
	double next_reset; // not before then (seconds)
	double next_wake;
}

fn void ScreenAwake.init(&self)
{
	*self = {};
	self.display = x_open_display(null);
	if (!self.display) return;
	CInt event_base;
	CInt error_base;
	self.dpms = dpms_query_extension(self.display, &event_base, &error_base) != 0 && dpms_capable(self.display) != 0;
}

fn void ScreenAwake.destroy(&self)
{
	if (self.display) x_close_display(self.display);
	*self = {};
}

<* MIDI that means somebody is at the instrument: everything but SysEx, which devices may send on their own. *>
fn bool is_player_activity(midi::MidiKind kind) => kind != SYSEX;

<* The piano was used: the monitor stays on, and comes back on if it is off. now: seconds (gfx::time). *>
fn void ScreenAwake.player_active(&self, double now)
{
	if (!self.display || now < self.next_wake) return;
	self.next_wake = now + AWAKE_EVERY;
	if (self.dpms)
	{
		ushort level;
		char enabled;
		// Forcing a level is an X error while DPMS is switched off (xset -dpms).
		if (dpms_info(self.display, &level, &enabled) != 0 && enabled != 0 && level != DPMS_ON)
		{
			dpms_force_level(self.display, DPMS_ON);
		}
	}
	x_reset_screen_saver(self.display);
	x_flush(self.display);
}

<* Music is running: the monitor does not go to sleep (one switched off by hand stays off). *>
fn void ScreenAwake.music_running(&self, double now)
{
	if (!self.display || now < self.next_reset) return;
	self.next_reset = now + AWAKE_EVERY;
	x_reset_screen_saver(self.display);
	x_flush(self.display);
}

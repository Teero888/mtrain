// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 D189: opening a folder in the system's file manager (xdg-open on Linux, open on macOS, explorer on Windows). The
 opener runs in the background; finished ones are collected every frame (reap_openers), and one that failed says
 so in the settings' status line.
*>
module mtrain::app;
import mtrain::i18n, mtrain::store::dirs;
import std::os::process, std::collections::list, std::io, std::os::env;

struct Opener
{
	Process proc;
	String path; // owned
}

List{Opener} openers @private;

fn String opener_command() @private
{
	$switch:
		$case env::DARWIN: return "open";
		$case env::WIN32: return "explorer";
		$default: return "xdg-open";
	$endswitch
}

<* Opens path in the file manager; false (with a status message) when the opener could not be started. *>
fn bool App.open_folder(&self, String path)
{
	if (!openers.allocator) openers.init(mem);
	String[2] cmd = { opener_command(), dirs::display(path) }; // explorer.exe needs "\\"
	Process? p = process::spawn(&cmd, SpawnOptions.INHERIT_ENV | SpawnOptions.INHERIT_STDIO);
	if (catch err = p)
	{
		self.set_status(string::tformat(i18n::tr("settings.open_failed"), path, err), true);
		return false;
	}
	openers.push({ p, path.copy(mem) });
	return true;
}

<* Collects openers that have finished; one that failed (e.g. no xdg-open) says so in the settings' status line. *>
fn void App.reap_openers(&self)
{
	if (!openers.allocator) return;
	for (sz i = 0; i < openers.len();)
	{
		Opener* o = &openers[i];
		bool running = o.proc.is_running() ?? false;
		if (running)
		{
			i++;
			continue;
		}
		// explorer.exe exits with 1 even when it opened the folder, so Windows has no failure status to report.
		$if !env::WIN32:
			if (o.proc.return_status != 0)
			{
				self.set_status(string::tformat(i18n::tr("settings.open_failed_status"), o.path, o.proc.return_status), true);
			}
		$endif
		(void)o.proc.destroy();
		free(o.path);
		openers.remove_at(i);
	}
}

<* At exit: forget the openers still running (the file managers stay open). *>
fn void free_openers()
{
	if (!openers.allocator) return;
	foreach (&o : openers)
	{
		(void)o.proc.destroy();
		free(o.path);
	}
	openers.free();
	openers = {};
}

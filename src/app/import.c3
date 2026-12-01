// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::library, mtrain::score, mtrain::i18n, mtrain::audio, mtrain::store::paths;
import std::io, std::math, std::io::file, std::thread, std::atomic;

<* Importing pieces into the library (the file browser, or files dropped onto the window). *>
fn void App.import_path(&self, String p)
{
	sz before = self.library.entries.len();
	String? hash = self.library.add_file(p);
	if (catch err = hash)
	{
		self.songs.set_status(string::tformat(i18n::tr("library.failed"), p, err), true);
		if (self.audio) self.audio.ui_sound(COMBO_BREAK);
		return;
	}
	defer free(hash);
	bool dup = self.library.entries.len() == before;
	library::Entry* e = self.library.find(hash);
	String status = string::tformat(i18n::tr(dup ? "library.duplicate" : "library.imported"), e ? e.title : p);
	if (self.audio && !dup) self.audio.ui_sound(CONFIRM);
	self.songs_imported(hash, status, false);
}

<* D15: files dropped onto the window (or picked with the system's picker) are imported into the library. *>
fn void App.handle_dropped_files(&self)
{
	if (self.win.dropped.len() == 0) return;
	String[] paths = self.win.take_dropped(tmem);
	bool pieces = false;
	foreach (p : paths)
	{
		defer free(p);
		if (gfx::SYSTEM_PICKER && audio::is_soundfont(p))
		{
			self.install_soundfont(p);
			continue;
		}
		self.import_path(p);
		pieces = true;
		// The picker's copy in the app's cache has served its purpose (the library keeps its own).
		if (gfx::SYSTEM_PICKER) (void)file::delete(p);
	}
	if (pieces) self.screen = SONGS;
}

<*
 Installs a SoundFont into <data>/soundfonts and makes it the one mtrain plays (settings: soundfont), loaded right away.
 D57: mtrain ships none. Android: the system picker's copy is moved there. Windows and Linux (D355, D356): the file
 the player chose is copied there on a thread (piano SoundFonts can be over a gigabyte); poll_soundfont_copy finishes.
*>
fn void App.install_soundfont(&self, String p)
{
	@pool()
	{
		String dir = paths::join(tmem, self.data_dir, "soundfonts");
		(void)paths::ensure_dir(dir);
		String name = soundfont_name(p);
		String target = paths::join(tmem, dir, name);
		if (gfx::SYSTEM_PICKER)
		{
			if (catch paths::rename_replace(p, target, may_copy: true))
			{
				self.set_status(string::tformat(i18n::tr("settings.soundfont_failed"), name), true);
				return;
			}
			self.use_soundfont(target);
			self.screen = SETTINGS;
			return;
		}
		if (self.sf_copy.busy()) return;
		if (p == target)
		{
			self.use_soundfont(target); // already installed
			return;
		}
		if (catch self.sf_copy.start(p, target))
		{
			self.set_status(string::tformat(i18n::tr("settings.soundfont_failed"), name), true);
			return;
		}
		self.set_status(string::tformat(i18n::tr("settings.soundfont_copying"), name));
	};
}

fn String soundfont_name(String p) @private
{
	sz slash = p.rindex_of_char('/') ?? -1;
	return p[(usz)(slash + 1)..];
}

<* Makes the installed SoundFont at target the one mtrain plays. *>
fn void App.use_soundfont(&self, String target)
{
	free(self.settings.soundfont);
	self.settings.soundfont = target.copy(mem);
	if (self.audio) self.audio.synth.reload_async(target);
	(void)self.settings.save(self.config_dir, self.profile_dir);
	self.set_status(string::tformat(i18n::tr("settings.soundfont_installed"), soundfont_name(target)));
}

<* Once a frame: a finished copy becomes the SoundFont mtrain plays, a failed one is reported. *>
fn void App.poll_soundfont_copy(&self)
{
	SoundfontCopy* c = &self.sf_copy;
	if (!c.started || c.busy()) return;
	bool ok = c.finish();
	@pool()
	{
		String target = c.target.tcopy();
		c.free();
		if (ok)
		{
			self.use_soundfont(target);
		}
		else
		{
			self.set_status(string::tformat(i18n::tr("settings.soundfont_failed"), soundfont_name(target)), true);
		}
	};
}

// ---------------------------------------------------------------------------------------------
// Copying a SoundFont on a thread

struct SoundfontCopy
{
	bool started;        // main thread: a copy was started and not yet finished
	Thread thread;
	Atomic{bool} done;
	Atomic{bool} ok;
	Atomic{bool} cancel; // set at exit: the thread stops and removes the partial copy
	String source;       // owned
	String target;       // owned
}

fn bool SoundfontCopy.busy(&self) => self.started && !self.done.load();

fn void? SoundfontCopy.start(&self, String source, String target)
{
	self.source = source.copy(mem);
	self.target = target.copy(mem);
	self.done.store(false);
	self.ok.store(false);
	self.cancel.store(false);
	if (catch err = self.thread.create(&soundfont_copy_thread, self))
	{
		self.free();
		return err~;
	}
	self.started = true;
}

<* Joins the finished thread; returns whether the copy worked. *>
fn bool SoundfontCopy.finish(&self)
{
	(void)self.thread.join();
	self.started = false;
	return self.ok.load();
}

<* At exit: stops a copy still running (the half-copied file is removed). *>
fn void SoundfontCopy.abort(&self)
{
	if (!self.started) return;
	self.cancel.store(true);
	(void)self.finish();
	self.free();
}

fn void SoundfontCopy.free(&self)
{
	free(self.source);
	free(self.target);
	self.source = self.target = "";
}

fn int soundfont_copy_thread(void* arg) @private
{
	SoundfontCopy* c = arg;
	@pool_init(mem, 64 * 1024)
	{
		c.ok.store(@ok(copy_file(c.source, c.target, &c.cancel)));
	};
	c.done.store(true);
	return 0;
}

<* Copies source to "<target>.part", then renames it over target, so a cut-off copy never looks installed. *>
fn void? copy_file(String source, String target, Atomic{bool}* cancel) @private
{
	String part = string::tformat("%s.part", target);
	File input = file::open(source, "rb")!;
	defer (void)input.close();
	File output = file::open(part, "wb")!;
	char[] buf = mem::new_array(char, 1024 * 1024);
	defer free(buf);
	while (true)
	{
		sz? n = input.read(buf);
		if (catch err = n)
		{
			(void)output.close();
			(void)file::delete(part);
			return err~;
		}
		if (n <= 0) break;
		if (cancel.load())
		{
			(void)output.close();
			(void)file::delete(part);
			return io::GENERAL_ERROR~;
		}
		if (catch err = output.write(buf[:(usz)n]))
		{
			(void)output.close();
			(void)file::delete(part);
			return err~;
		}
	}
	if (catch err = output.close())
	{
		(void)file::delete(part);
		return err~;
	}
	if (catch err = paths::rename_replace(part, target))
	{
		(void)file::delete(part);
		return err~;
	}
}

fn String midi_name(int n)
{
	const String[12] NAMES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
	return string::tformat("%s%d", NAMES[math::clamp(n, 0, 127) % 12], n / 12 - 1);
}

<* Notes as blocks over time (x) and pitch (y): right hand pink, left hand blue (checks the hand split, D23). *>
fn void draw_piano_roll(Renderer* r, Ui* u, Score* s, gfx::Rect area, double t0, double seconds)
{
	r.rounded_rect(area, 10, u.theme.well);
	int lo, hi;
	s.pitch_range(&lo, &hi);
	lo -= 2;
	hi += 2;
	float row_h = area.h / (float)(hi - lo + 1);
	r.push_clip(area);
	// Octave lines at every C.
	for (int p = lo; p <= hi; p++)
	{
		if (p % 12 != 0) continue;
		float y = area.bottom() - (float)(p - lo + 1) * row_h;
		r.rect({ area.x, y + row_h, area.w, 1 }, u.theme.border);
		r.text(u.font, midi_name(p), area.x + 4, y, 12, u.theme.text_dim);
	}
	double t1 = t0 + seconds;
	// As played (D151): the file's own timing; continuations of tied notes are part of their first piece.
	foreach (&n : s.notes)
	{
		if (n.is_continuation()) continue;
		double ns = s.tick_to_seconds(n.perf_tick);
		if (s.tick_to_seconds(n.tick) > t1 + 1) break; // notes are sorted by written tick, close to the played one
		if (ns > t1) continue;
		double ne = s.tick_to_seconds(n.perf_tick + math::max(n.perf_duration, (long)s.ppq / 16));
		if (ne < t0) continue;
		float x0 = area.x + (float)((ns - t0) / seconds) * area.w;
		float x1 = area.x + (float)((ne - t0) / seconds) * area.w;
		float y = area.bottom() - (float)(n.midi - lo + 1) * row_h;
		Color c = n.hand == RIGHT ? u.theme.accent : u.theme.accent2;
		r.rounded_rect({ x0, y, math::max(x1 - x0, 2.0f), math::max(row_h - 1, 2.0f) }, math::min(3.0f, row_h / 2), c);
	}
	r.pop_clip();
	r.text(u.font, string::tformat("%.1f s - %.1f s", t0, t1), area.right() - 110, area.y + 6, 13, u.theme.text_dim);
}

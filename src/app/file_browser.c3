// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 In-app file browser for importing pieces (D87-D91): a modal panel with a places sidebar, the folder list
 (folders + MIDI/MusicXML files, type-to-filter, multi-select), a typed path field and a preview of the
 highlighted file that is parsed on a worker thread.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::store::dirs, mtrain::importer, mtrain::score, mtrain::library, mtrain::i18n;
import mtrain::audio, mtrain::store::paths;
import std::io, std::math, std::thread, std::collections::list, std::os::env;

const float BROWSER_ROW_H = 34;
const String BROWSER_FILTER = "##browser-filter";
const String BROWSER_PATH = "##browser-path";
const String BROWSER_LIST = "##browser-list";
const String BROWSER_PLACES = "##browser-places";
const String BROWSER_LIST_NAV = "##browser-list-nav"; // the file list as one keyboard navigation stop
const int RECENT_FOLDERS = 6;

// ---------------------------------------------------------------------------------------------
// Preview worker (D90): parses the highlighted file in the background; only the newest request matters.

struct PreviewLoader
{
	Thread thread;
	bool started;
	Mutex mu;
	ConditionVariable cv;
	// Guarded by mu:
	bool quit;
	String want;      // newest requested path (owned)
	String want_parts; // ... and what its parts do (owned; D365)
	ulong want_gen;   // request number of want
	bool ready;       // a result is waiting
	ulong ready_gen;
	bool ok;
	fault err;
	Score score;      // the parsed result when ready && ok
}

fn void PreviewLoader.start(&self)
{
	if (self.started) return;
	*self = {};
	if (catch self.mu.init()) return;
	if (catch self.cv.init())
	{
		self.mu.destroy();
		return;
	}
	if (catch self.thread.create(&preview_worker, self))
	{
		(void)self.cv.destroy();
		self.mu.destroy();
		return;
	}
	self.started = true;
}

<* Stops the worker (waits for a parse in progress) and drops any result. *>
fn void PreviewLoader.stop(&self)
{
	if (!self.started) return;
	self.mu.lock();
	self.quit = true;
	(void)self.cv.signal();
	self.mu.unlock();
	(void)self.thread.join();
	if (self.ready && self.ok) self.score.free();
	if (self.want.ptr) free(self.want);
	if (self.want_parts.ptr) free(self.want_parts);
	(void)self.cv.destroy();
	self.mu.destroy();
	*self = {};
}

<* Asks for path to be parsed (parts: what its parts do, D365), replacing any request still waiting. Returns the request number. *>
fn ulong PreviewLoader.request(&self, String path, String parts = "")
{
	if (!self.started) return 0;
	self.mu.lock();
	if (self.want.ptr) free(self.want);
	if (self.want_parts.ptr) free(self.want_parts);
	self.want = path.copy(mem);
	self.want_parts = parts.copy(mem);
	ulong gen = ++self.want_gen;
	(void)self.cv.signal();
	self.mu.unlock();
	return gen;
}

<* Takes the result of request gen if it is ready (results of older requests are dropped). *>
fn bool PreviewLoader.take(&self, ulong gen, Score* out, bool* ok, fault* err)
{
	if (!self.started) return false;
	self.mu.lock();
	defer self.mu.unlock();
	if (!self.ready) return false;
	if (self.ready_gen != gen)
	{
		if (self.ok) self.score.free();
		self.score = {};
		self.ready = false;
		return false;
	}
	*ok = self.ok;
	*err = self.err;
	if (self.ok) *out = self.score;
	self.score = {};
	self.ready = false;
	return true;
}

fn int preview_worker(void* arg) @private
{
	int result;
	// Only the main thread gets a temp allocator implicitly; the importer uses one.
	@pool_init(mem, 1024 * 1024)
	{
		result = preview_loop(arg);
	};
	return result;
}

fn int preview_loop(PreviewLoader* pl) @private
{
	ulong done = 0;
	while (true)
	{
		pl.mu.lock();
		while (!pl.quit && pl.want_gen == done) (void)pl.cv.wait(&pl.mu);
		if (pl.quit)
		{
			pl.mu.unlock();
			return 0;
		}
		ulong gen = pl.want_gen;
		String p = pl.want.copy(mem);
		String parts = pl.want_parts.copy(mem);
		pl.mu.unlock();
		Score s;
		fault err;
		bool ok = true;
		@pool()
		{
			if (catch e = importer::import_file(&s, p, parts))
			{
				ok = false;
				err = e;
			}
		};
		free(p);
		free(parts);
		if (!ok) s.free();
		pl.mu.lock();
		if (pl.ready && pl.ok) pl.score.free();
		pl.ready = true;
		pl.ready_gen = gen;
		pl.ok = ok;
		pl.err = err;
		pl.score = ok ? s : {};
		pl.mu.unlock();
		done = gen;
	}
}

// ---------------------------------------------------------------------------------------------
// Browser state and logic (no drawing; unit-tested)

enum BrowserCmd : char
{
	NONE,
	NAVIGATE,       // cmd_arg
	GO_UP,
	ACTIVATE,       // open the folder under the cursor, or import
	IMPORT,         // selected files (or the file under the cursor)
	IMPORT_FOLDER,  // every listed file of the current folder
	SUBMIT_PATH,    // the typed path
	CLOSE,
}

<* What the browser picks: pieces to import, or the SoundFont to play with (D355). *>
enum BrowseFor : char
{
	PIECES,
	SOUNDFONT,
}

struct FileBrowser
{
	bool is_open;
	BrowseFor purpose;
	String dir;             // current folder (owned)
	DirEntries entries;     // folders + supported files of dir
	String list_error;      // why dir could not be listed ("" = fine), owned
	List{int} visible;      // indices into entries that match the filter
	List{bool} selected;    // per entry
	int cursor;             // index into visible (-1 = none)
	int anchor;             // start of a Shift range
	int last_click;         // visible index of the last pressed row (double-click detection)
	int page_rows;          // rows that fit the list view (PageUp/PageDown)
	DString filter;
	DString path_text;
	bool show_hidden;
	Places places;
	Places bookmarks;
	List{String} recent;    // folders pieces were imported from, newest first (owned)
	PreviewLoader loader;
	String preview_path;    // file the preview shows or waits for ("" = none), owned
	ulong preview_gen;
	bool preview_done;
	bool preview_ok;
	fault preview_err;
	Score preview;
	bool reveal_cursor;     // scroll the list so the cursor row is visible
	bool reset_scroll;      // scroll the list back to the top (another folder)
	String message;         // shown in the bottom bar, owned
	bool message_bad;
	BrowserCmd cmd;         // deferred until the frame's drawing is done (it may replace the entries)
	String cmd_arg;         // owned
	ulong return_focus;     // keyboard focus to restore when the browser closes
}

fn void FileBrowser.init(&self)
{
	*self = { .cursor = -1, .anchor = -1, .last_click = -1, .page_rows = 10 };
	self.entries.init(mem);
	self.visible.init(mem);
	self.selected.init(mem);
	self.filter.init(mem);
	self.path_text.init(mem);
	self.places.init(mem);
	self.bookmarks.init(mem);
	self.recent.init(mem);
	self.dir = "".copy(mem);
	self.list_error = "".copy(mem);
	self.preview_path = "".copy(mem);
	self.message = "".copy(mem);
	self.cmd_arg = "".copy(mem);
}

fn void FileBrowser.free(&self)
{
	self.close();
	dirs::free_entries(&self.entries);
	self.visible.free();
	self.selected.free();
	self.filter.free();
	self.path_text.free();
	dirs::free_places(&self.places);
	dirs::free_places(&self.bookmarks);
	foreach (s : self.recent) free(s);
	self.recent.free();
	foreach (s : (String[*]){ self.dir, self.list_error, self.preview_path, self.message, self.cmd_arg }) free(s);
}

fn void set_owned(String* s, String v) @private
{
	free(*s);
	*s = v.copy(mem);
}

fn void FileBrowser.set_message(&self, String m, bool bad)
{
	set_owned(&self.message, m);
	self.message_bad = bad;
}

fn void FileBrowser.command(&self, BrowserCmd c, String arg = "")
{
	self.cmd = c;
	set_owned(&self.cmd_arg, arg);
}

<* Opens the browser in start_dir (home if that fails). recent: folders for the sidebar, newest first. *>
fn void FileBrowser.open(&self, String start_dir, bool show_hidden, String[] recent, BrowseFor purpose = PIECES)
{
	self.is_open = true;
	self.purpose = purpose;
	self.show_hidden = show_hidden;
	self.set_message("", false);
	self.cmd = NONE;
	dirs::free_places(&self.places);
	dirs::free_places(&self.bookmarks);
	self.places = dirs::standard_places();
	self.bookmarks = dirs::gtk_bookmarks();
	foreach (s : self.recent) free(s);
	self.recent.clear();
	foreach (s : recent) self.recent.push(s.copy(mem));
	self.loader.start();
	if (!self.navigate(start_dir))
	{
		@pool()
		{
			if (self.navigate(paths::home())) return;
			foreach (place : self.places) if (self.navigate(place.path)) return; // Windows: a drive
			self.navigate("/");
		};
	}
}

fn void FileBrowser.close(&self)
{
	self.is_open = false;
	self.loader.stop();
	self.clear_preview();
}

fn void FileBrowser.clear_preview(&self)
{
	if (self.preview_done && self.preview_ok) self.preview.free();
	self.preview = {};
	self.preview_done = false;
	self.preview_ok = false;
	set_owned(&self.preview_path, "");
}

fn bool keep_supported(String name) @private => importer::is_supported(name);
fn bool keep_soundfont(String name) @private => audio::is_soundfont(name);

<* Whether the browser lists (and accepts) the file name. *>
fn bool FileBrowser.accepts(&self, String name) => self.purpose == SOUNDFONT ? keep_soundfont(name) : keep_supported(name);

<*
 Shows folder dir. Returns false (and changes nothing) if it is not a folder. A folder that exists but
 cannot be read is shown empty with an error.
*>
fn bool FileBrowser.navigate(&self, String dir)
{
	String norm = dirs::normalize(mem, dir);
	if (!file::is_dir(norm))
	{
		free(norm);
		return false;
	}
	free(self.dir);
	self.dir = norm;
	self.relist();
	self.filter.clear();
	self.apply_filter();
	self.path_text.clear();
	self.path_text.append(dirs::display(self.dir));
	self.reset_scroll = true;
	self.last_click = -1;
	self.set_message("", false);
	return true;
}

<* Re-reads the current folder (e.g. after toggling hidden files). *>
fn void FileBrowser.relist(&self)
{
	dirs::free_entries(&self.entries);
	set_owned(&self.list_error, "");
	DirEntries? l = dirs::list(self.dir, self.show_hidden, self.purpose == SOUNDFONT ? &keep_soundfont : &keep_supported);
	if (catch err = l)
	{
		self.entries.init(mem);
		@pool()
		{
			set_owned(&self.list_error, string::tformat(i18n::tr("browser.cannot_open"), err));
		};
		return;
	}
	self.entries = l;
}

<* Parent folder; the cursor lands on the folder we came from. *>
fn void FileBrowser.go_up(&self)
{
	if (dirs::is_root(self.dir)) return;
	@pool()
	{
		String came_from = dirs::base_name(self.dir).tcopy();
		if (!self.navigate(dirs::parent(self.dir).tcopy())) return;
		self.cursor_to_name(came_from);
	};
}

fn void FileBrowser.cursor_to_name(&self, String name)
{
	foreach (vi, idx : self.visible)
	{
		if (self.entries[idx].name != name) continue;
		self.select_only((int)vi);
		self.reveal_cursor = true;
		return;
	}
}

fn void FileBrowser.set_hidden(&self, bool show)
{
	if (show == self.show_hidden) return;
	self.show_hidden = show;
	@pool()
	{
		DirEntry* e = self.cursor_entry();
		String keep = e ? e.name.tcopy() : "";
		self.relist();
		self.apply_filter();
		if (keep.len) self.cursor_to_name(keep);
	};
}

<* Recomputes the visible rows from the filter; the selection is cleared and the cursor goes to the first match. *>
fn void FileBrowser.apply_filter(&self)
{
	self.visible.clear();
	self.selected.clear();
	String f = self.filter.str_view().trim();
	foreach (i, e : self.entries)
	{
		self.selected.push(false);
		if (ui::contains_nocase(e.name, f)) self.visible.push((int)i);
	}
	self.cursor = self.visible.len() > 0 ? 0 : -1;
	self.anchor = self.cursor;
	self.last_click = -1;
	self.reveal_cursor = true;
}

fn DirEntry* FileBrowser.cursor_entry(&self)
{
	if (self.cursor < 0 || self.cursor >= self.visible.len()) return null;
	return &self.entries[self.visible[self.cursor]];
}

fn void FileBrowser.clear_selection(&self)
{
	foreach (&s : self.selected) *s = false;
}

fn void FileBrowser.select_only(&self, int vi)
{
	self.clear_selection();
	self.selected[self.visible[vi]] = true;
	self.cursor = self.anchor = vi;
}

fn void FileBrowser.select_range(&self, int from, int to)
{
	self.clear_selection();
	for (int i = math::min(from, to); i <= math::max(from, to); i++) self.selected[self.visible[i]] = true;
}

<* D89: a click selects one row, Ctrl+click toggles one, Shift+click selects the range from the anchor. *>
fn void FileBrowser.click(&self, int vi, int mods)
{
	if (vi < 0 || vi >= self.visible.len()) return;
	if (mods & gfx::MOD_CONTROL)
	{
		int idx = self.visible[vi];
		self.selected[idx] = !self.selected[idx];
		self.cursor = self.anchor = vi;
	}
	else if ((mods & gfx::MOD_SHIFT) && self.anchor >= 0 && self.anchor < self.visible.len())
	{
		self.select_range(self.anchor, vi);
		self.cursor = vi;
	}
	else
	{
		self.select_only(vi);
	}
}

<* D91: Up/Down (and PageUp/PageDown) move the cursor and select it; with Shift the range from the anchor. *>
fn void FileBrowser.move_cursor(&self, int delta, bool shift)
{
	int n = (int)self.visible.len();
	if (n == 0) return;
	int to = self.cursor < 0 ? 0 : math::clamp(self.cursor + delta, 0, n - 1);
	if (shift && self.anchor >= 0 && self.anchor < n)
	{
		self.select_range(self.anchor, to);
		self.cursor = to;
	}
	else
	{
		self.select_only(to);
	}
	self.reveal_cursor = true;
}

<* Full paths of the selected files, or the file under the cursor if none is selected. *>
fn List{String} FileBrowser.targets(&self, Allocator allocator)
{
	List{String} out;
	out.init(allocator);
	foreach (i, e : self.entries)
	{
		if (self.selected[i] && !e.is_dir) out.push(dirs::join(allocator, self.dir, e.name));
	}
	if (out.len() == 0)
	{
		DirEntry* e = self.cursor_entry();
		if (e && !e.is_dir) out.push(dirs::join(allocator, self.dir, e.name));
	}
	return out;
}

<* Every listed file of the current folder (non-recursive, the filter text is ignored). *>
fn List{String} FileBrowser.folder_files(&self, Allocator allocator)
{
	List{String} out;
	out.init(allocator);
	foreach (e : self.entries)
	{
		if (!e.is_dir) out.push(dirs::join(allocator, self.dir, e.name));
	}
	return out;
}

<* Number of files Import would take (selected files, else the file under the cursor). *>
fn int FileBrowser.target_count(&self)
{
	int n = self.selected_count();
	if (n > 0) return n;
	DirEntry* e = self.cursor_entry();
	return e && !e.is_dir ? 1 : 0;
}

fn int FileBrowser.file_count(&self)
{
	int n = 0;
	foreach (e : self.entries)
	{
		if (!e.is_dir) n++;
	}
	return n;
}

fn int FileBrowser.selected_count(&self)
{
	int n = 0;
	foreach (i, e : self.entries)
	{
		if (self.selected[i] && !e.is_dir) n++;
	}
	return n;
}

<* Starts parsing the file under the cursor if it changed, and picks up a finished result. *>
fn void FileBrowser.update_preview(&self)
{
	if (self.purpose == SOUNDFONT) return; // no preview to parse
	DirEntry* e = self.cursor_entry();
	@pool()
	{
		String want = e && !e.is_dir ? dirs::join(tmem, self.dir, e.name) : "";
		if (want != self.preview_path)
		{
			self.clear_preview();
			set_owned(&self.preview_path, want);
			if (want.len)
			{
				if (self.loader.started)
				{
					self.preview_gen = self.loader.request(want);
				}
				else
				{
					// No worker thread: parse right here.
					if (catch err = importer::import_file(&self.preview, want))
					{
						self.preview.free();
						self.preview = {};
						self.preview_err = err;
					}
					else
					{
						self.preview_ok = true;
					}
					self.preview_done = true;
				}
			}
		}
	};
	if (self.preview_path.len && !self.preview_done)
	{
		if (self.loader.take(self.preview_gen, &self.preview, &self.preview_ok, &self.preview_err)) self.preview_done = true;
	}
}

// ---------------------------------------------------------------------------------------------
// App side: opening, importing, drawing

<* Distinct folders pieces were imported from, newest import first (D87 "recent folders"). *>
fn List{String} App.recent_import_folders(&self, Allocator allocator)
{
	List{String} out;
	out.init(allocator);
	foreach (&e : self.library.entries)
	{
		if (e.original_path.len == 0) continue;
		String d = dirs::parent(e.original_path);
		bool seen = false;
		foreach (s : out) if (s == d) seen = true;
		if (seen || !file::is_dir(d)) continue;
		out.push(d.copy(allocator));
		if (out.len() >= RECENT_FOLDERS) break;
	}
	return out;
}

fn void App.open_file_browser(&self)
{
	// Android: the system's picker instead (scoped storage); the files arrive as dropped files.
	if (gfx::SYSTEM_PICKER)
	{
		gfx::pick_files();
		return;
	}
	@pool()
	{
		String start = self.settings.last_folder;
		if (start.len == 0) start = paths::home();
		self.browser.open(start, self.settings.show_hidden, self.recent_import_folders(tmem).array_view());
	};
	self.browser.return_focus = self.ui.nav_focus;
	self.ui.focus = self.ui.id(BROWSER_FILTER);
	self.ui.nav_focus = self.ui.id(BROWSER_LIST_NAV);
}

<* D355: the SoundFont chooser (Windows, Linux); Android uses the system's picker. *>
fn void App.open_soundfont_browser(&self)
{
	if (gfx::SYSTEM_PICKER)
	{
		gfx::pick_files();
		return;
	}
	@pool()
	{
		String start = self.settings.last_folder;
		if (start.len == 0) start = paths::home();
		self.browser.open(start, self.settings.show_hidden, {}, SOUNDFONT);
	};
	self.browser.return_focus = self.ui.nav_focus;
	self.ui.focus = self.ui.id(BROWSER_FILTER);
	self.ui.nav_focus = self.ui.id(BROWSER_LIST_NAV);
}

fn void App.close_file_browser(&self)
{
	self.sync_browser_settings();
	self.browser.close();
	self.ui.search_end();
	self.ui.focus = 0;
	self.ui.nav_focus = self.browser.return_focus;
}

fn void App.sync_browser_settings(&self)
{
	if (self.browser.dir.len && self.settings.last_folder != self.browser.dir)
	{
		free(self.settings.last_folder);
		self.settings.last_folder = self.browser.dir.copy(mem);
	}
	self.settings.show_hidden = self.browser.show_hidden;
}

<* Imports several files (D89) and reports the outcome in song select. *>
fn void App.import_paths(&self, String[] paths)
{
	if (paths.len == 0) return;
	self.screen = SONGS; // imported pieces show in song select
	if (paths.len == 1)
	{
		self.import_path(paths[0]);
		return;
	}
	int added;
	int dup;
	int failed;
	String first_fail;
	fault first_err;
	String last_hash;
	foreach (p : paths)
	{
		sz before = self.library.entries.len();
		String? hash = self.library.add_file(p);
		if (catch err = hash)
		{
			if (failed == 0)
			{
				first_fail = dirs::base_name(p);
				first_err = err;
			}
			failed++;
			continue;
		}
		if (self.library.entries.len() == before) { dup++; } else { added++; }
		if (last_hash.ptr) free(last_hash);
		last_hash = hash;
	}
	String msg = string::tformat(i18n::tr("library.imported_many"), added, dup, failed);
	if (failed > 0) msg = string::tformat("%s %s", msg, string::tformat(i18n::tr("library.first_failure"), first_fail, first_err));
	if (self.audio) self.audio.ui_sound(added > 0 ? CONFIRM : (failed > 0 ? COMBO_BREAK : CLICK));
	if (last_hash.ptr)
	{
		self.songs_imported(last_hash, msg, failed > 0);
		free(last_hash);
	}
	else
	{
		self.songs.set_status(msg, failed > 0);
	}
}

<* The typed path (D87): a folder opens, a supported file is imported, anything else is reported. *>
fn void App.browser_submit_path(&self, String typed)
{
	FileBrowser* b = &self.browser;
	@pool()
	{
		String p = dirs::normalize(tmem, typed);
		if (file::is_dir(p))
		{
			b.navigate(p);
			return;
		}
		if (!file::is_file(p))
		{
			b.set_message(string::tformat(i18n::tr("browser.not_found"), dirs::display(p)), true);
			return;
		}
		if (!b.accepts(p))
		{
			String key = b.purpose == SOUNDFONT ? "browser.not_soundfont" : "browser.not_supported";
			b.set_message(string::tformat(i18n::tr(key), dirs::base_name(p)), true);
			return;
		}
		String[1] one = { p };
		BrowseFor purpose = b.purpose;
		self.close_file_browser();
		if (purpose == SOUNDFONT)
		{
			self.install_soundfont(p);
			return;
		}
		self.import_paths(&one);
	};
}

fn void App.browser_import(&self, bool whole_folder)
{
	FileBrowser* b = &self.browser;
	List{String} paths = whole_folder ? b.folder_files(tmem) : b.targets(tmem);
	if (paths.len() == 0) return;
	BrowseFor purpose = b.purpose;
	self.close_file_browser();
	if (purpose == SOUNDFONT)
	{
		self.install_soundfont(paths[0]); // one SoundFont: the selected one, or the one under the cursor
		return;
	}
	self.import_paths(paths.array_view());
}

fn void App.run_browser_command(&self)
{
	FileBrowser* b = &self.browser;
	BrowserCmd c = b.cmd;
	b.cmd = NONE;
	@pool()
	{
		String arg = b.cmd_arg.tcopy();
		switch (c)
		{
			case NONE: break;
			case NAVIGATE:
				if (!b.navigate(arg)) b.set_message(string::tformat(i18n::tr("browser.not_found"), dirs::display(arg)), true);
			case GO_UP: b.go_up();
			case ACTIVATE:
				DirEntry* e = b.cursor_entry();
				if (e && e.is_dir)
				{
					b.navigate(dirs::join(tmem, b.dir, e.name));
				}
				else
				{
					self.browser_import(false);
				}
			case IMPORT: self.browser_import(false);
			case IMPORT_FOLDER: self.browser_import(true);
			case SUBMIT_PATH: self.browser_submit_path(arg);
			case CLOSE: self.close_file_browser();
		}
	};
	if (b.is_open) self.sync_browser_settings();
}

<* D88: the modal panel, drawn over the (input-suspended) current screen. *>
fn void App.draw_file_browser(&self)
{
	FileBrowser* b = &self.browser;
	Ui* u = &self.ui;
	ulong filter_id = u.id(BROWSER_FILTER);
	ulong path_id = u.id(BROWSER_PATH);
	if (u.focus == 0) u.focus = filter_id; // D91: typing always filters unless the path field is being edited

	// D91/D102 keys. Letters always go to the filter (bindings are off while the browser is open), so the
	// browser maps its own fixed keys to navigation: arrows and Ctrl+N/P, Tab, Enter; Ctrl+S/R search files.
	if (u.key_pressed(gfx::KEY_ESCAPE))
	{
		self.close_file_browser();
		return;
	}
	ulong list_id = u.id(BROWSER_LIST_NAV);
	if (u.key_pressed(gfx::KEY_H, gfx::MOD_CONTROL)) b.set_hidden(!b.show_hidden);
	if (u.key_pressed(gfx::KEY_L, gfx::MOD_CONTROL)) u.focus_text(BROWSER_PATH, true);
	if (u.focus != path_id && u.pending_focus != path_id)
	{
		bool on_list = u.nav_focus == list_id;
		foreach (k : u.in.keys[:u.in.key_count])
		{
			bool shift = k.mods == gfx::MOD_SHIFT;
			bool ctrl = k.mods == gfx::MOD_CONTROL;
			switch (k.key)
			{
				case gfx::KEY_UP:
					if (shift && on_list) { b.move_cursor(-1, true); } else if (k.mods == 0 || shift) { u.nav(UP); }
				case gfx::KEY_DOWN:
					if (shift && on_list) { b.move_cursor(1, true); } else if (k.mods == 0 || shift) { u.nav(DOWN); }
				case gfx::KEY_P: if (ctrl) u.nav(UP);
				case gfx::KEY_N: if (ctrl) u.nav(DOWN);
				case gfx::KEY_PAGE_UP: if (on_list && (k.mods == 0 || shift)) b.move_cursor(-math::max(1, b.page_rows - 1), shift);
				case gfx::KEY_PAGE_DOWN: if (on_list && (k.mods == 0 || shift)) b.move_cursor(math::max(1, b.page_rows - 1), shift);
				case gfx::KEY_TAB: if (k.mods == 0) { u.nav(NEXT); } else if (shift) { u.nav(PREV); }
				case gfx::KEY_ENTER:
				case gfx::KEY_KP_ENTER: if (k.mods == 0) u.nav_confirm();
				case gfx::KEY_S:
				case gfx::KEY_R:
					if (!ctrl) break;
					u.search_again(k.key == gfx::KEY_S);
					u.nav_focus = list_id;
				default: break;
			}
		}
	}
	// D104 isearch over the files: nothing is hidden, the cursor jumps to the next/previous name containing the text.
	if (u.search_active)
	{
		u.claim_search();
		u.nav_focus = list_id;
		if (u.search_changed || u.search_step != 0)
		{
			int n = (int)b.visible.len();
			int found = -1;
			for (int k = 0; k < n && found < 0; k++)
			{
				int vi = u.search_candidate(n, b.cursor, k);
				if (ui::contains_nocase(b.entries[b.visible[vi]].name, u.search_text.str_view())) found = vi;
			}
			u.search_failed = found < 0;
			if (found >= 0)
			{
				b.select_only(found);
				b.reveal_cursor = true;
			}
		}
	}
	// Backspace in the empty filter goes up a folder (checked before the field consumes the key).
	if (u.focus == filter_id && b.filter.len() == 0 && u.key_pressed(gfx::KEY_BACKSPACE)) b.command(GO_UP);
	String shown_dir = dirs::display(b.dir);
	if (u.focus != path_id && u.pending_focus != path_id && b.path_text.str_view() != shown_dir)
	{
		b.path_text.clear();
		b.path_text.append(shown_dir);
	}
	b.update_preview();

	self.r.rect({ 0, 0, self.r.view_w, self.r.view_h }, self.ui.theme.overlay.fade(1.25f));
	float pw = math::min(self.r.view_w - 48, 1360.0f);
	float ph = math::min(self.r.view_h - 48, 860.0f);
	gfx::Rect panel = { (self.r.view_w - pw) / 2, (self.r.view_h - ph) / 2, pw, ph };
	self.r.rounded_rect(panel, u.theme.radius + 4, u.theme.panel.with_alpha(1)); // opaque: the screen below must not show through
	bool sf = b.purpose == SOUNDFONT;
	u.begin_panel(panel, i18n::tr(sf ? "browser.soundfont_title" : "browser.title"));

	// Up button + path field
	u.begin_row(u.theme.widget_h);
	if (u.button(string::tformat("%s##browser-up", i18n::tr("browser.up")), 0, false, dirs::is_root(b.dir))) b.command(GO_UP);
	bool path_submitted;
	u.text_input(BROWSER_PATH, &b.path_text, "", &path_submitted);
	if (path_submitted) b.command(SUBMIT_PATH, b.path_text.str_view());
	u.end_row();

	// Sidebar | list | preview
	Layout* l = u.layout();
	float body_h = l.area.bottom() - l.y - u.theme.widget_h - u.theme.spacing;
	gfx::Rect body = u.next_rect(0, math::max(body_h, 100.0f));
	float side_w = math::clamp(body.w * 0.17f, 150.0f, 230.0f);
	float prev_w = math::clamp(body.w * 0.28f, 240.0f, 400.0f);
	float gap = 16;
	gfx::Rect side = { body.x, body.y, side_w, body.h };
	gfx::Rect mid = { side.right() + gap, body.y, body.w - side_w - prev_w - 2 * gap, body.h };
	gfx::Rect prev = { mid.right() + gap, body.y, prev_w, body.h };
	self.browser_sidebar(side);
	self.browser_list(mid, filter_id);
	self.browser_preview(prev);

	// Bottom bar: hidden files, status, buttons on the right
	u.begin_row(u.theme.widget_h);
	bool hidden = b.show_hidden;
	if (u.toggle(i18n::tr("browser.hidden"), &hidden, 280)) b.set_hidden(hidden);
	int n_sel = b.selected_count();
	int n_targets = b.target_count();
	int n_folder = b.file_count();
	if (sf) n_sel = n_targets = math::min(n_targets, 1); // one SoundFont at a time
	String import_label = sf ? i18n::tr("browser.use_soundfont")
	                    : n_targets > 1 ? string::tformat(i18n::tr("browser.import_n"), n_targets) : i18n::tr("browser.import");
	import_label = string::tformat("%s###browser-import", import_label); // the id survives the count changing
	String folder_label = string::tformat("%s##browser-import-folder", i18n::tr("browser.import_folder"));
	String cancel_label = string::tformat("%s##browser-cancel", i18n::tr("browser.cancel"));
	float buttons_w = (sf ? 0 : u.button_width(folder_label) + u.theme.spacing) + u.button_width(cancel_label)
	                  + u.button_width(import_label) + 2 * u.theme.spacing;
	Layout* row = u.layout();
	gfx::Rect status = u.next_rect(math::max(1.0f, row.area.right() - row.x - buttons_w), u.theme.widget_h);
	String status_text = b.message.len ? b.message
	                   : sf ? (n_folder == 1 ? i18n::tr("browser.soundfonts_here_one") : string::tformat(i18n::tr("browser.soundfonts_here"), n_folder))
	                   : n_sel == 1 ? i18n::tr("browser.selected_one")
	                   : n_sel > 1 ? string::tformat(i18n::tr("browser.selected"), n_sel)
	                   : n_folder == 1 ? i18n::tr("browser.files_here_one")
	                   : string::tformat(i18n::tr("browser.files_here"), n_folder);
	self.r.push_clip(status);
	u.text_in(u.font, status_text, status, 15, b.message_bad ? u.theme.bad : u.theme.text_dim);
	self.r.pop_clip();
	if (!sf && u.button(folder_label, 0, false, n_folder == 0)) b.command(IMPORT_FOLDER);
	if (u.button(cancel_label)) b.command(CLOSE);
	if (u.button(import_label, 0, true, n_targets == 0)) b.command(IMPORT);
	u.end_row();
	u.end_panel();

	// A click anywhere that no text field took gives the filter the keyboard back (D91).
	if (u.in.pressed && u.focus_candidate == 0)
	{
		u.focus_candidate = filter_id;
		u.focus = filter_id;
	}
	self.run_browser_command();
}

fn void App.browser_sidebar(&self, gfx::Rect area)
{
	FileBrowser* b = &self.browser;
	Ui* u = &self.ui;
	self.r.rounded_rect(area, 12, self.ui.theme.overlay.fade(0.5f));
	gfx::Rect inner = area.shrink(8);
	u.begin_scroll(BROWSER_PLACES, inner);
	self.browser_places(i18n::tr("browser.places"), &b.places, "place");
	self.browser_places(i18n::tr("browser.bookmarks"), &b.bookmarks, "bookmark");
	if (b.recent.len())
	{
		u.label(i18n::tr("browser.recent"), u.theme.text_dim, 13);
		foreach (d : b.recent)
		{
			if (u.selectable(string::tformat("%s##recent-%s", dirs::base_name(d), d), b.dir == d, 32)) b.command(NAVIGATE, d);
		}
	}
	u.end_scroll(inner);
}

fn void App.browser_places(&self, String heading, Places* places, String kind)
{
	FileBrowser* b = &self.browser;
	Ui* u = &self.ui;
	if (places.len() == 0) return;
	u.label(heading, u.theme.text_dim, 13);
	foreach (p : *places)
	{
		String label = p.translate ? i18n::tr(p.label) : p.label;
		if (u.selectable(string::tformat("%s##%s-%s", label, kind, p.path), b.dir == p.path, 32)) b.command(NAVIGATE, p.path);
	}
	u.space(6);
}

fn void App.browser_list(&self, gfx::Rect area, ulong filter_id)
{
	FileBrowser* b = &self.browser;
	Ui* u = &self.ui;
	u.push_layout(area);
	// Always being edited and skipped by navigation; Enter is the browser's confirm (D102).
	if (u.text_input(BROWSER_FILTER, &b.filter, i18n::tr("browser.filter"), keep_focus: true, nav: false)) b.apply_filter();
	gfx::Rect frame = u.next_rect(0, math::max(60.0f, area.bottom() - u.layout().y));
	u.pop_layout();
	self.r.rounded_rect(frame, 12, self.ui.theme.overlay.fade(0.5f));
	// The list is one navigation stop: up/down move the cursor, confirm opens or imports.
	ulong list_id = u.id(BROWSER_LIST_NAV);
	u.nav_item(list_id, frame);
	if (u.nav_take(list_id, UP)) b.move_cursor(-1, false);
	if (u.nav_take(list_id, DOWN)) b.move_cursor(1, false);
	if (u.nav_activated(list_id) && b.cmd == NONE) b.command(ACTIVATE);
	u.nav_ring(list_id, frame, 12);
	gfx::Rect inner = frame.shrink(6);
	float pitch = BROWSER_ROW_H + u.theme.spacing;
	b.page_rows = math::max(1, (int)(inner.h / pitch));
	if (b.reset_scroll)
	{
		u.scroll_set(BROWSER_LIST, 0);
		b.reset_scroll = false;
	}
	if (b.reveal_cursor && b.cursor >= 0)
	{
		float top = ui::SCROLL_PAD + b.cursor * pitch;
		u.scroll_reveal(BROWSER_LIST, top, top + BROWSER_ROW_H);
	}
	b.reveal_cursor = false;
	u.begin_scroll(BROWSER_LIST, inner);
	if (b.list_error.len)
	{
		u.label(b.list_error, u.theme.bad, 15);
	}
	else if (b.visible.len() == 0)
	{
		String f = b.filter.str_view().trim();
		String empty = b.purpose == SOUNDFONT ? i18n::tr("browser.empty_soundfont") : i18n::tr("browser.empty");
		u.label(f.len ? string::tformat(i18n::tr("browser.no_match"), f) : empty, u.theme.text_dim, 15);
	}
	gfx::Rect clip = self.r.current_clip();
	foreach (vi, idx : b.visible)
	{
		gfx::Rect row = u.next_rect(0, BROWSER_ROW_H);
		if (row.bottom() < clip.y || row.y > clip.bottom()) continue; // only rows in view are drawn
		self.browser_row(row, (int)vi, &b.entries[idx], b.selected[idx]);
	}
	u.end_scroll(inner);
}

fn void App.browser_row(&self, gfx::Rect row, int vi, DirEntry* e, bool selected)
{
	FileBrowser* b = &self.browser;
	Ui* u = &self.ui;
	bool over = u.mouse_over(row);
	ulong id = u.id(e.name) ^ 0x9E3779B97F4A7C15;
	float hover = u.animate(id, over ? 1 : 0);
	Color bg = u.theme.panel_hover.with_alpha(0.9f * hover);
	if (selected) bg = u.theme.accent.with_alpha(0.32f).mix(u.theme.accent.with_alpha(0.45f), hover);
	self.r.rounded_rect(row, 8, bg);
	if (b.cursor == vi) self.r.rounded_rect(row, 8, u.theme.accent.with_alpha(0.85f), 1.5f);
	float cy = row.y + row.h / 2;
	if (e.is_dir)
	{
		Color c = u.theme.accent2;
		self.r.rounded_rect({ row.x + 12, cy - 8, 9, 5 }, 1.5f, c);
		self.r.rounded_rect({ row.x + 12, cy - 5.5f, 20, 13 }, 2.5f, c);
	}
	else
	{
		// An eighth note from shapes (a music font's stem is under a pixel wide at this size).
		Color c = u.theme.accent;
		self.r.circle(row.x + 18, cy + 5, 5, c);
		self.r.rect({ row.x + 21.5f, cy - 10, 2, 15 }, c);
		self.r.line(row.x + 22.5f, cy - 9.5f, row.x + 29, cy - 3, 2.5f, c);
	}
	bool wide = row.w > 520;
	float meta_w = wide ? 250 : 0;
	gfx::Rect name_r = { row.x + 44, row.y, row.w - 44 - meta_w - 12, row.h };
	self.r.push_clip(name_r);
	u.text_in(u.font, e.name, name_r, 17, e.hidden ? u.theme.text_dim : u.theme.text);
	self.r.pop_clip();
	if (wide)
	{
		if (!e.is_dir)
		{
			u.text_in(u.font, dirs::format_size(tmem, e.size), { row.right() - meta_w, row.y, 80, row.h }, 14, u.theme.text_dim, 1);
		}
		u.text_in(u.font, dirs::format_time(tmem, e.mtime), { row.right() - 150, row.y, 140, row.h }, 14, u.theme.text_dim, 1);
	}
	if (over && u.in.pressed)
	{
		bool dbl = u.in.clicks == 2 && b.last_click == vi;
		b.click(vi, u.in.press_mods);
		b.last_click = vi;
		u.play(CLICK);
		if (dbl && u.in.press_mods == 0) b.command(ACTIVATE);
	}
}

fn void App.browser_preview(&self, gfx::Rect area)
{
	FileBrowser* b = &self.browser;
	Ui* u = &self.ui;
	self.r.rounded_rect(area, 12, self.ui.theme.overlay.fade(0.5f));
	gfx::Rect inner = area.shrink(14);
	self.r.push_clip(area);
	u.push_layout(inner);
	DirEntry* e = b.cursor_entry();
	if (!e)
	{
		u.label(i18n::tr("browser.keys_title"), u.theme.text, 17);
		foreach (key : (String[*]){ "browser.key_move", "browser.key_extend", "browser.key_enter", "browser.key_up",
		                            "browser.key_search", "browser.key_tab", "browser.key_hidden", "browser.key_path", "browser.key_close" })
		{
			u.label(i18n::tr(key), u.theme.text_dim, 14);
		}
	}
	else if (e.is_dir)
	{
		u.label(e.name, u.theme.text, 20);
		u.label(i18n::tr("browser.folder_hint"), u.theme.text_dim, 14);
	}
	else
	{
		u.label(e.name, u.theme.text, 18);
		u.label(string::tformat("%s  ·  %s", dirs::format_size(tmem, e.size), dirs::format_time(tmem, e.mtime)), u.theme.text_dim, 14);
		u.space(6);
		if (b.purpose == SOUNDFONT)
		{
			u.label(i18n::tr("browser.soundfont_hint"), u.theme.text_dim, 14); // D356: it is copied
		}
		else if (!b.preview_done)
		{
			u.label(i18n::tr("browser.reading"), u.theme.text_dim, 15);
		}
		else if (!b.preview_ok)
		{
			u.label(string::tformat(i18n::tr("browser.read_failed"), b.preview_err), u.theme.bad, 15);
		}
		else
		{
			Score* s = &b.preview;
			if (s.title.len) u.label(s.title, u.theme.text, 20);
			if (s.composer.len) u.label(s.composer, u.theme.text_dim, 16);
			double dur = s.duration_seconds();
			u.label(string::tformat(i18n::tr("browser.notes"), s.source.name, s.played_count(), s.count_hand(RIGHT), s.count_hand(LEFT)),
			        u.theme.text_dim, 14);
			u.label(string::tformat(i18n::tr("browser.length"), s.measures.len(), (int)dur / 60, (int)dur % 60), u.theme.text_dim, 14);
			u.space(4);
			float seconds = (float)math::min(20.0, math::max(dur, 1.0));
			u.label(string::tformat(i18n::tr("browser.first_seconds"), (int)math::ceil(seconds)), u.theme.text_dim, 13);
			float roll_h = math::clamp(inner.bottom() - u.layout().y, 60.0f, 320.0f);
			gfx::Rect roll = u.next_rect(0, roll_h);
			if (s.notes.len()) draw_piano_roll(&self.r, u, s, roll, 0, seconds);
		}
	}
	u.pop_layout();
	self.r.pop_clip();
}

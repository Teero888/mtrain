// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 The piece library (D15, osu!-style import): importing copies a file into
   ~/.local/share/mtrain/songs/<sha256 of the content>/<original file name>
 next to a piece.ini with metadata. The hash keys all per-piece data (history, segments, overrides), so a
 piece imported twice is recognised. Only files that import successfully are added.

 piece.ini also keeps whether its title and composer were edited (D287); `meta` is the version of the metadata
 reading it was imported with: older pieces are read again once (D288), unless edited. Whether a piece is a
 favourite (D290) and when it was played last are the profile's (D311: profiles/<id>/pieces/<hash>.ini).
*>
module mtrain::library;
import mtrain::score, mtrain::importer, mtrain::store, mtrain::store::paths;
import std::io, std::io::path, std::collections::list, std::hash::sha256, std::time, std::sort;

struct Entry
{
	String hash;
	String dir;        // songs/<hash>
	String file;       // full path of the copied source file
	String title;
	String composer;
	String format;
	String original_name;
	String original_path; // where it was imported from
	long imported;     // Unix time
	long last_played;  // Unix time it was last opened to play (0 = never, D175)
	int notes;
	int right_notes;
	int left_notes;
	int measures;
	int range_lo;
	int range_hi;
	double duration_s;
	bool favorite;     // D290
	bool edited;       // D287: title and composer set by hand (never read again from the file)
}

<* D288: the version of the title and composer reading; pieces imported with an older one are read again. *>
const int META_VERSION = 2;

fn void Entry.free(&self)
{
	foreach (s : (String[*]){ self.hash, self.dir, self.file, self.title, self.composer, self.format, self.original_name, self.original_path })
	{
		if (s.ptr) free(s);
	}
}

struct Library
{
	String data_dir;
	String songs_dir;
	String profile_dir; // D311: the profile whose favourites and last played the entries show
	List{Entry} entries;
}

fn void? Library.init(&self, String data_dir)
{
	*self = {};
	self.data_dir = data_dir.copy(mem);
	self.profile_dir = "".copy(mem);
	self.songs_dir = paths::join(mem, data_dir, "songs");
	paths::ensure_dir(self.songs_dir)!;
	self.entries.init(mem);
	self.scan();
}

fn void Library.free(&self)
{
	foreach (&e : self.entries) e.free();
	self.entries.free();
	free(self.songs_dir);
	free(self.data_dir);
	free(self.profile_dir);
}

<* D311: the entries show this profile's favourites and last played. *>
fn void Library.set_profile(&self, String profile_dir)
{
	free(self.profile_dir);
	self.profile_dir = profile_dir.copy(mem);
	foreach (&e : self.entries) self.read_personal(e);
}

fn void Library.read_personal(&self, Entry* e)
{
	e.favorite = false;
	e.last_played = 0;
	if (!self.profile_dir.len) return;
	IniDoc doc = store::load_piece_doc(self.profile_dir, e.hash);
	defer doc.free();
	e.favorite = doc.get_bool("piece", "favorite") ?? false;
	e.last_played = doc.get_int("piece", "last_played") ?? 0;
}

<* Writes one [piece] key of the profile's file for the piece. *>
fn void Library.save_personal(&self, Entry* e, String key, String value)
{
	if (!self.profile_dir.len) return;
	IniDoc doc = store::load_piece_doc(self.profile_dir, e.hash);
	defer doc.free();
	doc.set("piece", key, value);
	if (catch err = store::save_piece_doc(self.profile_dir, e.hash, &doc)) io::eprintfn("saving %s's data failed: %s", e.hash, err);
}

fn String hex(char[] bytes, Allocator allocator) @private
{
	const String DIGITS = "0123456789abcdef";
	char[] out = alloc::alloc_array(allocator, char, bytes.len * 2);
	foreach (i, b : bytes)
	{
		out[i * 2] = DIGITS[b >> 4];
		out[i * 2 + 1] = DIGITS[b & 15];
	}
	return (String)out;
}

fn String base_name(String p) @private
{
	if (try slash = p.rindex_of_char('/')) return p[slash + 1..];
	return p;
}

fn int compare_entries(Entry* a, Entry* b) @private
{
	// Newest imports first.
	if (a.imported != b.imported) return a.imported > b.imported ? -1 : 1;
	return a.title.compare_to(b.title);
}

<* Re-reads every songs/<hash>/piece.ini. *>
fn void Library.scan(&self)
{
	foreach (&e : self.entries) e.free();
	self.entries.clear();
	@pool()
	{
		PathList? dirs = path::ls(tmem, path::tnew(self.songs_dir)!!, no_dirs: false);
		if (catch dirs) return;
		foreach (p : dirs)
		{
			String name = (String)p;
			String dir = paths::join(tmem, self.songs_dir, name);
			if (!file::is_dir(dir)) continue;
			IniDoc doc;
			if (catch doc.load(paths::join(tmem, dir, "piece.ini"))) continue;
			defer doc.free();
			Entry e = {
				.hash = name.copy(mem),
				.dir = dir.copy(mem),
				.title = (doc.get("piece", "title") ?? "").copy(mem),
				.composer = (doc.get("piece", "composer") ?? "").copy(mem),
				.format = (doc.get("piece", "format") ?? "").copy(mem),
				.original_name = (doc.get("piece", "original_name") ?? "").copy(mem),
				.original_path = (doc.get("piece", "original_path") ?? "").copy(mem),
				.imported = doc.get_int("piece", "imported") ?? 0,
				.notes = (int)(doc.get_int("piece", "notes") ?? 0),
				.right_notes = (int)(doc.get_int("piece", "right_notes") ?? 0),
				.left_notes = (int)(doc.get_int("piece", "left_notes") ?? 0),
				.measures = (int)(doc.get_int("piece", "measures") ?? 0),
				.range_lo = (int)(doc.get_int("piece", "range_lo") ?? 0),
				.range_hi = (int)(doc.get_int("piece", "range_hi") ?? 0),
				.duration_s = doc.get_float("piece", "duration_s") ?? 0,
				.edited = doc.get_bool("piece", "edited") ?? false,
			};
			e.file = paths::join(mem, dir, e.original_name);
			if ((doc.get_int("piece", "meta") ?? 0) < META_VERSION) refresh_meta(&e, &doc, dir);
			// Imported before MIDI text was converted: a title in Windows-1252 is repaired (and written back).
			if (!score::is_utf8(e.title) || !score::is_utf8(e.composer))
			{
				foreach (s : (String*[2]){ &e.title, &e.composer })
				{
					String fixed = score::text_to_utf8(*s, mem);
					free(*s);
					*s = fixed;
				}
				doc.set("piece", "title", e.title);
				doc.set("piece", "composer", e.composer);
				String ini = paths::join(tmem, dir, "piece.ini");
				if (catch err = store::write_atomic(ini, doc.to_string(tmem))) io::eprintfn("saving %s failed: %s", ini, err);
			}
			self.read_personal(&e);
			self.entries.push(e);
		}
	};
	sort::quicksort(self.entries.array_view(), &compare_entries);
}

fn Entry* Library.find(&self, String hash)
{
	foreach (&e : self.entries)
	{
		if (e.hash == hash) return e;
	}
	return null;
}


<*
 Imports a MIDI/MusicXML file into the library. Returns the piece hash (allocated). If the same content is
 already in the library, its hash is returned and nothing is copied.
*>
fn String? Library.add_file(&self, String source_path)
{
	char[] data = file::load(mem, source_path)!;
	defer free(data);
	String hash = hex(&&sha256::hash(data), mem);
	if (self.find(hash)) return hash;
	defer catch free(hash);
	// Parse first: only valid pieces enter the library.
	Score s;
	if (catch err = importer::import_file(&s, source_path))
	{
		s.free(); // a half-read score may hold memory
		return err~;
	}
	defer s.free();
	@pool()
	{
		String dir = paths::join(tmem, self.songs_dir, hash);
		paths::ensure_dir(dir)!;
		String name = base_name(source_path);
		store::write_atomic(paths::join(tmem, dir, name), data)!;
		int lo, hi;
		s.pitch_range(&lo, &hi);
		IniDoc doc;
		doc.init();
		defer doc.free();
		doc.set_comment("piece", "Imported by mtrain. Per-piece data (segments, corrections) will be added here.");
		String title = s.title.len ? s.title : name;
		doc.set("piece", "title", title);
		doc.set("piece", "composer", s.composer);
		doc.set_int("piece", "meta", META_VERSION);
		doc.set("piece", "format", s.source.name);
		doc.set("piece", "original_name", name);
		doc.set("piece", "original_path", source_path);
		doc.set_int("piece", "imported", (long)time::now().to_seconds());
		doc.set_int("piece", "notes", (long)s.played_count());
		doc.set_int("piece", "right_notes", s.count_hand(RIGHT));
		doc.set_int("piece", "left_notes", s.count_hand(LEFT));
		doc.set_int("piece", "measures", (long)s.measures.len());
		doc.set_int("piece", "range_lo", lo);
		doc.set_int("piece", "range_hi", hi);
		doc.set_float("piece", "duration_s", s.duration_seconds());
		doc.save(paths::join(tmem, dir, "piece.ini"))!;
	};
	self.scan();
	return hash;
}

<*
 D288: a piece imported before the current metadata reading gets its title and composer read again from its file
 (MIDI: the meta events only; MusicXML: the composer's name made canonical), unless they were edited by hand.
*>
fn void refresh_meta(Entry* e, IniDoc* doc, String dir) @private
{
	if (!e.edited)
	{
		String title = e.title;
		String composer = score::canonical_composer(e.composer);
		if (e.format == "midi")
		{
			if (try data = file::load(tmem, e.file))
			{
				uint format = data.len >= 10 ? (uint)data[8] << 8 | data[9] : 0;
				importer::MidiMeta m = importer::midi_meta(data, format);
				if (m.title.len) title = m.title;
				composer = m.composer;
			}
		}
		foreach (i, s : (String*[2]){ &e.title, &e.composer })
		{
			String v = i == 0 ? title : composer;
			if (*s == v) continue;
			String nv = v.copy(mem);
			free(*s);
			*s = nv;
		}
		doc.set("piece", "title", e.title);
		doc.set("piece", "composer", e.composer);
	}
	doc.set_int("piece", "meta", META_VERSION);
	String ini = paths::join(tmem, dir, "piece.ini");
	if (catch err = store::write_atomic(ini, doc.to_string(tmem))) io::eprintfn("saving %s failed: %s", ini, err);
}

<* Writes some of a piece's piece.ini keys (the rest is kept). *>
fn void Library.save_keys(&self, Entry* e, String[] keys, String[] values)
{
	@pool()
	{
		String path = paths::join(tmem, e.dir, "piece.ini");
		IniDoc doc;
		if (catch doc.load(path)) return;
		defer doc.free();
		foreach (i, k : keys) doc.set("piece", k, values[i]);
		if (catch err = store::write_atomic(path, doc.to_string(tmem))) io::eprintfn("saving %s failed: %s", path, err);
	};
}

<* D290: marks a piece as a favourite or not. *>
fn void Library.set_favorite(&self, String hash, bool on)
{
	Entry* e = self.find(hash);
	if (!e) return;
	e.favorite = on;
	self.save_personal(e, "favorite", on ? "true" : "false");
}

<* D287: the title and composer as the player wrote them; the file's own are not read again. *>
fn void Library.set_meta(&self, String hash, String title, String composer)
{
	Entry* e = self.find(hash);
	if (!e) return;
	title = title.trim();
	composer = composer.trim();
	if (title.len == 0) title = e.original_name;
	String t = title.copy(mem);
	String c = composer.copy(mem);
	free(e.title);
	free(e.composer);
	e.title = t;
	e.composer = c;
	e.edited = true;
	self.save_keys(e, { "title", "composer", "edited" }, { t, c, "true" });
}

<* Notes that a piece was opened to play now (D175: song select sorts by it). *>
fn void Library.touch_played(&self, String hash)
{
	Entry* e = self.find(hash);
	if (!e) return;
	e.last_played = (long)time::now().to_seconds();
	@pool()
	{
		self.save_personal(e, "last_played", string::tformat("%d", e.last_played));
	};
}

<*
 D177: removes a piece: its library folder (the copied file, piece.ini and anything else kept for it) and every
 profile's setup and segments for it (D311). The original file is never touched.
*>
fn void? Library.remove(&self, String hash)
{
	Entry* e = self.find(hash);
	if (!e) return;
	@pool()
	{
		String dir = e.dir.tcopy();
		PathList files = path::ls(tmem, path::tnew(dir)!!)!;
		foreach (f : files)
		{
			String fp = paths::join(tmem, dir, (String)f);
			if (file::is_dir(fp)) continue; // nothing mtrain writes; leave it (the folder then stays)
			file::delete(fp)!;
		}
		(void)path::rmdir(path::tnew(dir)!!);
	};
	store::remove_piece_everywhere(self.data_dir, hash.tcopy());
	self.scan();
}

<* Loads the full score of a library entry. *>
fn void? Library.load_score(&self, Entry* e, Score* out) => importer::import_file(out, e.file);

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 D310-D313: profiles. Each person's progress and personal settings live in
   ~/.local/share/mtrain/profiles/<id>/
     profile.ini   [profile] name; the personal settings ([gameplay], [replays], [sight], [songs], [interface],
                   [theme], see PERSONAL_SECTIONS)
     runs.csv, practice.csv, sight.csv, sight_notes.csv
     pieces/<hash>.ini   per piece: [piece] favorite, last_played; [play] the setup; [segment.N] the segments
 The library (songs/), the other settings and the bindings are shared. <id> is a number that never changes; the name
 is free text. settings.ini [profile] current names the profile mtrain opens with.

 The first start with profiles moves what was there into profile 1 (D313), named after the system user.
*>
module mtrain::store;
import mtrain::store::paths;
import std::io, std::io::path, std::os::env, std::math, std::collections::list;

<* The settings sections each profile keeps for itself (D310). *>
const String[6] PERSONAL_SECTIONS = { "gameplay", "replays", "sight", "songs", "interface", "theme" };

const String[4] PROFILE_FILES = { "runs.csv", "practice.csv", "sight.csv", "sight_notes.csv" };

struct Profile
{
	String id;
	String name;
}

fn void Profile.free(&self)
{
	if (self.id.ptr) free(self.id);
	if (self.name.ptr) free(self.name);
}

fn String profiles_root(Allocator allocator, String data_dir) => paths::join(allocator, data_dir, "profiles");
fn String profile_dir(Allocator allocator, String data_dir, String id) => string::format(allocator, "%s/profiles/%s", data_dir, id);
fn String profile_piece_path(Allocator allocator, String profile_dir, String hash) => string::format(allocator, "%s/pieces/%s.ini", profile_dir, hash);

<* The profiles there are, by id (allocated; free each and the list). *>
fn List{Profile} list_profiles(String data_dir)
{
	List{Profile} out;
	out.init(mem);
	@pool()
	{
		String root = profiles_root(tmem, data_dir);
		PathList? dirs = path::ls(tmem, path::tnew(root)!!, no_dirs: false);
		if (catch dirs) return out;
		foreach (p : dirs)
		{
			String id = (String)p;
			if (!id.len || (id.to_int() ?? 0) <= 0) continue;
			String dir = paths::join(tmem, root, id);
			if (!file::is_dir(dir)) continue;
			IniDoc doc;
			String name = id;
			if (try doc.load(paths::join(tmem, dir, "profile.ini")))
			{
				name = (doc.get("profile", "name") ?? id).tcopy();
				doc.free();
			}
			out.push({ id.copy(mem), name.copy(mem) });
		}
	};
	// By id, oldest first.
	Profile[] v = out.array_view();
	for (sz a = 1; a < v.len; a++)
	{
		Profile x = v[a];
		sz b = a;
		while (b > 0 && (x.id.to_int() ?? 0) < (v[b - 1].id.to_int() ?? 0)) { v[b] = v[b - 1]; b--; }
		v[b] = x;
	}
	return out;
}

fn void free_profiles(List{Profile}* l)
{
	foreach (&p : l) p.free();
	l.free();
}

<* A new profile (its id, allocated) with this name and nothing else: its settings are the defaults. *>
fn String? create_profile(String data_dir, String name)
{
	int next = 1;
	List{Profile} all = list_profiles(data_dir);
	defer free_profiles(&all);
	foreach (p : all) next = math::max(next, (p.id.to_int() ?? 0) + 1);
	@pool()
	{
		String id = string::tformat("%d", next);
		String dir = profile_dir(tmem, data_dir, id);
		paths::ensure_dir(paths::join(tmem, dir, "pieces"))!;
		IniDoc doc;
		doc.init();
		defer doc.free();
		doc.set("profile", "name", name);
		doc.save(paths::join(tmem, dir, "profile.ini"))!;
		return id.copy(mem);
	};
}

fn void? rename_profile(String data_dir, String id, String name)
{
	@pool()
	{
		String ini = paths::join(tmem, profile_dir(tmem, data_dir, id), "profile.ini");
		IniDoc doc;
		if (catch doc.load(ini)) doc.init();
		defer doc.free();
		doc.set("profile", "name", name);
		write_atomic(ini, doc.to_string(tmem))!;
	};
}

<* Deletes a profile and all its progress. *>
fn void? delete_profile(String data_dir, String id)
{
	if (!id.len || id.contains("/") || id.contains("..")) return;
	@pool()
	{
		String dir = profile_dir(tmem, data_dir, id);
		if (file::is_dir(dir)) path::rmtree(path::tnew(dir)!!)!;
	};
}

<* The keys of a piece.ini that belong to the person playing (D311). *>
fn bool is_personal_piece_section(String name) => name == "play" || name.starts_with("segment.");

<*
 D313: once, when there are no profiles yet: profile 1, named after the system user, gets the history files and
 each piece's favourite, last played, setup and segments (taken out of its piece.ini). The personal settings move
 the next time the settings are saved (they are read from settings.ini until then). Returns the id (allocated).
*>
fn String? migrate_profiles(String data_dir, String songs_dir)
{
	List{Profile} all = list_profiles(data_dir);
	defer free_profiles(&all);
	if (all.len()) return all[0].id.copy(mem);
	String id = create_profile(data_dir, default_profile_name())!;
	defer catch free(id);
	@pool()
	{
		String dir = profile_dir(tmem, data_dir, id);
		foreach (f : PROFILE_FILES)
		{
			String from = paths::join(tmem, data_dir, f);
			if (!file::is_file(from)) continue;
			char[] data = file::load_temp(from)!;
			write_atomic(paths::join(tmem, dir, f), data)!;
			file::delete(from)!;
		}
		PathList? pieces = path::ls(tmem, path::tnew(songs_dir)!!, no_dirs: false);
		if (catch pieces) return id;
		foreach (p : pieces)
		{
			String hash = (String)p;
			String ini = paths::join(tmem, paths::join(tmem, songs_dir, hash), "piece.ini");
			IniDoc doc;
			if (catch doc.load(ini)) continue;
			defer doc.free();
			IniDoc mine;
			mine.init();
			defer mine.free();
			IniDoc shared;
			shared.init();
			defer shared.free();
			bool moved = false;
			foreach (&sec : doc.sections)
			{
				bool personal = is_personal_piece_section(sec.name);
				if (sec.comment.len) (personal ? &mine : &shared).set_comment(sec.name, sec.comment);
				foreach (&e : sec.entries)
				{
					bool key_personal = personal || (sec.name == "piece" && (e.key == "favorite" || e.key == "last_played"));
					(key_personal ? &mine : &shared).set(sec.name, e.key, e.value);
					moved |= key_personal;
				}
			}
			if (!moved) continue;
			write_atomic(profile_piece_path(tmem, dir, hash), mine.to_string(tmem))!;
			write_atomic(ini, shared.to_string(tmem))!;
		}
		return id;
	};
}

<* The system user's name with a capital first letter ("teero" -> "Teero"), else "Player 1". *>
fn String default_profile_name() @private
{
	String user = env::tget_var(env::WIN32 ? "USERNAME" : "USER") ?? "";
	if (!user.len) return "Player 1";
	String n = user.tcopy();
	if (n[0] >= 'a' && n[0] <= 'z') ((char[])n)[0] -= 32;
	return n;
}

<* A piece's personal data in the profile (an empty doc when there is none yet). *>
fn IniDoc load_piece_doc(String profile_dir, String hash)
{
	IniDoc doc;
	@pool()
	{
		if (catch doc.load(profile_piece_path(tmem, profile_dir, hash))) doc.init();
	};
	return doc;
}

fn void? save_piece_doc(String profile_dir, String hash, IniDoc* doc)
{
	@pool()
	{
		paths::ensure_dir(paths::join(tmem, profile_dir, "pieces"))!;
		write_atomic(profile_piece_path(tmem, profile_dir, hash), doc.to_string(tmem))!;
	};
}

<* D177: a removed piece's data goes from every profile (its runs stay in the history files). *>
fn void remove_piece_everywhere(String data_dir, String hash)
{
	List{Profile} all = list_profiles(data_dir);
	defer free_profiles(&all);
	@pool()
	{
		foreach (p : all)
		{
			String f = profile_piece_path(tmem, profile_dir(tmem, data_dir, p.id), hash);
			if (file::is_file(f)) (void)file::delete(f);
		}
	};
}

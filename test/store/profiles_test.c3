// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::profiles_test;
import mtrain::store, mtrain::store::paths;
import std::io, std::io::path, std::collections::list;

fn String fresh(String name)
{
	String d = string::tformat("build/test-tmp/%s", name);
	if (file::is_dir(d)) (void)path::rmtree(path::tnew(d)!!);
	paths::ensure_dir(d)!!;
	return d;
}

fn void write(String path, String text) => store::write_atomic(path, text)!!;

<* D313: the first start moves the history and each piece's personal keys into profile 1; shared keys stay. *>
fn void migration() @test
{
	String data = fresh("profiles-migrate");
	String songs = string::tformat("%s/songs", data);
	paths::ensure_dir(string::tformat("%s/abc", songs))!!;
	write(string::tformat("%s/runs.csv", data), "a,b\n1,2\n");
	write(string::tformat("%s/sight.csv", data), "x\n");
	write(string::tformat("%s/abc/piece.ini", songs),
	      "[piece]\ntitle = T\nfavorite = true\nlast_played = 99\n[play]\ntempo = 80\n[segment.1]\nfrom = 0\nto = 3\n");
	String id = store::migrate_profiles(data, songs)!!;
	defer free(id);
	assert(id == "1");
	String dir = store::profile_dir(tmem, data, id);
	assert(!file::is_file(string::tformat("%s/runs.csv", data)) && file::is_file(string::tformat("%s/runs.csv", dir)), "runs moved");
	assert(file::is_file(string::tformat("%s/sight.csv", dir)), "sight-reading moved");
	IniDoc shared;
	shared.load(string::tformat("%s/abc/piece.ini", songs))!!;
	defer shared.free();
	assert(shared.get("piece", "title")!! == "T" && @catch(shared.get("piece", "favorite")) && @catch(shared.get("play", "tempo")));
	IniDoc mine = store::load_piece_doc(dir, "abc");
	defer mine.free();
	assert(mine.get_bool("piece", "favorite")!! && mine.get_int("piece", "last_played")!! == 99);
	assert(mine.get("play", "tempo")!! == "80" && mine.get_int("segment.1", "to")!! == 3);
	// Once only: the next start finds profile 1.
	String again = store::migrate_profiles(data, songs)!!;
	defer free(again);
	List{Profile} all = store::list_profiles(data);
	defer store::free_profiles(&all);
	assert(again == "1" && all.len() == 1);
}

<* D310: profiles, settings shared and personal. *>
fn void profiles_and_settings() @test
{
	String data = fresh("profiles-settings");
	String config = fresh("profiles-config");
	String a = store::create_profile(data, "Anna")!!;
	defer free(a);
	String b = store::create_profile(data, "Ben")!!;
	defer free(b);
	assert(a == "1" && b == "2");
	store::rename_profile(data, b, "Benedikt")!!;
	List{Profile} all = store::list_profiles(data);
	assert(all.len() == 2 && all[0].name == "Anna" && all[1].name == "Benedikt");
	store::free_profiles(&all);
	String da = store::profile_dir(tmem, data, a);
	String db = store::profile_dir(tmem, data, b);
	Settings s;
	s.load(config, da);
	defer s.free_strings();
	s.difficulty = 8;
	s.master_volume = 0.5f;
	s.save(config, da)!!;
	IniDoc shared;
	shared.load(string::tformat("%s/settings.ini", config))!!;
	assert(shared.get_float("audio", "master_volume")!! == 0.5 && @catch(shared.get("gameplay", "difficulty")), "personal not shared");
	shared.free();
	IniDoc pa;
	pa.load(string::tformat("%s/profile.ini", da))!!;
	assert(pa.get("profile", "name")!! == "Anna" && pa.get_float("gameplay", "difficulty")!! == 8, "name kept, own settings");
	pa.free();
	s.switch_personal(db);
	assert(s.difficulty == 5 && s.master_volume == 0.5f, "the other's: defaults for its own, shared kept");
	s.difficulty = 2;
	s.save(config, db)!!;
	s.switch_personal(da);
	assert(s.difficulty == 8);
	Settings fresh_start;
	fresh_start.load(config, db);
	defer fresh_start.free_strings();
	assert(fresh_start.difficulty == 2 && fresh_start.master_volume == 0.5f);
	store::delete_profile(data, b)!!;
	assert(!file::is_dir(db));
}

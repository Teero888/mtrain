// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::soundfont_test;
import mtrain::app, mtrain::store::paths, std::io, std::io::path, std::time::clock, std::thread;

fn String temp_dir(String name) @private
{
	String d = string::tformat("build/test-tmp/%s", name);
	if (file::is_dir(d)) (void)path::rmtree(path::tnew(d)!!);
	paths::ensure_dir(d)!!;
	return d;
}

fn bool wait_done(SoundfontCopy* c) @private
{
	Clock start = clock::now();
	while (c.busy())
	{
		if (start.to_now().to_sec() > 10) return false;
		thread::sleep_ms(2);
	}
	return true;
}

<* D356: a chosen SoundFont is copied on a thread, through "<target>.part", and replaces an older copy. *>
fn void soundfont_copy_replaces_and_cleans_up() @test
{
	String dir = temp_dir("sf-copy");
	String source = string::tformat("%s/Grand Piano.sf2", dir);
	String target = string::tformat("%s/installed.sf2", dir);
	char[] data = mem::new_array(char, 3 * 1024 * 1024 + 17); // more than one 1 MB block, not a multiple of it
	defer free(data);
	foreach (i, &b : data) *b = (char)(i * 7 + 3);
	file::save(source, data)!!;
	file::save(target, "old")!!;
	SoundfontCopy c;
	c.start(source, target)!!;
	assert(wait_done(&c), "copy finished");
	assert(c.finish(), "copy worked");
	c.free();
	assert((char[])file::load_temp(target)!! == data, "same bytes");
	assert(!file::is_file(string::tformat("%s.part", target)), "no partial file left");
	assert(file::is_file(source), "the original stays");

	SoundfontCopy missing;
	missing.start(string::tformat("%s/missing.sf2", dir), target)!!;
	assert(wait_done(&missing));
	assert(!missing.finish(), "a missing file fails");
	missing.free();
	assert((char[])file::load_temp(target)!! == data, "the installed copy is untouched");
}

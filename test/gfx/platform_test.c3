// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Android's resource unpacking (PV275), run on plain files: SDL reads them the way it reads the APK's assets.
module mtrain::platform_test;
import mtrain::gfx, mtrain::audio, std::io, std::io::path, std::io::file;

fn void unpack_resources_once_per_build() @test
{
	String root = "build/test-unpack";
	(void)path::rmtree(path::tnew(root)!!);
	String assets = "build/test-unpack/apk/";
	path::mkdir(path::tnew("build/test-unpack/apk/resources/fonts")!!, true)!!;
	file::save("build/test-unpack/apk/resources/fonts/a.ttf", "font")!!;
	file::save("build/test-unpack/apk/resources/en.ini", "hello = Hello")!!;
	file::save("build/test-unpack/apk/resources/files.txt",
	           "# build 1\nresources/en.ini\nresources/files.txt\nresources/fonts/a.ttf\n")!!;
	String dest = "build/test-unpack/files/resources";
	gfx::unpack_resources(dest, assets)!!;
	assert((String)file::load_temp("build/test-unpack/files/resources/fonts/a.ttf")!! == "font");
	assert((String)file::load_temp("build/test-unpack/files/resources/en.ini")!! == "hello = Hello");
	// The same build again: nothing is copied (a changed file stays as it is).
	file::save("build/test-unpack/files/resources/en.ini", "changed")!!;
	gfx::unpack_resources(dest, assets)!!;
	assert((String)file::load_temp("build/test-unpack/files/resources/en.ini")!! == "changed");
	// A new build: everything again.
	file::save("build/test-unpack/apk/resources/files.txt",
	           "# build 2\nresources/en.ini\nresources/files.txt\nresources/fonts/a.ttf\n")!!;
	gfx::unpack_resources(dest, assets)!!;
	assert((String)file::load_temp("build/test-unpack/files/resources/en.ini")!! == "hello = Hello");
	// No list: an error, not a crash.
	assert(@catch(gfx::unpack_resources(dest, "build/test-unpack/missing/")) == gfx::NO_RESOURCES);
	(void)path::rmtree(path::tnew(root)!!);
}

fn void soundfonts_in_own_folder() @test
{
	String dir = "build/test-soundfonts";
	(void)path::rmtree(path::tnew(dir)!!);
	path::mkdir(path::tnew(dir)!!, true)!!;
	assert(audio::is_soundfont("Piano.SF2") && audio::is_soundfont("x.sf3") && !audio::is_soundfont("song.mid"));
	// Without the system's SoundFonts (D57's list), as on Android.
	assert(audio::default_soundfont(dir, system: false) == "", "an empty folder");
	file::save("build/test-soundfonts/notes.txt", "")!!;
	file::save("build/test-soundfonts/b.sf2", "")!!;
	file::save("build/test-soundfonts/a.sf2", "")!!;
	assert(audio::default_soundfont(dir, system: false) == "build/test-soundfonts/a.sf2", "the first by name");
	assert(audio::default_soundfont("build/test-soundfonts/missing", system: false) == "");
	(void)path::rmtree(path::tnew(dir)!!);
}

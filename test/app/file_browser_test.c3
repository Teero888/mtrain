// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app_test;
import mtrain::app, mtrain::store::dirs, mtrain::store::paths, mtrain::importer, mtrain::import_test;
import std::io, std::io::path, std::collections::list, std::thread, mtrain::gfx;

fn void write_file(String p, char[] data)
{
	File f = file::open(p, "wb")!!;
	f.write(data)!!;
	f.close()!!;
}

<*
 build/test-tmp/<name>/: two folders, a hidden folder, three MIDI files (mixed case, numbers), a broken
 MusicXML file, a hidden MIDI file and a text file.
*>
fn String make_tree(String name)
{
	String d = import_test::fresh_dir(name);
	char[] midi = import_test::smf(0, { &import_test::FORMAT0_TRACK });
	foreach (sub : (String[*]){ "folder a", "Folder B", ".hidden_dir" }) paths::ensure_dir(string::tformat("%s/%s", d, sub))!!;
	foreach (f : (String[*]){ "piece10.mid", "piece2.mid", "Piece1.MID", ".secret.mid" }) write_file(string::tformat("%s/%s", d, f), midi);
	write_file(string::tformat("%s/broken.musicxml", d), "<not really>");
	write_file(string::tformat("%s/notes.txt", d), "hello");
	return d;
}

fn String[] names(DirEntries* l)
{
	List{String} out;
	out.tinit();
	foreach (e : *l) out.push(e.name);
	return out.array_view();
}

fn void dirs_listing_order_and_filters() @test
{
	String d = make_tree("browser-list");
	DirEntries l = dirs::list(d, false, &importer::is_supported)!!;
	defer dirs::free_entries(&l);
	String[] got = names(&l);
	String[*] want = { "folder a", "Folder B", "broken.musicxml", "Piece1.MID", "piece2.mid", "piece10.mid" };
	assert(got.len == want.len, "got %s", got);
	foreach (i, n : want) assert(got[i] == n, "%d: %s vs %s", i, got[i], n);
	assert(l[0].is_dir && !l[2].is_dir && l[4].size > 0 && l[4].mtime > 0);
	DirEntries all = dirs::list(d, true, &importer::is_supported)!!;
	defer dirs::free_entries(&all);
	assert(all.len() == 8 && all[0].name == ".hidden_dir" && all[0].hidden, "hidden entries with show_hidden");
	assert(@catch(dirs::list(string::tformat("%s/missing", d), false)), "missing folder is an error");
}

fn void dirs_helpers() @test
{
	assert(dirs::natural_compare("piece2", "piece10") < 0);
	assert(dirs::natural_compare("Piece1", "piece2") < 0);
	assert(dirs::natural_compare("a01", "a1") != 0 && dirs::natural_compare("abc", "ABC") != 0, "a total order");
	assert(dirs::natural_compare("x", "x") == 0);
	assert(dirs::normalize(tmem, "/home//teero/./midi/../x/") == "/home/teero/x");
	assert(dirs::normalize(tmem, "/..") == "/");
	String rel = dirs::normalize(tmem, "build/../build");
	assert(rel[0] == '/' && rel.ends_with("/build"), "relative paths start at the current folder: %s", rel);
	assert(dirs::normalize(tmem, "~/midi").ends_with("/midi") && dirs::normalize(tmem, "~/midi")[0] == '/');
	assert(dirs::parent("/home/teero/") == "/home" && dirs::parent("/home") == "/" && dirs::parent("/") == "/");
	assert(dirs::base_name("/home/teero/midi/") == "midi");
	assert(dirs::join(tmem, "/", "home") == "/home" && dirs::join(tmem, "/a", "b") == "/a/b");
	assert(dirs::percent_decode("/My%20Music/%C3%A9", tmem) == "/My Music/é");
	assert(dirs::format_size(tmem, 500) == "500 B" && dirs::format_size(tmem, 45260) == "44.2 KB");
}

fn void browser_selection_and_navigation() @test
{
	String d = make_tree("browser-nav");
	FileBrowser b;
	b.init();
	defer b.free();
	b.open(d, false, {});
	assert(b.is_open && b.visible.len() == 6 && b.cursor == 0 && b.selected_count() == 0);
	assert(b.path_text.str_view() == b.dir && b.dir.ends_with("browser-nav"));
	// Click, Ctrl+click, Shift+click (D89).
	b.click(3, 0);
	assert(b.selected_count() == 1 && b.cursor == 3);
	b.click(5, gfx::MOD_CONTROL);
	List{String} t = b.targets(tmem);
	assert(t.len() == 2 && t[0].ends_with("/Piece1.MID") && t[1].ends_with("/piece10.mid"));
	b.click(5, gfx::MOD_CONTROL);
	assert(b.selected_count() == 1, "Ctrl+click toggles off");
	b.click(1, gfx::MOD_SHIFT); // anchor is 5 (last Ctrl+click): rows 1..5
	assert(b.selected_count() == 4 && b.target_count() == 4, "folders in a range are not import targets");
	assert(b.file_count() == 4);
	// Keyboard (D91).
	b.move_cursor(1, false);
	assert(b.cursor == 2 && b.selected_count() == 1);
	b.move_cursor(2, true);
	assert(b.cursor == 4 && b.selected_count() == 3);
	b.move_cursor(100, false);
	assert(b.cursor == 5, "clamped");
	b.move_cursor(-100, false);
	assert(b.cursor == 0);
	// Filter: case-insensitive, cursor on the first match, nothing selected; Import then takes the cursor's file.
	b.filter.append("PIECE");
	b.apply_filter();
	assert(b.visible.len() == 3 && b.cursor == 0 && b.selected_count() == 0);
	t = b.targets(tmem);
	assert(t.len() == 1 && t[0].ends_with("/Piece1.MID") && b.target_count() == 1);
	assert(b.folder_files(tmem).len() == 4, "whole folder ignores the filter text");
	// Into a folder and back up: the cursor lands on the folder we came from.
	b.navigate(string::tformat("%s/folder a", d));
	assert(b.visible.len() == 0 && b.cursor == -1 && b.filter.len() == 0);
	assert(b.targets(tmem).len() == 0);
	b.go_up();
	DirEntry* e = b.cursor_entry();
	assert(e && e.name == "folder a");
	// Hidden files keep the cursor on the same entry.
	b.set_hidden(true);
	e = b.cursor_entry();
	assert(b.visible.len() == 8 && e && e.name == "folder a");
	assert(!b.navigate(string::tformat("%s/nope", d)) && b.dir.ends_with("browser-nav"), "a missing folder changes nothing");
	b.navigate("/");
	b.go_up();
	assert(b.dir == "/");
}

fn void wait_preview(FileBrowser* b)
{
	b.update_preview(); // picks up a cursor change first
	for (int i = 0; i < 600 && !b.preview_done; i++)
	{
		thread::sleep_ms(5);
		b.update_preview();
	}
}

fn void browser_preview_in_background() @test
{
	String d = make_tree("browser-preview");
	FileBrowser b;
	b.init();
	defer b.free();
	b.open(d, false, {});
	assert(b.loader.started, "worker thread");
	b.cursor_to_name("piece2.mid");
	wait_preview(&b);
	assert(b.preview_done && b.preview_ok && b.preview.notes.len() == 3, "D90 preview parsed");
	assert(b.preview_path.ends_with("/piece2.mid"));
	b.cursor_to_name("broken.musicxml");
	wait_preview(&b);
	assert(b.preview_done && !b.preview_ok, "broken files show their error before import");
	// Quick cursor moves: only the last file's preview is shown.
	foreach (n : (String[*]){ "Piece1.MID", "piece10.mid", "broken.musicxml", "piece2.mid" })
	{
		b.cursor_to_name(n);
		b.update_preview();
	}
	wait_preview(&b);
	assert(b.preview_done && b.preview_ok && b.preview_path.ends_with("/piece2.mid"));
	// A folder under the cursor has no preview.
	b.cursor_to_name("folder a");
	b.update_preview();
	assert(b.preview_path.len == 0 && !b.preview_done);
	b.close();
	assert(!b.loader.started);
}

fn void fps_cap_slider_mapping() @test
{
	// D107: auto shows refresh + 100; D106: 30..1000 in tens, the right end is unlimited (0).
	assert(app::fps_slider_value(-1, 60) == 160 && app::fps_slider_value(-1, 144) == 244);
	assert(app::fps_slider_value(0, 60) == app::FPS_UNLIMITED);
	assert(app::fps_slider_value(5000, 60) == app::FPS_MAX && app::fps_slider_value(10, 60) == app::FPS_MIN);
	assert(app::fps_cap_from_slider(163.4f) == 160 && app::fps_cap_from_slider(30) == 30);
	assert(app::fps_cap_from_slider(1000) == 1000 && app::fps_cap_from_slider(app::FPS_UNLIMITED) == 0);
	assert(app::fps_cap_from_slider(app::fps_slider_value(250, 60)) == 250, "round trip");
}

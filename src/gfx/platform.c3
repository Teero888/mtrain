// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 What differs between platforms besides the window (D323): where mtrain keeps its files, where its resources come
 from and how files are picked for import. On Android the app's internal storage holds config/, data/, cache/ and the
 resources unpacked from the APK's assets; files are picked with the system's picker (MtrainActivity.pickFiles).
*>
module mtrain::gfx;
import mtrain::gfx::sdl, std::io, std::io::path;

<* A touch screen is the main input: the UI uses taps and drags instead of the mouse wheel and hover. *>
const bool TOUCH = env::ANDROID;
<* The system's file picker replaces mtrain's own file browser for importing. *>
const bool SYSTEM_PICKER = env::ANDROID;
<* There is a file manager mtrain can open folders in (D189). *>
const bool CAN_OPEN_FOLDERS = !env::ANDROID;
<* The window can switch between windowed and borderless fullscreen (D50); Android is always full screen. *>
const bool WINDOWED = !env::ANDROID;

faultdef NO_STORAGE, NO_RESOURCES;

<* Android: the app's internal storage directory (allocated). *>
fn String? app_storage_dir(Allocator allocator)
{
	$if env::ANDROID:
		ZString p = sdl::get_android_internal_storage_path();
		if (!p) return NO_STORAGE~;
		return p.str_view().copy(allocator);
	$else
		return NO_STORAGE~;
	$endif
}

<*
 Android: copies the resources listed in the APK's assets/resources/files.txt to dest (<storage>/resources), unless
 the same files.txt (with its build stamp) was unpacked there before. assets: where the assets are ("" in the APK;
 a folder for tests, which read plain files the same way).
*>
fn void? unpack_resources(String dest, String assets = "")
{
	@pool()
	{
		usz size;
		void* list = sdl::load_file(string::tformat("%sresources/files.txt", assets).zstr_tcopy(), &size);
		if (!list) return NO_RESOURCES~;
		defer sdl::free(list);
		String text = (String)((char*)list)[:size];
		String stamp = string::tformat("%s/files.txt", dest);
		if (try old = file::load_temp(stamp))
		{
			if ((String)old == text) return;
		}
		foreach (line : text.tsplit("\n"))
		{
			if (line.len == 0 || line[0] == '#' || !line.starts_with("resources/")) continue;
			if (line == "resources/files.txt") continue;
			usz n;
			void* data = sdl::load_file(string::tformat("%s%s", assets, line).zstr_tcopy(), &n);
			if (!data)
			{
				io::eprintfn("resources: %s is missing from the APK", line);
				continue;
			}
			defer sdl::free(data);
			String target = string::tformat("%s/%s", dest, line["resources/".len..]);
			sz slash = target.rindex_of_char('/')!!;
			(void)path::mkdir(target[:slash], true);
			file::save(target, ((char*)data)[:n])!;
		}
		(void)path::mkdir(dest, true);
		file::save(stamp, text)!;
	};
}

<* Opens the system's file picker (SYSTEM_PICKER); the chosen files arrive as dropped files (Window.take_dropped). *>
fn bool pick_files()
{
	$if env::ANDROID:
		return mt_android_pick_files() == 0;
	$else
		return false;
	$endif
}

<* Moves files the picker delivered into the window's dropped files. *>
fn void Window.take_picked(&self)
{
	$if env::ANDROID:
		while (true)
		{
			ZString p = mt_android_take_picked();
			if (!p) break;
			self.dropped.push(p.str_view().copy(mem));
			c_free(p);
		}
	$endif
}

module mtrain::gfx @feat(ANDROID);

extern fn CInt mt_android_pick_files();
extern fn ZString mt_android_take_picked();
extern fn void c_free(void* p) @cname("free");

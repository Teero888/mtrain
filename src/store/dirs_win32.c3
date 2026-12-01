// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Windows side of the file browser's folder access: listing through FindFirstFileW (attributes, size and date in one
 go, the hidden attribute), the Known Folders (they follow OneDrive and moved folders) and the drives for the places
 sidebar. Paths use "/" inside mtrain (PV298).
*>
module mtrain::store::dirs @feat(WIN32);
import mtrain::store::paths, std::io, std::os::win32, std::collections::list, std::sort;

extern fn void co_task_mem_free(void* p) @cname("CoTaskMemFree");
extern fn uint get_logical_drives() @cname("GetLogicalDrives");
extern fn uint get_drive_type_w(WString root) @cname("GetDriveTypeW");
extern fn CInt get_volume_information_w(WString root, Char16* name, uint name_len, uint* serial, uint* max_component,
                                        uint* flags, Char16* fs_name, uint fs_name_len) @cname("GetVolumeInformationW");
extern fn CInt set_thread_error_mode(uint mode, uint* old_mode) @cname("SetThreadErrorMode");

const uint FILE_ATTRIBUTE_HIDDEN @private = 0x2;
const uint FILE_ATTRIBUTE_SYSTEM @private = 0x4;
const uint FILE_ATTRIBUTE_DIRECTORY @private = 0x10;
const uint DRIVE_REMOVABLE @private = 2;
const uint DRIVE_FIXED @private = 3;
const uint SEM_FAILCRITICALERRORS @private = 0x1;
const long FILETIME_UNIX_EPOCH @private = 116444736000000000; // 1970-01-01 in 100 ns steps since 1601

<* As list() in dirs.c3. Hidden: the hidden or system attribute, or a name starting with "." (as on Linux). *>
fn DirEntries? list_win32(String dir, bool show_hidden, KeepFn keep) @private
{
	DirEntries out;
	@pool()
	{
		WString pattern = join(tmem, dir, "*").to_temp_wstring()!;
		Win32_WIN32_FIND_DATAW e;
		Win32_HANDLE find = win32::findFirstFileW(pattern, &e);
		if (find == win32::INVALID_HANDLE_VALUE) return io::CANNOT_READ_DIR~;
		defer win32::findClose(find);
		out.init(mem);
		do
		{
			String name = string::from_wstring(tmem, (WString)&e.cFileName[0]) ?? "";
			if (name.len == 0 || name == "." || name == "..") continue;
			uint attr = e.dwFileAttributes;
			bool hidden = name[0] == '.' || (attr & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM)) != 0;
			if (hidden && !show_hidden) continue;
			bool is_dir = (attr & FILE_ATTRIBUTE_DIRECTORY) != 0;
			if (!is_dir && keep && !keep(name)) continue;
			long size = is_dir ? 0 : (long)((ulong)e.nFileSizeHigh << 32 | e.nFileSizeLow);
			long ft = (long)((ulong)e.ftLastWriteTime.dwHighDateTime << 32 | e.ftLastWriteTime.dwLowDateTime);
			long mtime = (ft - FILETIME_UNIX_EPOCH) / 10_000_000;
			out.push({ name.copy(mem), is_dir, hidden, size, mtime });
		} while (win32::findNextFileW(find, &e));
	};
	sort::quicksort(out.array_view(), &compare_entries);
	return out;
}

<* A Known Folder's path with "/" (temp memory), or "". *>
fn String known_folder(Win32_KNOWNFOLDERID* id) @private
{
	Win32_PWSTR p;
	if (win32::shGetKnownFolderPath(id, 0, null, &p) != 0) return "";
	defer co_task_mem_free(p);
	return paths::to_slashes(string::from_wstring(tmem, (WString)p) ?? "");
}

<* Home, Desktop, Documents, Downloads and Music, then every drive ("Windows (C:)"). *>
fn Places places_win32() @private
{
	Places l;
	l.init(mem);
	@pool()
	{
		String home = known_folder(&win32::FOLDERID_PROFILE);
		if (!home.len) home = paths::home();
		if (home.len > 0) add_place(&l, "browser.home", home, true);
		Win32_KNOWNFOLDERID*[4] ids = { &win32::FOLDERID_DESKTOP, &win32::FOLDERID_DOCUMENTS, &win32::FOLDERID_DOWNLOADS,
		                                &win32::FOLDERID_MUSIC };
		String[4] labels = { "browser.desktop", "browser.documents", "browser.downloads", "browser.music" };
		foreach (i, id : ids)
		{
			String p = known_folder(id);
			if (p.len > 0 && p != home && file::is_dir(p)) add_place(&l, labels[i], p, true);
		}
		// No "insert a disk" dialog for an empty card reader or DVD drive.
		uint old_mode;
		set_thread_error_mode(SEM_FAILCRITICALERRORS, &old_mode);
		defer set_thread_error_mode(old_mode, null);
		uint drives = get_logical_drives();
		for (int i = 0; i < 26; i++)
		{
			if (!(drives & (1u << i))) continue;
			char letter = (char)('A' + i);
			String root = string::tformat("%c:/", letter);
			WString wroot = string::tformat("%c:\\", letter).to_temp_wstring()!!;
			uint type = get_drive_type_w(wroot);
			String label = string::tformat("%c:", letter);
			// Only local drives are asked for their name: a network drive that is gone can take seconds to answer.
			Char16[261] name;
			if ((type == DRIVE_FIXED || type == DRIVE_REMOVABLE) &&
			    get_volume_information_w(wroot, &name, name.len, null, null, null, null, 0) && name[0] != 0)
			{
				label = string::tformat("%s (%c:)", string::from_wstring(tmem, (WString)&name[0]) ?? "", letter);
			}
			add_place(&l, label, root);
		}
	};
	return l;
}

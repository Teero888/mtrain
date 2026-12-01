// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 XDG directories (D42) and the resource directory.
   config: $XDG_CONFIG_HOME/mtrain  (default ~/.config/mtrain)  settings, bindings
   data:   $XDG_DATA_HOME/mtrain    (default ~/.local/share/mtrain)  library (songs/), profiles (D310: history and the rest per person)
   cache:  $XDG_CACHE_HOME/mtrain   (default ~/.cache/mtrain)  glyph atlas cache (D78)
 With a root set (Android: the app's internal storage), they are <root>/config, <root>/data, <root>/cache and the
 resources <root>/resources.
 Windows (D351): config and data in %APPDATA%\mtrain, cache in %LOCALAPPDATA%\mtrain. Paths use "/" inside mtrain on
 Windows too (its file functions accept both); backslashes are turned into slashes where a path comes from Windows.
*>
module mtrain::store::paths;
import std::io, std::os::env, std::io::path, libc;

extern fn CInt move_file_ex_w(WString from, WString to, uint flags) @cname("MoveFileExW") @feat(WIN32);
const uint MOVEFILE_REPLACE_EXISTING @private = 0x1;
const uint MOVEFILE_COPY_ALLOWED @private = 0x2;
const uint MOVEFILE_WRITE_THROUGH @private = 0x8;
extern fn uint get_module_file_name_w(void* mod, Char16* buf, uint size) @cname("GetModuleFileNameW") @feat(WIN32);

enum Dir : char
{
	CONFIG,
	DATA,
	CACHE,
}

faultdef NO_HOME;

String root @private;

<* Keeps everything under one directory instead of the XDG ones (Android). *>
fn void set_root(String dir) => root = dir.copy(mem);

<* Returns the mtrain directory of the given kind (allocated), creating it if missing. *>
fn String? dir(Allocator allocator, Dir kind)
{
	@pool()
	{
		if (root.len)
		{
			String sub = kind == CONFIG ? "config" : (kind == DATA ? "data" : "cache");
			String result = string::format(allocator, "%s/%s", root, sub);
			ensure_dir(result)!;
			return result;
		}
		$if env::WIN32:
			String base = to_slashes(env::tget_var(kind == CACHE ? "LOCALAPPDATA" : "APPDATA") ?? "");
			if (base.len == 0) return NO_HOME~;
		$else
			String env_name;
			String fallback;
			switch (kind)
			{
				case CONFIG: env_name = "XDG_CONFIG_HOME"; fallback = ".config";
				case DATA: env_name = "XDG_DATA_HOME"; fallback = ".local/share";
				case CACHE: env_name = "XDG_CACHE_HOME"; fallback = ".cache";
			}
			String base = env::tget_var(env_name) ?? "";
			if (base.len == 0 || base[0] != '/')
			{
				// The XDG spec says relative values must be ignored.
				String home = env::tget_var("HOME") ?? "";
				if (home.len == 0) return NO_HOME~;
				base = string::tformat("%s/%s", home, fallback);
			}
		$endif
		String result = string::format(allocator, "%s/mtrain", base);
		ensure_dir(result)!;
		return result;
	};
}

<* mkdir -p *>
fn void? ensure_dir(String p)
{
	if (file::is_dir(p)) return;
	path::mkdir(p, true)!;
}

<* Joins a directory and a file name (allocated). *>
fn String join(Allocator allocator, String a, String b) => string::format(allocator, "%s/%s", a, b);

<* The running binary's path (temp memory). The stdlib's env::executable_path() only knows macOS. *>
fn String? executable_path() @private
{
	$switch:
	$case env::LINUX:
		char[4096] buf;
		sz n = libc::readlink("/proc/self/exe", &buf, buf.len);
		if (n <= 0 || n >= buf.len) return io::FILE_NOT_FOUND~;
		return ((String)buf[:n]).tcopy();
	$case env::WIN32:
		Char16[32768] buf;
		uint n = get_module_file_name_w(null, &buf, buf.len);
		if (n == 0 || n >= buf.len) return io::FILE_NOT_FOUND~;
		return to_slashes(string::from_wstring(tmem, (WString)&buf[0])!);
	$default:
		return env::executable_path();
	$endswitch
}

<*
 Locates the read-only resource directory (fonts, translations):
 $MTRAIN_RESOURCES, then <executable dir>/../resources (Linux: bin/mtrain), then <executable dir>/resources
 (Windows: mtrain.exe beside it), then ./resources.
*>
fn String? resource_dir(Allocator allocator)
{
	@pool()
	{
		if (root.len) return string::format(allocator, "%s/resources", root);
		String env_dir = to_slashes(env::tget_var("MTRAIN_RESOURCES") ?? "");
		if (env_dir.len > 0 && file::is_dir(env_dir)) return env_dir.copy(allocator);
		String exe = executable_path() ?? "";
		if (exe.len > 0)
		{
			sz slash = exe.rindex_of_char('/') ?? 0;
			String candidate = string::tformat("%s/../resources", exe[:slash]);
			if (file::is_dir(candidate)) return candidate.copy(allocator);
			candidate = string::tformat("%s/resources", exe[:slash]);
			if (file::is_dir(candidate)) return candidate.copy(allocator);
		}
		if (file::is_dir("resources")) return "resources".copy(allocator);
	};
	return io::FILE_NOT_FOUND~;
}

<* Windows: turns the backslashes in s into slashes, in place (s must be writable), and returns it. Elsewhere s is
   returned unchanged: a backslash is an ordinary file name character there. *>
fn String to_slashes(String s)
{
	$if env::WIN32:
		foreach (&c : s) if (*c == '\\') *c = '/';
	$endif
	return s;
}

<* The user's home folder (temp memory): $HOME, or %USERPROFILE% on Windows; "" when unknown. *>
fn String home()
{
	$if env::WIN32:
		return to_slashes(env::tget_var("USERPROFILE") ?? "");
	$else
		return env::tget_var("HOME") ?? "";
	$endif
}

<* Renames from to to, replacing an existing to (rename(2) does that by itself, Windows' rename() refuses to).
   With may_copy, a move to another drive copies and deletes (Windows only; elsewhere it fails as rename does). *>
fn void? rename_replace(String from, String to, bool may_copy = false)
{
	@pool()
	{
		$if env::WIN32:
			uint flags = MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH | (may_copy ? MOVEFILE_COPY_ALLOWED : 0);
			if (!move_file_ex_w(from.to_temp_wstring()!, to.to_temp_wstring()!, flags)) return io::GENERAL_ERROR~;
		$else
			if (libc::rename(from.zstr_tcopy(), to.zstr_tcopy()) != 0) return io::GENERAL_ERROR~;
		$endif
	};
}

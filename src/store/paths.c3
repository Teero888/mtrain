// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 XDG directories (D42) and the resource directory.
   config: $XDG_CONFIG_HOME/mtrain  (default ~/.config/mtrain)  settings, bindings
   data:   $XDG_DATA_HOME/mtrain    (default ~/.local/share/mtrain)  library (songs/), profiles (D310: history and the rest per person)
   cache:  $XDG_CACHE_HOME/mtrain   (default ~/.cache/mtrain)  glyph atlas cache (D78)
 With a root set (Android: the app's internal storage), they are <root>/config, <root>/data, <root>/cache and the
 resources <root>/resources.
*>
module mtrain::store::paths;
import std::io, std::os::env, std::io::path;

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

<*
 Locates the read-only resource directory (fonts, translations):
 $MTRAIN_RESOURCES, then <executable dir>/../resources, then ./resources.
*>
fn String? resource_dir(Allocator allocator)
{
	@pool()
	{
		if (root.len) return string::format(allocator, "%s/resources", root);
		String env_dir = env::tget_var("MTRAIN_RESOURCES") ?? "";
		if (env_dir.len > 0 && file::is_dir(env_dir)) return env_dir.copy(allocator);
		String exe = env::executable_path() ?? "";
		if (exe.len > 0)
		{
			sz slash = exe.rindex_of_char('/') ?? 0;
			String candidate = string::tformat("%s/../resources", exe[:slash]);
			if (file::is_dir(candidate)) return candidate.copy(allocator);
		}
		if (file::is_dir("resources")) return "resources".copy(allocator);
	};
	return io::FILE_NOT_FOUND~;
}

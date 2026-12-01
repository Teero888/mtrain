// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Folder access for the in-app file browser (D87): listing with size and date, natural name order,
 the places sidebar (home, XDG user folders, root) and GTK bookmarks. Windows: dirs_win32.c3 (Known Folders,
 drives); paths use "/" there too (PV298), with roots like "C:/" and "//server/share/".
*>
module mtrain::store::dirs;
import mtrain::store::paths;
import std::io, std::io::path, std::io::os, std::os::env, std::collections::list, std::sort, std::math, libc;

struct DirEntry
{
	String name;
	bool is_dir;
	bool hidden;
	long size;  // bytes (files only)
	long mtime; // Unix seconds
}

alias DirEntries = List{DirEntry};
alias KeepFn = fn bool(String name);

fn void free_entries(DirEntries* l)
{
	foreach (e : *l) free(e.name);
	l.free();
}

<*
 Lists dir: folders always, files only if keep(name) says so (null = all). Hidden entries (".name") only
 with show_hidden. Symlinks are followed; broken ones are left out. Folders first, then natural name order.
*>
fn DirEntries? list(String dir, bool show_hidden, KeepFn keep = null)
{
	$if env::WIN32:
		return list_win32(dir, show_hidden, keep);
	$else
		DirEntries out;
		@pool()
		{
			PathList names = path::ls(tmem, path::tnew(dir)!)!;
			out.init(mem);
			foreach (p : names)
			{
				String name = (String)p;
				bool hidden = name.len > 0 && name[0] == '.';
				if (hidden && !show_hidden) continue;
				Stat st;
				if (catch os::native_stat(&st, join(tmem, dir, name))) continue;
				bool is_dir = ((uint)st.st_mode & (uint)libc::S_IFMT) == (uint)libc::S_IFDIR;
				if (!is_dir && keep && !keep(name)) continue;
				out.push({ name.copy(mem), is_dir, hidden, is_dir ? 0 : (long)st.st_size, (long)st.st_mtime });
			}
		};
		sort::quicksort(out.array_view(), &compare_entries);
		return out;
	$endif
}

fn int compare_entries(DirEntry* a, DirEntry* b) @private
{
	if (a.is_dir != b.is_dir) return a.is_dir ? -1 : 1;
	return natural_compare(a.name, b.name);
}

fn char lower(char c) @private => c >= 'A' && c <= 'Z' ? c + 32 : c;
fn bool is_digit(char c) @private => c >= '0' && c <= '9';

<* Case-insensitive comparison where digit runs compare by value ("piece2" < "piece10"). *>
fn int natural_compare(String a, String b)
{
	sz i = 0;
	sz j = 0;
	while (i < a.len && j < b.len)
	{
		if (is_digit(a[i]) && is_digit(b[j]))
		{
			sz si = i;
			sz sj = j;
			while (si < a.len && a[si] == '0') si++;
			while (sj < b.len && b[sj] == '0') sj++;
			sz ei = si;
			sz ej = sj;
			while (ei < a.len && is_digit(a[ei])) ei++;
			while (ej < b.len && is_digit(b[ej])) ej++;
			if (ei - si != ej - sj) return ei - si < ej - sj ? -1 : 1;
			for (sz k = 0; k < ei - si; k++)
			{
				if (a[si + k] != b[sj + k]) return a[si + k] < b[sj + k] ? -1 : 1;
			}
			i = ei;
			j = ej;
			continue;
		}
		char ca = lower(a[i]);
		char cb = lower(b[j]);
		if (ca != cb) return ca < cb ? -1 : 1;
		i++;
		j++;
	}
	if (a.len - i != b.len - j) return a.len - i < b.len - j ? -1 : 1;
	// Equal ignoring case: fall back to a plain byte order so the sort is stable across runs.
	return a.compare_to(b);
}

<* dir + "/" + name, without doubling the slash after "/". *>
fn String join(Allocator allocator, String dir, String name)
{
	if (dir.len > 0 && dir[^1] == '/') return string::format(allocator, "%s%s", dir, name);
	return string::format(allocator, "%s/%s", dir, name);
}

<*
 Length of the root at the start of p, 0 for a relative path. Linux: "/". Windows (win): a drive ("C:/") or a
 network share ("//server/share/"; normalize() gives roots their slash, like "/").
*>
fn usz root_len(String p, bool win = env::WIN32)
{
	if (!win) return p.len > 0 && p[0] == '/' ? 1 : 0;
	if (p.len >= 3 && is_letter(p[0]) && p[1] == ':' && p[2] == '/') return 3;
	if (p.len >= 2 && p[0] == '/' && p[1] == '/')
	{
		usz i = 2;
		while (i < p.len && p[i] != '/') i++; // server
		if (i == 2 || i >= p.len) return 0;
		i++;
		usz share = i;
		while (i < p.len && p[i] != '/') i++;
		if (i == share) return 0;
		return i < p.len ? i + 1 : i;
	}
	return 0;
}

fn bool is_letter(char c) @private => (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z');

<* The folder is a root ("/", "C:/", "//server/share"): it has no parent. *>
fn bool is_root(String dir, bool win = env::WIN32) => dir.len > 0 && root_len(dir, win) == dir.len;

<* The parent folder (a root stays itself). *>
fn String parent(String dir, bool win = env::WIN32)
{
	usz root = root_len(dir, win);
	String d = dir;
	while (d.len > root && d[^1] == '/') d = d[:d.len - 1];
	if (d.len <= root) return d;
	sz slash = d.rindex_of_char('/') ?? -1;
	if (slash < (sz)root) return d[:root];
	return d[:slash];
}

<*
 An absolute path without trailing slashes or "." segments, ".." resolved textually; "~" expands to the home folder
 and relative paths are taken from the current folder. Windows (win): "\" counts as "/", the drive letter is upper
 case ("c:" -> "C:/"), and a path starting with one slash is on the current folder's drive.
*>
fn String normalize(Allocator allocator, String p, bool win = env::WIN32)
{
	@pool()
	{
		String s = p.trim().tcopy();
		if (win) s = s.treplace("\\", "/");
		if (s == "~" || s.starts_with("~/"))
		{
			s = string::tformat("%s%s", paths::home(), s[1..]);
		}
		else if (win && s.len == 2 && is_letter(s[0]) && s[1] == ':')
		{
			s = string::tformat("%s/", s);
		}
		else if (root_len(s, win) == 0)
		{
			String cwd = paths::to_slashes(((String)(path::tcwd() ?? (Path)"/")).tcopy());
			if (win && s.len > 0 && s[0] == '/')
			{
				s = string::tformat("%s%s", cwd[:math::min(root_len(cwd, win), (usz)2)], s); // "C:" + "/x"
			}
			else
			{
				s = string::tformat("%s/%s", cwd, s);
			}
		}
		usz root = root_len(s, win);
		DString d;
		d.tinit();
		d.append(root ? s[:root] : "/"); // no root only without a current folder; the result stays absolute
		if (d.str_view()[^1] != '/') d.append_char('/'); // "//server/share" -> "//server/share/"
		if (win && root == 3 && s[0] >= 'a' && s[0] <= 'z') d.set(0, s[0] - 32); // "c:/" -> "C:/"
		List{String} parts;
		parts.tinit();
		foreach (seg : s[root..].tsplit("/"))
		{
			if (seg.len == 0 || seg == ".") continue;
			if (seg == "..")
			{
				if (parts.len() > 0) (void)parts.pop();
				continue;
			}
			parts.push(seg);
		}
		foreach (i, seg : parts)
		{
			if (i) d.append_char('/');
			d.append(seg);
		}
		return d.copy_str(allocator);
	};
}

<* The path as the player sees it: with "\\" on Windows (temp memory). *>
fn String display(String p, bool win = env::WIN32) => win ? p.treplace("/", "\\") : p;

<* "61.2 KB" style sizes. *>
fn String format_size(Allocator allocator, long bytes)
{
	if (bytes < 1024) return string::format(allocator, "%d B", bytes);
	if (bytes < 1024 * 1024) return string::format(allocator, "%.1f KB", (double)bytes / 1024);
	if (bytes < 1024L * 1024 * 1024) return string::format(allocator, "%.1f MB", (double)bytes / (1024 * 1024));
	return string::format(allocator, "%.1f GB", (double)bytes / (1024.0 * 1024 * 1024));
}

<* Local date and time as "2026-11-23 14:05". *>
fn String format_time(Allocator allocator, long unix_seconds)
{
	Time_t t = (Time_t)unix_seconds;
	Tm tm;
	libc::localtime_r(&t, &tm);
	return string::format(allocator, "%04d-%02d-%02d %02d:%02d", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min);
}

struct Place
{
	String label;   // a string-table key when translate is set (standard places), else shown as is
	String path;
	bool translate;
}

alias Places = List{Place};

fn void free_places(Places* l)
{
	foreach (p : *l)
	{
		free(p.label);
		free(p.path);
	}
	l.free();
}

fn void add_place(Places* l, String label, String p, bool translate = false) @private
{
	foreach (q : *l)
	{
		if (q.path == p) return;
	}
	l.push({ label.copy(mem), p.copy(mem), translate });
}

<* Home, the XDG user folders (labels are string-table keys) that exist (Desktop, Documents, Downloads, Music) and the file system root.
   Windows: the Known Folders and the drives (dirs_win32.c3). *>
fn Places standard_places()
{
	$if env::WIN32:
		return places_win32();
	$else
		return xdg_places();
	$endif
}

fn Places xdg_places() @private
{
	Places l;
	l.init(mem);
	@pool()
	{
		String home = env::tget_var("HOME") ?? "";
		if (home.len > 0) add_place(&l, "browser.home", home, true);
		String[4] keys = { "XDG_DESKTOP_DIR", "XDG_DOCUMENTS_DIR", "XDG_DOWNLOAD_DIR", "XDG_MUSIC_DIR" };
		String[4] labels = { "browser.desktop", "browser.documents", "browser.downloads", "browser.music" };
		String[4] fallbacks = { "Desktop", "Documents", "Downloads", "Music" };
		String user_dirs = "";
		if (home.len > 0)
		{
			String cfg = env::tget_var("XDG_CONFIG_HOME") ?? "";
			if (cfg.len == 0 || cfg[0] != '/') cfg = string::tformat("%s/.config", home);
			user_dirs = (String)(file::load(tmem, string::tformat("%s/user-dirs.dirs", cfg)) ?? (char[]){});
		}
		foreach (i, key : keys)
		{
			String p = user_dir(user_dirs, key, home) ?? (home.len ? string::tformat("%s/%s", home, fallbacks[i]) : "");
			if (p.len > 0 && p != home && file::is_dir(p)) add_place(&l, labels[i], p, true);
		}
		add_place(&l, "browser.root", "/", true);
	};
	return l;
}

<* Reads one entry of user-dirs.dirs: KEY="$HOME/Downloads". *>
fn String? user_dir(String content, String key, String home) @private
{
	foreach (line : content.tsplit("\n"))
	{
		String t = line.trim();
		if (!t.starts_with(key)) continue;
		String rest = t[key.len..].trim();
		if (rest.len < 3 || rest[0] != '=') continue;
		String v = rest[1..].trim();
		if (v.len >= 2 && v[0] == '"' && v[^1] == '"') v = v[1:v.len - 2];
		if (v.starts_with("$HOME")) return string::tformat("%s%s", home, v[5..]);
		if (v.len > 0 && v[0] == '/') return v;
	}
	return io::FILE_NOT_FOUND~;
}

<* GTK bookmarks (~/.config/gtk-3.0/bookmarks): "file:///path%20name optional label", local folders only. *>
fn Places gtk_bookmarks()
{
	Places l;
	l.init(mem);
	$if !env::WIN32: // Windows has no GTK bookmarks
		@pool()
		{
			String home = env::tget_var("HOME") ?? "";
			if (home.len == 0) return l;
			String cfg = env::tget_var("XDG_CONFIG_HOME") ?? "";
			if (cfg.len == 0 || cfg[0] != '/') cfg = string::tformat("%s/.config", home);
			String content = (String)(file::load(tmem, string::tformat("%s/gtk-3.0/bookmarks", cfg)) ?? (char[]){});
			foreach (line : content.tsplit("\n"))
			{
				String t = line.trim();
				if (!t.starts_with("file://")) continue;
				String uri = t;
				String label = "";
				if (try sp = t.index_of_char(' '))
				{
					uri = t[:sp];
					label = t[sp + 1..].trim();
				}
				String p = percent_decode(uri[7..], tmem);
				if (!file::is_dir(p)) continue;
				if (label.len == 0) label = base_name(p);
				add_place(&l, label, p);
			}
		};
	$endif
	return l;
}

fn String base_name(String p)
{
	String d = p;
	while (d.len > 1 && d[^1] == '/') d = d[:d.len - 1];
	if (try slash = d.rindex_of_char('/')) return d[slash + 1..];
	return d;
}

fn String percent_decode(String s, Allocator allocator)
{
	DString d;
	d.init(allocator);
	for (sz i = 0; i < s.len; i++)
	{
		if (s[i] == '%' && i + 2 < s.len)
		{
			int? hi = hex(s[i + 1]);
			int? lo = hex(s[i + 2]);
			if (try hi && try lo)
			{
				d.append_char((char)(hi * 16 + lo));
				i += 2;
				continue;
			}
		}
		d.append_char(s[i]);
	}
	return d.str_view();
}

fn int? hex(char c) @private
{
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return io::GENERAL_ERROR~;
}

// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 User settings, stored in ~/.config/mtrain/settings.ini (D22, D42). Missing or invalid values fall back to the
 defaults below; unknown keys are ignored, so older/newer files keep working.
*>
module mtrain::store;
import mtrain::gfx, mtrain::store::paths, mtrain::score;
import std::io, std::math, std::collections::list;

enum WindowMode : char (String name)
{
	WINDOWED { "windowed" },
	BORDERLESS { "borderless" }, // D50
}

<* D17: the built-in theme's colours, user-configurable. Defaults = PV20, the ones added by D187 = PV148. *>
struct ThemeColors
{
	Color bg_top, bg_bottom, panel, panel_hover, accent, accent2, text, text_dim, border, good, bad;
	Color overlay, well, key_white, key_black, paper, paper_ink, highlight;
	Color judge_perfect, judge_great, judge_good, judge_meh; // D219 (a Miss is "bad")
}

const float SHEET_ZOOM_MIN = 0.4f; // D138: the sheet's size, as a factor
const float SHEET_ZOOM_MAX = 3.0f;

const String[22] THEME_KEYS = { "bg_top", "bg_bottom", "panel", "panel_hover", "accent", "accent2", "text",
                                "text_dim", "border", "good", "bad", "overlay", "well", "key_white", "key_black",
                                "paper", "paper_ink", "highlight", "judge_perfect", "judge_great", "judge_good",
                                "judge_meh" };

fn Color* ThemeColors.at(&self, sz i) => &(&self.bg_top)[i];

struct Settings
{
	// [display]
	WindowMode window_mode;
	int fps_cap;             // -1 = auto (monitor refresh + 100, D30), 0 = unlimited, > 0 = fixed
	bool vsync;              // D30: off by default (D344: on on Android)
	float ui_scale;          // D61: multiplier on the monitor content scale
	bool show_fps;           // D108/D109: FPS and frame-time graph in the top-right corner
	float sheet_zoom;        // D138: sheet music size, 1 = grand staff about a third of the screen height
	bool sheet_paper;        // D144: dark ink on a light "paper" background (default: light on dark)
	bool play_keyboard;      // the keyboard strip under the sheet on the play screen (owner's request: can be hidden)
	bool show_fingering;     // D168: fingering numbers from the file on the sheet
	// [audio]
	String audio_backend;    // default | alsa | pulse | jack | wasapi | dsound
	String soundfont;        // "auto" = first installed of the D57 list, or a path
	float master_volume;
	bool ui_sounds;          // D57: on by default
	float ui_volume;
	float metronome_volume;
	float piano_volume;      // D228: the synth only (the piece and your own playing)
	// [midi]
	bool auto_connect;
	String disabled_sources; // comma-separated full port names the user switched off
	String last_keyboard;    // D195: the MIDI keyboard (full port name) a note came from last
	String key_ranges;       // D195: "device\tlowest\thighest\n" per keyboard with a range ([keyboards] in the file)
	// [timing] D19/D72 calibration results
	float audio_offset_ms;
	float visual_offset_ms;
	// [gameplay]
	float difficulty;        // D44 overall difficulty, 0..10, 5 = medium (±35/70/120, miss beyond ±180 ms)
	int ramp_min;            // D53 tempo ramp limits in percent
	int ramp_max;
	// [replays]
	bool auto_save_pb;       // D56
	// [sight] D302: the sight-reading setup (sight::Setup; clef and accidentals by name)
	String sight_mode;       // D380: read | listen
	String sight_clef;       // treble | bass | grand
	int sight_lo, sight_hi;  // MIDI notes
	String sight_acc;        // naturals | written | keys
	int sight_chord;         // 1-4
	int sight_span;          // semitones
	int sight_length;        // prompts per round
	int sight_hidden;        // D397: notes hidden from the one to play on, 0-4
	float sight_spacing;     // D379: the round's row, staff spaces from note to note (more where a note needs it)
	// [profile] D312: the profile mtrain opens with (shared; the rest of [profile] is in profile.ini)
	String profile;
	// [songs]
	String songs_sort;       // D291: title | last_played
	// [interface]
	String language;         // D43
	String last_folder;      // D87: folder the file browser showed last ("" = home)
	bool show_hidden;        // D91: file browser shows hidden files
	ThemeColors colors;
}

fn void Settings.set_defaults(&self)
{
	self.free_strings();
	*self = {
		.window_mode = WINDOWED,
		.fps_cap = -1,
		.vsync = env::ANDROID, // D30; D344: on by default on Android
		.ui_scale = 1,
		.sheet_zoom = 1,
		.play_keyboard = false,
		.show_fingering = true,
		.audio_backend = "default".copy(mem),
		.soundfont = "auto".copy(mem),
		.master_volume = 1,
		.ui_sounds = true,
		.ui_volume = 1,
		.metronome_volume = 1,
		.piano_volume = 1,
		.auto_connect = true,
		.disabled_sources = "".copy(mem),
		.last_keyboard = "".copy(mem),
		.key_ranges = "".copy(mem),
		.audio_offset_ms = 0,
		.visual_offset_ms = 0,
		.difficulty = 5,
		.ramp_min = 40,
		.ramp_max = 100,
		.auto_save_pb = true,
		.sight_mode = "read".copy(mem),
		.sight_clef = "treble".copy(mem),
		.sight_lo = 60,
		.sight_hi = 84,
		.sight_acc = "naturals".copy(mem),
		.sight_chord = 1,
		.sight_span = 12,
		.sight_length = 30,
		.sight_spacing = 4.5,
		.songs_sort = "title".copy(mem),
		.profile = "".copy(mem),
		.language = "en".copy(mem),
		.last_folder = "".copy(mem),
		.colors = default_colors(),
	};
}

<* The built-in theme (PV20, PV148). *>
fn ThemeColors default_colors()
{
	return {
			.bg_top = gfx::rgba(36, 30, 60),
			.bg_bottom = gfx::rgba(14, 13, 22),
			.panel = gfx::rgba(34, 31, 50, 235),
			.panel_hover = gfx::rgba(52, 47, 76, 240),
			.accent = gfx::rgba(41, 97, 235), // D345: #2961eb
			.accent2 = gfx::rgba(102, 204, 255),
			.text = gfx::rgba(245, 245, 250),
			.text_dim = gfx::rgba(160, 158, 180),
			.border = gfx::rgba(255, 255, 255, 28),
			.good = gfx::rgba(120, 220, 140),
			.bad = gfx::rgba(237, 17, 33), // D390: osu!'s Miss red #ed1121
			.overlay = gfx::rgba(0, 0, 0, 120),
			.well = gfx::rgba(10, 10, 18, 200),
			.key_white = gfx::rgba(236, 236, 242),
			.key_black = gfx::rgba(28, 28, 36),
			.paper = gfx::rgba(248, 246, 240),
			.paper_ink = gfx::rgba(20, 20, 24),
			.highlight = gfx::rgba(255, 196, 64),
			.judge_perfect = gfx::rgba(153, 238, 255), // D390: osu!'s colours, #99eeff
			.judge_great = gfx::rgba(102, 204, 255), // #66ccff
			.judge_good = gfx::rgba(179, 217, 68), // #b3d944
			.judge_meh = gfx::rgba(255, 204, 34), // #ffcc22
	};
}

fn void Settings.free_strings(&self)
{
	String[12] owned = { self.audio_backend, self.soundfont, self.disabled_sources, self.language, self.last_folder,
	                     self.last_keyboard, self.key_ranges, self.sight_mode, self.sight_clef, self.sight_acc, self.songs_sort,
	                     self.profile };
	foreach (s : owned)
	{
		if (s.ptr) free(s);
	}
	self.audio_backend = {};
	self.soundfont = {};
	self.disabled_sources = {};
	self.last_keyboard = {};
	self.key_ranges = {};
	self.language = {};
	self.last_folder = {};
	self.sight_mode = {};
	self.sight_clef = {};
	self.sight_acc = {};
	self.songs_sort = {};
	self.profile = {};
}

fn void replace(String* s, String v) @private
{
	if (s.ptr) free(*s);
	*s = v.copy(mem);
}

<* Applies the values found in doc on top of the current settings. *>
fn void Settings.apply_doc(&self, IniDoc* doc)
{
	if (try v = doc.get("display", "window_mode"))
	{
		foreach (m : WindowMode::values) if (m.name == v) self.window_mode = m;
	}
	if (try v = doc.get("display", "fps_cap"))
	{
		if (v == "auto") { self.fps_cap = -1; } else if (try n = v.to_int()) { self.fps_cap = math::clamp(n, 0, 2000); }
	}
	if (try v = doc.get_bool("display", "vsync")) self.vsync = v;
	if (try v = doc.get_float("display", "ui_scale")) self.ui_scale = (float)math::clamp(v, 0.5, 3.0);
	if (try v = doc.get_bool("display", "show_fps")) self.show_fps = v;
	if (try v = doc.get_float("display", "sheet_zoom")) self.sheet_zoom = (float)math::clamp(v, (double)SHEET_ZOOM_MIN, (double)SHEET_ZOOM_MAX);
	if (try v = doc.get("display", "sheet_colors")) self.sheet_paper = v == "paper";
	if (try v = doc.get_bool("display", "play_keyboard")) self.play_keyboard = v;
	if (try v = doc.get_bool("display", "show_fingering")) self.show_fingering = v;
	if (try v = doc.get("audio", "backend")) replace(&self.audio_backend, v);
	if (try v = doc.get("audio", "soundfont")) replace(&self.soundfont, v);
	if (try v = doc.get_float("audio", "master_volume")) self.master_volume = (float)math::clamp(v, 0.0, 2.0);
	if (try v = doc.get_bool("audio", "ui_sounds")) self.ui_sounds = v;
	if (try v = doc.get_float("audio", "ui_volume")) self.ui_volume = (float)math::clamp(v, 0.0, 2.0);
	if (try v = doc.get_float("audio", "metronome_volume")) self.metronome_volume = (float)math::clamp(v, 0.0, 2.0);
	if (try v = doc.get_float("audio", "piano_volume")) self.piano_volume = (float)math::clamp(v, 0.0, 2.0);
	if (try v = doc.get_bool("midi", "auto_connect")) self.auto_connect = v;
	if (try v = doc.get("midi", "disabled_sources")) replace(&self.disabled_sources, v);
	if (try v = doc.get("midi", "last_keyboard")) replace(&self.last_keyboard, v);
	if (try v = doc.get("sight", "mode")) replace(&self.sight_mode, v);
	if (try v = doc.get("sight", "clef")) replace(&self.sight_clef, v);
	if (try v = doc.get("sight", "accidentals")) replace(&self.sight_acc, v);
	if (try v = doc.get("songs", "sort")) replace(&self.songs_sort, v);
	if (try v = doc.get("profile", "current")) replace(&self.profile, v);
	if (try v = doc.get("sight", "lowest")) if (try n = score::parse_note_name(v)) self.sight_lo = n;
	if (try v = doc.get("sight", "highest")) if (try n = score::parse_note_name(v)) self.sight_hi = n;
	if (try v = doc.get_int("sight", "chord")) self.sight_chord = (int)math::clamp(v, 1L, 4L);
	if (try v = doc.get_int("sight", "span")) self.sight_span = (int)math::clamp(v, 3L, 24L);
	if (try v = doc.get_int("sight", "length")) self.sight_length = (int)math::clamp(v, 1L, 500L);
	if (try v = doc.get_int("sight", "hidden")) self.sight_hidden = (int)math::clamp(v, 0L, 4L);
	if (try v = doc.get_float("sight", "spacing")) self.sight_spacing = (float)math::clamp(v, 3.0, 9.0);
	// D195: "C2-C6" per keyboard (the dash between the names is the one before a letter: "C-1-C2" works).
	foreach (&sec : doc.sections)
	{
		if (sec.name != "keyboards") continue;
		foreach (&e : sec.entries)
		{
			String v = e.value.trim();
			for (sz i = 1; i + 1 < v.len; i++)
			{
				if (v[i] != '-' || ((v[i + 1] | 0x20) < 'a' || (v[i + 1] | 0x20) > 'g')) continue;
				int? lo = score::parse_note_name(v[:i]);
				int? hi = score::parse_note_name(v[i + 1..]);
				if (try l = lo) if (try h = hi) self.set_key_range(e.key, l, h);
				break;
			}
		}
	}
	if (try v = doc.get_float("timing", "audio_offset_ms")) self.audio_offset_ms = (float)math::clamp(v, -500.0, 500.0);
	if (try v = doc.get_float("timing", "visual_offset_ms")) self.visual_offset_ms = (float)math::clamp(v, -500.0, 500.0);
	if (try v = doc.get_float("gameplay", "difficulty")) self.difficulty = (float)math::clamp(v, 0.0, 10.0);
	if (try v = doc.get_int("gameplay", "ramp_min")) self.ramp_min = (int)math::clamp(v, 1, 200);
	if (try v = doc.get_int("gameplay", "ramp_max")) self.ramp_max = (int)math::clamp(v, 1, 200);
	if (self.ramp_max < self.ramp_min) self.ramp_max = self.ramp_min;
	if (try v = doc.get_bool("replays", "auto_save_pb")) self.auto_save_pb = v;
	if (try v = doc.get("interface", "language")) replace(&self.language, v);
	if (try v = doc.get("files", "last_folder")) replace(&self.last_folder, v);
	if (try v = doc.get_bool("files", "show_hidden")) self.show_hidden = v;
	foreach (i, key : THEME_KEYS)
	{
		if (try v = doc.get("theme", key))
		{
			if (try c = gfx::parse_hex(v)) *self.colors.at(i) = c;
		}
	}
	self.colors.replace_old_defaults();
}

<* D390: a saved colour still equal to a default that changed takes the new default; one the user picked stays. *>
fn void ThemeColors.replace_old_defaults(&self)
{
	ThemeColors d = default_colors();
	OldDefault[*] old = {
		{ &self.bad, &d.bad, gfx::rgba(255, 90, 90) },
		{ &self.judge_perfect, &d.judge_perfect, gfx::rgba(51, 140, 237) },
		{ &self.judge_great, &d.judge_great, gfx::rgba(0, 168, 136) },
		{ &self.judge_good, &d.judge_good, gfx::rgba(210, 142, 5) },
		{ &self.judge_meh, &d.judge_meh, gfx::rgba(152, 135, 239) },
	};
	foreach (o : old)
	{
		if (o.at.pack() == o.was.pack()) *o.at = *o.now;
	}
}

struct OldDefault
{
	Color* at;
	Color* now;
	Color was;
}

fn void Settings.to_doc(&self, IniDoc* doc)
{
	doc.init();
	doc.set_comment("display", "mtrain settings. Missing or invalid values fall back to the defaults.");
	doc.set("display", "window_mode", self.window_mode.name);
	if (self.fps_cap < 0) { doc.set("display", "fps_cap", "auto"); } else { doc.set_int("display", "fps_cap", self.fps_cap); }
	doc.set_bool("display", "vsync", self.vsync);
	doc.set_float("display", "ui_scale", self.ui_scale);
	doc.set_bool("display", "show_fps", self.show_fps);
	doc.set_float("display", "sheet_zoom", self.sheet_zoom);
	doc.set("display", "sheet_colors", self.sheet_paper ? "paper" : "dark");
	doc.set_bool("display", "play_keyboard", self.play_keyboard);
	doc.set_bool("display", "show_fingering", self.show_fingering);
	doc.set_comment("audio", "backend: default | alsa | pulse | jack   soundfont: auto or a path to an .sf2");
	doc.set("audio", "backend", self.audio_backend);
	doc.set("audio", "soundfont", self.soundfont);
	doc.set_float("audio", "master_volume", self.master_volume);
	doc.set_bool("audio", "ui_sounds", self.ui_sounds);
	doc.set_float("audio", "ui_volume", self.ui_volume);
	doc.set_float("audio", "metronome_volume", self.metronome_volume);
	doc.set_float("audio", "piano_volume", self.piano_volume);
	doc.set_bool("midi", "auto_connect", self.auto_connect);
	doc.set("midi", "disabled_sources", self.disabled_sources);
	doc.set("midi", "last_keyboard", self.last_keyboard);
	@pool()
	{
		foreach (line : self.key_ranges.tsplit("\n"))
		{
			String[] f = line.tsplit("\t");
			if (f.len != 3) continue;
			doc.set_comment("keyboards", "Playable keys per MIDI keyboard (D195): lowest-highest, middle C = C4");
			doc.set("keyboards", f[0], string::tformat("%s-%s", score::note_name(f[1].to_int() ?? 0, tmem), score::note_name(f[2].to_int() ?? 127, tmem)));
		}
	};
	doc.set_float("timing", "audio_offset_ms", self.audio_offset_ms);
	doc.set_float("timing", "visual_offset_ms", self.visual_offset_ms);
	doc.set_float("gameplay", "difficulty", self.difficulty);
	doc.set_int("gameplay", "ramp_min", self.ramp_min);
	doc.set_int("gameplay", "ramp_max", self.ramp_max);
	doc.set_bool("replays", "auto_save_pb", self.auto_save_pb);
	doc.set_comment("sight", "Sight-reading (D302): mode read | listen, clef treble | bass | grand, accidentals naturals | written | keys");
	doc.set("sight", "mode", self.sight_mode);
	doc.set("sight", "clef", self.sight_clef);
	@pool()
	{
		doc.set("sight", "lowest", score::note_name(self.sight_lo, tmem));
		doc.set("sight", "highest", score::note_name(self.sight_hi, tmem));
	};
	doc.set("sight", "accidentals", self.sight_acc);
	doc.set_int("sight", "chord", self.sight_chord);
	doc.set_int("sight", "span", self.sight_span);
	doc.set_int("sight", "length", self.sight_length);
	doc.set_int("sight", "hidden", self.sight_hidden);
	doc.set_float("sight", "spacing", self.sight_spacing);
	doc.set_comment("songs", "Song select: sort title | last_played");
	doc.set("songs", "sort", self.songs_sort);
	doc.set("interface", "language", self.language);
	doc.set("profile", "current", self.profile);
	doc.set_comment("files", "File browser: last folder shown, hidden files");
	doc.set("files", "last_folder", self.last_folder);
	doc.set_bool("files", "show_hidden", self.show_hidden);
	doc.set_comment("theme", "Colours as #rrggbb or #rrggbbaa");
	@pool()
	{
		foreach (i, key : THEME_KEYS) doc.set("theme", key, self.colors.at(i).to_hex(tmem));
	};
}

fn String settings_path(Allocator allocator, String config_dir) => paths::join(allocator, config_dir, "settings.ini");

fn bool is_personal_section(String name)
{
	foreach (p : PERSONAL_SECTIONS) if (p == name) return true;
	return false;
}

<* A copy of doc's personal sections (personal) or of the others. *>
fn IniDoc filter_doc(IniDoc* doc, bool personal) @private
{
	IniDoc out;
	out.init();
	foreach (&sec : doc.sections)
	{
		if (is_personal_section(sec.name) != personal) continue;
		if (sec.comment.len) out.set_comment(sec.name, sec.comment);
		foreach (&e : sec.entries) out.set(sec.name, e.key, e.value);
	}
	return out;
}

<*
 Loads settings: the defaults, settings.ini from the config dir, then the profile's own (D310; profile_dir "" = none).
 Missing files just mean defaults. Personal settings still in settings.ini (from before profiles) count until the
 profile has its own.
*>
fn void Settings.load(&self, String config_dir, String profile_dir = "")
{
	self.set_defaults();
	IniDoc doc;
	@pool()
	{
		if (catch doc.load(settings_path(tmem, config_dir))) doc.init();
	};
	defer doc.free();
	self.apply_doc(&doc);
	if (profile_dir.len) self.load_personal(profile_dir);
}

<* The profile's own settings on top (those it doesn't have stay as they are). *>
fn void Settings.load_personal(&self, String profile_dir)
{
	IniDoc doc;
	@pool()
	{
		if (catch doc.load(paths::join(tmem, profile_dir, "profile.ini"))) return;
	};
	defer doc.free();
	IniDoc mine = filter_doc(&doc, true);
	defer mine.free();
	self.apply_doc(&mine);
}

<* D310: another profile: the personal settings go back to the defaults, then that profile's are read. *>
fn void Settings.switch_personal(&self, String profile_dir)
{
	Settings d;
	d.set_defaults();
	defer d.free_strings();
	IniDoc all;
	d.to_doc(&all);
	defer all.free();
	IniDoc defaults = filter_doc(&all, true);
	defer defaults.free();
	self.apply_doc(&defaults);
	self.load_personal(profile_dir);
}

<* settings.ini gets the shared settings, the profile's profile.ini its own (its name and anything else kept). *>
fn void? Settings.save(&self, String config_dir, String profile_dir = "")
{
	IniDoc doc;
	self.to_doc(&doc);
	defer doc.free();
	IniDoc shared = filter_doc(&doc, false);
	defer shared.free();
	@pool()
	{
		(profile_dir.len ? &shared : &doc).save(settings_path(tmem, config_dir))!;
		if (!profile_dir.len) return;
		String ini = paths::join(tmem, profile_dir, "profile.ini");
		IniDoc old;
		if (catch old.load(ini)) old.init();
		defer old.free();
		IniDoc out = filter_doc(&old, false); // [profile] name and anything a newer mtrain wrote
		defer out.free();
		IniDoc mine = filter_doc(&doc, true);
		defer mine.free();
		foreach (&sec : mine.sections)
		{
			if (sec.comment.len) out.set_comment(sec.name, sec.comment);
			foreach (&e : sec.entries) out.set(sec.name, e.key, e.value);
		}
		write_atomic(ini, out.to_string(tmem))!;
	};
}

<* D195: the playable range of a MIDI keyboard (full port name); false when none is set (all keys playable). *>
fn bool Settings.key_range(&self, String device, int* lo, int* hi)
{
	if (!device.len) return false;
	foreach (line : self.key_ranges.tsplit("\n"))
	{
		String[] f = line.tsplit("\t");
		if (f.len != 3 || f[0] != device) continue;
		*lo = f[1].to_int() ?? 0;
		*hi = f[2].to_int() ?? 127;
		return true;
	}
	return false;
}

<* Sets (or with lo < 0 removes) the range of a keyboard; lo and hi may come in either order. *>
fn void Settings.set_key_range(&self, String device, int lo, int hi)
{
	@pool()
	{
		DString out;
		out.tinit();
		foreach (line : self.key_ranges.tsplit("\n"))
		{
			String[] f = line.tsplit("\t");
			if (f.len != 3 || f[0] == device) continue;
			out.appendf("%s\n", line);
		}
		if (lo >= 0) out.appendf("%s\t%d\t%d\n", device, math::min(lo, hi), math::max(lo, hi));
		replace(&self.key_ranges, out.str_view());
	};
}

<* The keyboards that have a range. *>
fn String[] Settings.ranged_keyboards(&self, Allocator allocator)
{
	List{String} out;
	out.init(allocator);
	foreach (line : self.key_ranges.tsplit("\n"))
	{
		String[] f = line.tsplit("\t");
		if (f.len == 3) out.push(f[0].copy(allocator));
	}
	return out.array_view();
}

<* True if a MIDI source (full "client:port" name) was switched off by the user. *>
fn bool Settings.source_disabled(&self, String full_name)
{
	foreach (s : self.disabled_sources.tsplit(","))
	{
		if (s.trim() == full_name) return true;
	}
	return false;
}

<* Adds or removes a source from disabled_sources. *>
fn void Settings.set_source_disabled(&self, String full_name, bool disabled)
{
	@pool()
	{
		DString out;
		out.tinit();
		foreach (s : self.disabled_sources.tsplit(","))
		{
			String t = s.trim();
			if (t.len == 0 || t == full_name) continue;
			if (out.len()) out.append(",");
			out.append(t);
		}
		if (disabled)
		{
			if (out.len()) out.append(",");
			out.append(full_name);
		}
		replace(&self.disabled_sources, out.str_view());
	};
}
